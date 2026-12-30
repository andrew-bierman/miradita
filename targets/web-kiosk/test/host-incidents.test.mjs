import { describe, test } from 'node:test';
import assert from 'node:assert/strict';

import { parseKioskPayload } from '../src/contracts.mjs';
import {
  HostOutageLog,
  MAX_RECOVERIES,
  OUTAGE_STORAGE_KEY,
  RECOVERY_VISIBLE_MS,
  formatOutageStart,
  summarizeOutages,
} from '../src/host-incidents.mjs';
import { bootWebKiosk } from '../src/app.mjs';
import { installFakeDom } from './fake-dom.mjs';

const MINUTE = 60_000;
// Local noon, so minutes and hours around it stay on one calendar day in any time zone.
const START = new Date(2026, 11, 29, 12, 0).getTime();
const SOURCE = 'https://status.example.com/v1/eink-snapshot';
const clock = (ms) => new Date(ms).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
const node = (status, extra = {}) => ({ id: 'a', name: 'nas', status, ...extra });
const payload = (atMs, hosts) => JSON.stringify({ version: 1, ...(atMs === null ? {} : { sampledAt: new Date(atMs).toISOString() }), hosts });

function memoryStorage() {
  const map = new Map();
  const storage = {
    writes: 0,
    getItem: (key) => map.get(key) ?? null,
    setItem: (key, value) => { storage.writes += 1; map.set(key, value); },
    removeItem: (key) => map.delete(key),
  };
  return storage;
}

/** Feeds one payload sampled at `atMs`; `status` may also be a full host list. */
function feed(log, atMs, status, { nowMs = atMs ?? START, source = SOURCE } = {}) {
  const document = parseKioskPayload(payload(atMs, Array.isArray(status) ? status : [node(status)]));
  log.record(document, { source, nowMs, pollIntervalMs: 30_000 });
  return document.outages;
}

describe('Outage log', () => {
  test('dates an outage it watched begin, keeps that date, and records the recovery', () => {
    const log = new HostOutageLog(null);
    assert.deepEqual(feed(log, START, 'up'), { down: [], recoveries: [] });
    const outage = { name: 'nas', sinceMs: START + MINUTE, before: false };
    assert.deepEqual(feed(log, START + MINUTE, 'down').down, [{ name: 'nas', outage }]);
    assert.deepEqual(feed(log, START + 9 * MINUTE, 'down').down, [{ name: 'nas', outage }]);
    assert.deepEqual(feed(log, START + 10 * MINUTE, 'up'), { down: [], recoveries: [{ ...outage, endMs: START + 10 * MINUTE }] });
  });

  test('says "before" when the start was not watched', () => {
    const first = feed(new HostOutageLog(null), START, 'down');
    assert.equal(first.down[0].outage.before, true, 'already down in the first payload');

    const log = new HostOutageLog(null);
    feed(log, START, 'up');
    assert.equal(feed(log, START + 60 * MINUTE, 'down').down[0].outage.before, true, 'nothing seen for an hour');
  });

  test('uses the time a source gives the host itself', () => {
    const log = new HostOutageLog(null);
    const updated = new Date(START - 3 * MINUTE).toISOString();
    assert.equal(feed(log, START, [node('down', { updated })]).down[0].outage.sinceMs, START - 3 * MINUTE);
  });

  test('only an up sample is a recovery', () => {
    const log = new HostOutageLog(null);
    feed(log, START, 'down');
    for (const [i, status] of ['pending', 'unknown'].entries()) {
      assert.deepEqual(feed(log, START + (i + 1) * MINUTE, status), { down: [], recoveries: [] });
    }
    assert.equal(feed(log, START + 3 * MINUTE, 'down').down[0].outage.sinceMs, START, 'still the same outage');
    assert.deepEqual(feed(log, START + 4 * MINUTE, 'paused').recoveries, []);
    assert.deepEqual(feed(log, START + 5 * MINUTE, 'up').recoveries, [], 'pausing ended it');

    feed(log, START + 6 * MINUTE, 'down');
    feed(log, START + 7 * MINUTE, [node('up', { id: 'b' })]);
    assert.deepEqual(feed(log, START + 8 * MINUTE, 'up').recoveries, [], 'removing the host ended it');
  });

  test('repeated, older, undated and future samples change nothing', () => {
    const log = new HostOutageLog(null);
    feed(log, START, 'down');
    for (const at of [START, START - MINUTE, null, START + 10 * MINUTE]) {
      assert.deepEqual(feed(log, at, 'up', { nowMs: START }).recoveries, []);
    }
    assert.deepEqual(feed(new HostOutageLog(null), null, 'down').down, [{ name: 'nas', outage: null }], 'listed without a time');
  });

  test('hosts sharing an id are listed without a time instead of being mixed up', () => {
    const outages = feed(new HostOutageLog(null), START, [node('down'), node('down', { name: 'nas-2' })]);
    assert.deepEqual(outages.down.map(({ name, outage }) => [name, outage]), [['nas', null], ['nas-2', null]]);
  });

  test('forgets recoveries after an hour and keeps a bounded number', () => {
    const log = new HostOutageLog(null);
    let outages;
    for (let i = 0; i <= MAX_RECOVERIES + 1; i += 1) {
      feed(log, START + i * 2 * MINUTE, 'down');
      outages = feed(log, START + (i * 2 + 1) * MINUTE, 'up');
    }
    assert.equal(outages.recoveries.length, MAX_RECOVERIES);
    assert.ok(outages.recoveries[0].endMs > outages.recoveries[1].endMs, 'newest first');
    assert.deepEqual(feed(log, outages.recoveries[0].endMs + RECOVERY_VISIBLE_MS, 'up').recoveries, []);
  });

  test('marks the health row of a fleet too big for one page', () => {
    const hosts = Array.from({ length: 6 }, (_, i) => node(i === 4 ? 'down' : 'up', { id: `h${i}`, name: `host-${i}` }));
    const document = parseKioskPayload(payload(START, hosts));
    new HostOutageLog(null).record(document, { source: SOURCE, nowMs: START, pollIntervalMs: 30_000 });
    const [row] = document.snapshots.find(({ id }) => id === 'eink-health').value.items;
    assert.deepEqual([row.title, row.outage?.sinceMs], ['host-4', START]);
  });
});

describe('Outage storage', () => {
  test('survives a reload and writes only when an outage starts or ends', () => {
    const storage = memoryStorage();
    const before = new HostOutageLog(storage);
    feed(before, START, 'up');
    assert.equal(storage.writes, 0);
    feed(before, START + MINUTE, 'down');
    feed(before, START + 2 * MINUTE, 'down');
    assert.equal(storage.writes, 1);

    const after = new HostOutageLog(storage);
    assert.equal(feed(after, START + 3 * MINUTE, 'down').down[0].outage.sinceMs, START + MINUTE);
    assert.equal(feed(after, START + 4 * MINUTE, 'up').recoveries.length, 1);
    assert.equal(new HostOutageLog(storage).recoveries.length, 1);
  });

  test('another source or a clear erases it, and damaged data is ignored', () => {
    const storage = memoryStorage();
    feed(new HostOutageLog(storage), START, 'down');
    const saved = JSON.parse(storage.getItem(OUTAGE_STORAGE_KEY));
    const other = new HostOutageLog(storage);
    assert.deepEqual(feed(other, START + MINUTE, 'up', { source: 'https://other.example.com/x' }).recoveries, []);
    assert.equal(storage.getItem(OUTAGE_STORAGE_KEY), null);

    for (const damage of [{ version: 2 }, { open: 3 }, { open: [['k', 'nas', 'x', true]] }, { recoveries: [['nas', 1, true]] }]) {
      storage.setItem(OUTAGE_STORAGE_KEY, JSON.stringify({ ...saved, ...damage }));
      const log = new HostOutageLog(storage);
      assert.deepEqual([log.open.size, log.recoveries.length], [0, 0], JSON.stringify(damage));
    }
  });

  test('blocked storage does not stop the log', () => {
    const fail = () => { throw new Error('blocked'); };
    const log = new HostOutageLog({ getItem: fail, setItem: fail, removeItem: fail });
    assert.equal(feed(log, START, 'down').down.length, 1);
  });
});

describe('Outage strip', () => {
  const outage = (name, sinceMs = START) => ({ name, outage: { name, sinceMs, before: false } });

  test('names a few hosts, counts the rest, and marks old data', () => {
    const outages = { down: ['a', 'b', 'c', 'd', 'e'].map((name) => outage(name)), recoveries: [] };
    const live = summarizeOutages(outages, { nowMs: START, current: true });
    const since = `since ${clock(START)}`;
    assert.deepEqual(live, { severity: 'critical', heading: '✕ 5 computers down', detail: `a ${since} · b ${since} · c ${since} · 2 more` });
    assert.equal(summarizeOutages(outages, { nowMs: START, current: false }).heading, '✕ 5 computers down when last seen');
  });

  test('shows a recovery for an hour, then nothing', () => {
    const outages = { down: [], recoveries: [{ name: 'nas', sinceMs: START, before: true, endMs: START + MINUTE }] };
    const strip = summarizeOutages(outages, { nowMs: START + 2 * MINUTE, current: true });
    assert.equal(strip.severity, 'healthy');
    assert.equal(strip.detail, `nas up again by ${clock(START + MINUTE)}, down since before ${clock(START)}`);
    assert.equal(summarizeOutages(outages, { nowMs: START + MINUTE + RECOVERY_VISIBLE_MS, current: true }), null);
    assert.equal(summarizeOutages(undefined, { nowMs: START, current: true }), null);
  });

  test('adds the date once the outage began on another day', () => {
    const text = formatOutageStart({ name: 'nas', sinceMs: START, before: false }, START + 24 * 60 * MINUTE);
    assert.notEqual(text, `since ${clock(START)}`);
    assert.ok(text.endsWith(clock(START)));
  });

  test('stays up on every page, clears with the cache button, and is absent in demo mode', async (t) => {
    const settle = () => new Promise((resolve) => setImmediate(() => setImmediate(resolve)));
    let minutesAgo = 3;
    let status = 'up';
    const dom = installFakeDom(t, {
      search: `?endpoint=${SOURCE}`,
      fetchImpl: async () => new Response(payload(Date.now() - minutesAgo-- * MINUTE, Array.from({ length: 6 }, (_, i) => (
        { id: `h${i}`, name: `host-${i}`, status: i === 5 ? status : 'up', cpu: 10 }
      )))),
    });
    const app = bootWebKiosk();
    t.after(() => app.sync.reset());
    await settle();
    const strip = dom.$('outage-banner');
    assert.equal(strip.hidden, true);

    status = 'down';
    await app.sync.refresh();
    for (const page of [0, 1]) {
      app.controller.goToPage(page);
      assert.equal(strip.hidden, false);
      assert.match(dom.$('outage-heading').textContent, /1 computer down$/);
      assert.match(dom.$('outage-detail').textContent, /^host-5 since (?!before)/);
      assert.match(dom.$('dashboard-grid').textContent, /Down since (?!before)/);
    }

    status = 'up';
    await app.sync.refresh();
    assert.equal(strip.attributes['data-severity'], 'healthy');
    assert.match(dom.$('outage-detail').textContent, /^host-5 up again by/);
    dom.$('btn-clear-cache').fire('click');
    assert.equal(strip.hidden, true);

    status = 'down';
    minutesAgo = 0;
    await app.sync.refresh();
    assert.equal(strip.hidden, false);
    dom.window.fire('keydown', { key: 'd', target: null });
    assert.equal(strip.hidden, true);
  });
});
