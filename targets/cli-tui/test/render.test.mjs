import { describe, test } from 'node:test';
import assert from 'node:assert/strict';
import { stripVTControlCharacters } from 'node:util';

import { parseKioskPayload } from '../../web-kiosk/src/contracts.mjs';
import { buildReport, reportToJson } from '../src/report.mjs';
import { displayWidth, formatRate, formatUptime, renderReport, sparkline, truncate } from '../src/render.mjs';

const NOW = Date.parse('2026-12-29T13:00:00Z');
const host = (name, extra = {}) => ({ id: name, name, status: 'up', cpu: 10, mem: 20, disk: 30, ...extra });
const report = (hosts, extra = {}) => buildReport(parseKioskPayload({ v: 1, title: 'Rack', ts: NOW, hosts, ...extra }), NOW);
const render = (value, options = {}) => renderReport(value, { nowMs: NOW, width: 100, color: false, ...options });

describe('Report', () => {
  test('a healthy, fresh fleet is ok', () => {
    const value = report([host('a'), host('b')]);
    assert.equal(value.status, 'ok');
    assert.deepEqual(value.alerts, []);
  });

  test('down outranks hot, and hosts with alerts come first', () => {
    const value = report([host('fine'), host('hot', { cpu: 95 }), host('dead', { status: 'down' })]);
    assert.equal(value.status, 'critical');
    assert.deepEqual(value.alerts.map((a) => `${a.subject}: ${a.message}`), ['dead: Down', 'hot: CPU 95%']);
    assert.deepEqual(value.hosts.map((h) => h.name), ['dead', 'hot', 'fine']);
  });

  test('stale or undated data is never ok', () => {
    assert.equal(report([host('a')], { ts: NOW - 600_000 }).status, 'warning');
    const undated = report([host('a')], { ts: undefined });
    assert.equal(undated.stale, true);
    assert.equal(undated.status, 'warning');
  });

  test('missing, partial and unsupported data are never ok', () => {
    const messages = (payload) => {
      const value = buildReport(parseKioskPayload(payload), NOW);
      assert.equal(value.status, 'warning');
      return value.alerts.map((a) => a.message);
    };
    assert.deepEqual(messages([]), ['No data reported']);
    assert.ok(messages({ v: 1, ts: NOW, hosts: [] }).includes('No data reported'));
    assert.deepEqual(messages({ ts: NOW, totalItems: 50, items: [host('a')] }), ['Only part of the fleet was sent']);
    const configuration = { version: 1, title: 'T', columns: 1, cards: [{ id: 'q', type: 'list', binding: { source: 's' } }] };
    assert.ok(messages({ configuration, snapshots: [] }).includes('No data reported'));
    assert.deepEqual(messages([{ config: { id: 'x', family: 'unsupported' }, sampledAt: NOW, value: { family: 'unsupported', reason: 'n/a' } }]), ['Unsupported data']);
  });

  test('a host without the sample time its peers have is named', () => {
    const value = buildReport(parseKioskPayload({ items: [host('a', { updated: NOW }), host('b')] }), NOW);
    assert.deepEqual(value.alerts.map((a) => [a.subject, a.message]), [['b', 'No sample time']]);
  });

  test('one host lagging behind a fresh source is named', () => {
    const value = report([host('a', { updated: NOW }), host('late', { updated: NOW - 600_000 })]);
    assert.deepEqual(value.alerts, [{ severity: 'warning', subject: 'late', message: 'No recent sample' }]);
  });

  test('bundles report health items, source issues and other widgets', () => {
    const snapshot = (id, family, items, extra = {}) => ({
      config: { id, title: id, family, source: 's', staleAfter: 180 }, sampledAt: NOW, value: { family, items }, ...extra,
    });
    const value = buildReport(parseKioskPayload([
      snapshot('checks', 'health', [{ id: 'dns', title: 'DNS', state: 'critical', detail: 'Timeout' }, { id: 'web', title: 'Web', state: 'healthy' }]),
      snapshot('queue', 'statistics', [{ id: 'n', label: 'Pending', value: 0, unit: 'jobs' }]),
      snapshot('locked', 'list', [], { issue: 'authentication' }),
    ]), NOW);
    assert.deepEqual(value.alerts.map((a) => `${a.subject}: ${a.message}`), ['DNS: Timeout', 'locked: Source needs authentication']);
    assert.ok(render(value).includes('  Pending: 0 jobs'), 'zero is a value, not missing');
  });

  test('JSON keeps unknown readings null and dates ISO', () => {
    const json = reportToJson(report([host('a', { cpu: null, mem: 0 }), host('odd', { updated: 1e300 })]), NOW);
    assert.equal(json.hosts.find((h) => h.id === 'odd').sampledAt, null);
    assert.equal(json.hosts.find((h) => h.id === 'a').cpu, null);
    assert.equal(json.hosts.find((h) => h.id === 'a').memory, 0);
    assert.equal(json.sampledAt, '2026-12-29T13:00:00.000Z');
  });
});

describe('Rendering', () => {
  test('no line is wider than the terminal, at any width', () => {
    const value = report([
      host('a-very-long-computer-name-that-goes-on-and-on', { temp: 50, net: 5e6, uptime: 9e5 }),
      host('日本語サーバー名前', { status: 'down' }),
      host('🚀 launch'),
    ]);
    for (let width = 4; width <= 160; width += 1) {
      for (const line of render(value, { width, color: true, footer: 'r refresh · q quit' })) {
        assert.ok(displayWidth(stripVTControlCharacters(line)) <= width, `${width}: ${line}`);
      }
    }
  });

  test('narrow terminals keep state, name and CPU', () => {
    const header = render(report([host('server', { temp: 50, net: 5 })]), { width: 34 }).find((line) => line.startsWith('STATE'));
    assert.match(header, /^STATE +COMPUTER +CPU/);
    assert.doesNotMatch(header, /NET/);
  });

  test('a short terminal says how much it left out', () => {
    const lines = render(report(Array.from({ length: 30 }, (_, i) => host(`h${i}`))), { maxRows: 12, footer: 'q quit' });
    assert.equal(lines.length, 12);
    assert.equal(lines.at(-1), 'q quit');
    assert.match(lines.at(-3), /^… 25 more lines/);
  });

  test('a source cannot send terminal escapes', () => {
    const text = render(report([host('\x1b]0;owned\x07\x1b[2Jevil\u009b31m', { status: 'down' })], { title: '\x1b[31mx' })).join('\n');
    assert.doesNotMatch(text, /[\x00-\x09\x0b-\x1f\x7f-\x9f]/);
  });

  test('color is optional and never the only signal', () => {
    const value = report([host('a', { status: 'down' })]);
    assert.doesNotMatch(render(value).join(''), /\x1b/);
    assert.match(render(value).join('\n'), /✕ Down/);
    assert.deepEqual(render(value, { color: true }).map(stripVTControlCharacters), render(value));
  });

  test('sparklines use a fixed 0–100 scale and break at gaps', () => {
    const points = [0, 50, 100, 100].map((value, i) => ({ value, segment: i === 3 ? 1 : 0 }));
    assert.equal(sparkline(points), '▁▅█ █');
    assert.equal(sparkline([]), '');
    assert.equal(sparkline(Array.from({ length: 40 }, () => ({ value: 1, segment: 0 })), 16).length, 16);
  });

  test('text helpers', () => {
    assert.equal(displayWidth('日本'), 4);
    assert.equal(displayWidth('e\u0301'), 1);
    assert.equal(truncate('日本語', 4), '日…');
    assert.equal(truncate('abc', 3), 'abc');
    assert.equal(formatRate(1_536), '1.5K/s');
    assert.equal(formatRate(null), '—');
    assert.equal(formatUptime(90_000), '1d 1h');
  });
});
