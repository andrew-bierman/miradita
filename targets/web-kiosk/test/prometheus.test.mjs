import { describe, test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

import { bootWebKiosk } from '../src/app.mjs';
import { MAX_RECORD_PAGE_HOSTS, parseKioskPayload, validateEndpointUrl } from '../src/contracts.mjs';
import { installFakeDom } from './fake-dom.mjs';

const AT = 1_798_632_000.123;
const series = (metric, value, at = AT) => ({ metric, value: [at, String(value)] });
const up = (instance, value = 1, extra = {}) => series({ __name__: 'up', job: 'node', instance, ...extra }, value);
const reading = (miradita, instance, value) => series({ miradita, instance }, value);
const answer = (result, extra = {}) => JSON.stringify({ status: 'success', data: { resultType: 'vector', result }, ...extra });
const parse = (result, extra) => parseKioskPayload(answer(result, extra));
const hostsOf = (document) => document.snapshots.filter(({ value }) => value.family === 'metrics').flatMap(({ value }) => value.items);
const card = (document, id) => document.configuration.cards.find((item) => item.id === id);

describe('Prometheus instant query', () => {
  test('joins series by instance into live hosts', () => {
    const document = parse([
      up('nas:9100'), up('web:9100', 0),
      reading('cpu', 'nas:9100', 12.5), reading('memory', 'nas:9100', 40), reading('disk', 'nas:9100', 71),
      reading('temperature', 'nas:9100', 48), reading('network', 'nas:9100', 2048), reading('uptime', 'nas:9100', 3600),
    ]);
    const [nas, web] = hostsOf(document);
    assert.deepEqual(
      [nas.id, nas.name, nas.status, nas.cpu, nas.memory, nas.disk, nas.temperatureC, nas.bytesPerSecond, nas.uptimeSeconds],
      ['nas:9100', 'nas', 'up', 12.5, 40, 71, 48, 2048, 3600],
    );
    assert.deepEqual([web.name, web.status, web.cpu], ['web', 'down', null]);
    assert.equal(document.sampledAtMs, Math.round(AT * 1000));
    assert.equal(document.provenance, 'live');
    assert.equal(document.snapshots[0].config.source, 'Prometheus');
  });

  test('keeps the worst of several series, in either order', () => {
    for (const flip of [false, true]) {
      const result = [up('a:1'), up('a:1', 0, { job: 'other' }), reading('disk', 'a:1', 20), reading('disk', 'a:1', 97)];
      const [host] = hostsOf(parse(flip ? result.reverse() : result));
      assert.deepEqual([host.status, host.disk], ['down', 97]);
    }
  });

  test('never invents a status or a value', () => {
    const [a, b] = hostsOf(parse([reading('cpu', 'a:1', 5), up('b:1', 'NaN'), reading('cpu', 'b:1', '+Inf'), reading('memory', 'b:1', '')]));
    assert.deepEqual([a.status, a.cpu], ['unknown', 5]);
    assert.deepEqual([b.status, b.cpu, b.memory], ['unknown', null, null]);
  });

  test('reads blackbox probes and custom status series', () => {
    const hosts = hostsOf(parse([
      series({ __name__: 'probe_success', instance: 'https://example.com:8443' }, 0),
      series({ miradita: 'status', instance: 'custom' }, 1),
    ]));
    assert.deepEqual(hosts.map(({ name, status }) => [name, status]), [['custom', 'up'], ['https://example.com:8443', 'down']]);
  });

  test('names hosts by nodename, then by instance without a port unless that is ambiguous', () => {
    const names = hostsOf(parse([up('10.0.0.5:9100', 1, { nodename: 'attic' }), up('nas:9100'), up('nas:9200'), up('[fd00::1]:9100')])).map(({ name }) => name);
    assert.deepEqual(names.sort(), ['[fd00::1]', 'attic', 'nas:9100', 'nas:9200']);
  });

  test('keeps hosts in place whatever order Prometheus answers in', () => {
    const result = ['web-10:1', 'web-2:1', 'web-1:1'].map((instance) => up(instance));
    const expected = ['web-1', 'web-2', 'web-10'];
    assert.deepEqual(hostsOf(parse(result)).map(({ name }) => name), expected);
    assert.deepEqual(hostsOf(parse(result.reverse())).map(({ name }) => name), expected);
  });

  test('pages a big fleet and opens on the hosts that need attention', () => {
    const document = parse(Array.from({ length: 40 }, (_, i) => up(`node-${i}:9100`, i === 33 ? 0 : 1)));
    assert.equal(hostsOf(document).length, 40);
    assert.ok(document.configuration.sections.length > 1);
    assert.deepEqual(document.snapshots.find(({ id }) => id === 'eink-health').value.items.map(({ title }) => title), ['node-33']);
    assert.throws(() => parse(Array.from({ length: MAX_RECORD_PAGE_HOSTS + 1 }, (_, i) => up(`n${i}`))), /maximum of 500/);
  });

  test('shows a partial-response warning on the summary', () => {
    assert.match(card(parse([up('a:1')], { warnings: ['store unreachable'] }), 'eink-summary').notice, /may be missing: store unreachable/);
    assert.equal(card(parse([up('a:1')]), 'eink-summary').notice, null);
  });

  test('rejects answers that would look like an empty fleet', () => {
    assert.throws(() => parse([]), /no hosts/);
    assert.throws(() => parse([series({ __name__: 'go_goroutines', instance: 'a:1' }, 7), up('')]), /no hosts/);
    assert.throws(() => parse([null, { metric: {} }, { metric: { __name__: 'up', instance: 'a' }, value: 1 }]), /no hosts/);
    assert.throws(() => parseKioskPayload({ status: 'success', data: { resultType: 'matrix', result: [] } }), /instant vector/);
    assert.throws(() => parseKioskPayload({ status: 'error', errorType: 'bad_data', error: 'parse error' }), /Prometheus: parse error/);
  });
});

test('the documented URL is accepted and carries the documented query', () => {
  const guide = readFileSync(new URL('../docs/prometheus.md', import.meta.url), 'utf8');
  const url = /```text\n(.+)\n```/.exec(guide)[1];
  const query = /```promql\n([\s\S]+?)\n```/.exec(guide)[1];
  assert.equal(new URL(validateEndpointUrl(url)).searchParams.get('query'), query.replaceAll('\n', ' '));
});

test('a kiosk pointed at Prometheus goes live, and an empty answer keeps the last hosts on screen', async (t) => {
  let body = answer([up('nas:9100', 1), reading('cpu', 'nas:9100', 12.5)].map((item) => ({ ...item, value: [Date.now() / 1000, item.value[1]] })));
  const dom = installFakeDom(t, {
    search: `?endpoint=${encodeURIComponent('http://prometheus.local:9090/api/v1/query?query=up')}`,
    fetchImpl: async () => new Response(body),
  });
  const app = bootWebKiosk();
  t.after(() => app.sync.reset());
  await new Promise((resolve) => setImmediate(() => setImmediate(resolve)));
  assert.equal(dom.$('freshness-label').textContent, 'LIVE');
  assert.match(dom.$('dashboard-grid').textContent, /nas/);

  body = answer([]);
  await app.sync.refresh();
  assert.match(dom.$('footer-status').textContent, /no hosts/);
  assert.match(dom.$('dashboard-grid').textContent, /nas/);
});
