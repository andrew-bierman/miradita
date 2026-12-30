import { test } from 'node:test';
import assert from 'node:assert/strict';

import { bootWebKiosk } from '../src/app.mjs';
import { installFakeDom } from './fake-dom.mjs';

const settle = () => new Promise((resolve) => setImmediate(() => setImmediate(resolve)));
const URL_A = 'https://status.example.com/v1/eink-snapshot';
const payload = (name = 'node-1', at = Date.now()) => JSON.stringify({
  version: 1, title: 'Rack', provenance: 'live', sampledAt: new Date(at).toISOString(),
  hosts: [{ id: 'a', name, status: 'up', cpu: 20, memory: 40 }],
});

test('boots without an endpoint into labeled demo mode and requests nothing', (t) => {
  let calls = 0;
  const dom = installFakeDom(t, { fetchImpl: () => { calls += 1; } });
  const app = bootWebKiosk();
  t.after(() => app.sync.reset());
  assert.equal(dom.$('freshness-label').textContent, 'DEMO MODE');
  assert.equal(calls, 0);
});

test('boots live, shows the retry countdown on failure, and recovers when the network returns', async (t) => {
  let mode = 'ok';
  const dom = installFakeDom(t, {
    search: `?endpoint=${URL_A}`,
    fetchImpl: async () => {
      if (mode === 'down') throw new TypeError('Failed to fetch');
      return new Response(payload());
    },
  });
  const app = bootWebKiosk();
  t.after(() => app.sync.reset());
  await settle();
  assert.equal(dom.$('freshness-label').textContent, 'LIVE');
  assert.match(dom.$('dashboard-grid').textContent, /node-1/);
  assert.doesNotMatch(dom.$('footer-status').textContent, /Retrying/);

  mode = 'down';
  dom.$('btn-refresh').fire('click');
  await settle();
  assert.match(dom.$('footer-status').textContent, /Failed to fetch.*Retrying in [12]s/);
  assert.equal(dom.$('btn-refresh').disabled, false);
  assert.match(dom.$('dashboard-grid').textContent, /node-1/, 'last known data stays up');

  mode = 'ok';
  dom.window.fire('online');
  await settle();
  assert.equal(dom.$('freshness-label').textContent, 'LIVE');
  assert.doesNotMatch(dom.$('footer-status').textContent, /Retrying/);
});

test('switching to demo mode drops the request in flight', async (t) => {
  let answer;
  const dom = installFakeDom(t, {
    search: `?endpoint=${URL_A}`,
    fetchImpl: () => new Promise((resolve) => { answer = resolve; }),
  });
  const app = bootWebKiosk();
  t.after(() => app.sync.reset());
  dom.window.fire('keydown', { key: 'd', target: null });
  answer(new Response(payload('late-host')));
  await settle();
  assert.equal(dom.$('freshness-label').textContent, 'DEMO MODE');
  assert.doesNotMatch(dom.$('dashboard-grid').textContent, /late-host/);
  assert.equal(dom.$('btn-refresh').disabled, false);
});
