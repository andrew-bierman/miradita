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

test('a source without history gains a CPU trend, and memory when the card is expanded', async (t) => {
  let minutesAgo = 3;
  const dom = installFakeDom(t, {
    search: `?endpoint=${URL_A}`,
    fetchImpl: async () => new Response(payload('node-1', Date.now() - minutesAgo-- * 60_000)),
  });
  const app = bootWebKiosk();
  t.after(() => app.sync.reset());
  await settle();
  const grid = dom.$('dashboard-grid');
  assert.equal(grid.byClass('host-trend').length, 0);
  await app.sync.refresh();
  await app.sync.refresh();
  assert.equal(grid.byClass('sparkline-line').length, 1);
  assert.match(grid.textContent, /CPU over 2m Min 20% Avg 20% Peak 20%/);

  grid.children[0].fire('click');
  assert.match(grid.textContent, /Memory over 2m Min 40%/);

  dom.$('btn-clear-cache').fire('click');
  assert.equal(grid.byClass('host-trend').length, 0);
  assert.equal([...dom.stored.keys()].some((key) => key.includes('history')), false);
});

test('demo mode still shows its supplied history', (t) => {
  const dom = installFakeDom(t, { fetchImpl: () => assert.fail('no request expected') });
  const app = bootWebKiosk();
  t.after(() => app.sync.reset());
  assert.equal(dom.$('dashboard-grid').byClass('host-trend').length, 2);
});

test('1 Hz ticks and keyboard focus updates patch in-place without rebuilding cards or page dots', (t) => {
  const dom = installFakeDom(t, { fetchImpl: () => assert.fail('no request expected') });
  const app = bootWebKiosk();
  t.after(() => app.sync.reset());
  const grid = dom.$('dashboard-grid');
  const firstCard = grid.children[0];
  const secondCard = grid.children[1];
  const firstDot = dom.$('page-dots').children[0];
  const secondDot = dom.$('page-dots').children[1];
  assert.ok(firstCard && secondCard && firstDot && secondDot);

  app.controller.tick(Date.now() + 5_000);
  assert.equal(grid.children[0], firstCard, '1 Hz tick preserves card DOM nodes');
  assert.equal(dom.$('page-dots').children[0], firstDot, '1 Hz tick preserves page dot nodes');

  dom.window.fire('keydown', { key: 'Enter', target: null });
  assert.equal(grid.children[0], firstCard, 'focusing card 0 patches class in-place without rebuilding cards');
  assert.match(String(firstCard.className), /\bis-focused\b/);

  dom.window.fire('keydown', { key: 'ArrowRight', target: null });
  assert.equal(grid.children[0], firstCard, 'moving focus to card 1 preserves card DOM nodes');
  assert.equal(grid.children[1], secondCard);
  assert.doesNotMatch(String(firstCard.className), /\bis-focused\b/);
  assert.match(String(secondCard.className), /\bis-focused\b/);

  dom.window.fire('keydown', { key: 'PageDown', target: null });
  assert.equal(dom.$('page-dots').children[0], firstDot, 'page switch patches dot aria-selected in-place');
  assert.equal(firstDot.attributes['aria-selected'], 'false');
  assert.equal(secondDot.attributes['aria-selected'], 'true');
});

test('host filter and sort pills update metrics hosts without collapsing or expanding the card', (t) => {
  const dom = installFakeDom(t, { fetchImpl: () => assert.fail('no request expected') });
  const app = bootWebKiosk();
  t.after(() => app.sync.reset());
  const grid = dom.$('dashboard-grid');
  const pills = grid.byClass('filter-pill');
  assert.equal(pills.length, 2);
  const initialCount = grid.byClass('host-item').length;
  assert.ok(initialCount >= 2);

  pills[0].fire('click', { stopPropagation() {} });
  assert.equal(app.controller.getState().expandedCardIndex, null);
  assert.ok(grid.byClass('host-item').length <= initialCount);

  grid.byClass('filter-pill')[1].fire('click', { stopPropagation() {} });
  assert.match(grid.byClass('filter-pill')[1].textContent, /Sort: CPU/);
});
