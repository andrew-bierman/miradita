import assert from 'node:assert/strict';
import { test } from 'node:test';
import { parseKioskPayload } from '../../../targets/web-kiosk/src/contracts.mjs';
import { HubError } from '../src/beszel.mjs';
import { COMPACT_MAX_BYTES, FleetUnavailable, compactSnapshot, createFleetSource, isStale, projectFleet, systemsPage } from '../src/fleet.mjs';
import { system } from './fake-hub.mjs';

const T0 = Date.parse('2026-12-30T10:00:30Z');
const fleetOf = (records) => projectFleet(records, false, T0);

function harness(records = [system(1)]) {
  const state = { now: T0, calls: 0, error: null, reports: [] };
  state.source = createFleetSource({
    now: () => state.now,
    onState: (name) => state.reports.push(name),
    listSystems: async () => {
      state.calls += 1;
      if (state.error) throw state.error;
      return { records, synthetic: false };
    },
  });
  return state;
}

test('many displays share one hub request', async () => {
  const h = harness();
  await Promise.all(Array.from({ length: 50 }, () => h.source.read()));
  assert.equal(h.calls, 1);
  h.now += 14_999;
  await h.source.read();
  assert.equal(h.calls, 1);
  h.now += 1;
  await h.source.read();
  assert.equal(h.calls, 2);
});

test('an outage keeps the last reading, backs off, ages it to stale, then gives up', async () => {
  const h = harness();
  const first = await h.source.read();
  h.error = new HubError('network', 'Hub is unreachable.');
  h.now += 15_000;
  assert.equal(await h.source.read(), first);
  assert.equal(h.source.state, 'degraded');
  assert.equal(isStale(first, h.now), false);
  await h.source.read();
  assert.equal(h.calls, 2, 'no retry inside the backoff');
  h.now += 5_000;
  await h.source.read();
  assert.equal(h.calls, 3);
  h.now += 180_000;
  assert.equal(isStale(await h.source.read(), h.now), true);
  h.now += 3_600_000;
  await assert.rejects(h.source.read(), FleetUnavailable);
  h.error = null;
  h.now += 60_000;
  await h.source.read();
  assert.equal(h.source.state, 'ok');
  assert.deepEqual(h.reports, ['ok', 'failing', 'ok'], 'logs changes, not every attempt');
});

test('a rejected account drops the last reading and is not retried for five minutes', async () => {
  const h = harness();
  await h.source.read();
  h.error = new HubError('auth', 'Hub rejected the configured account.');
  h.now += 15_000;
  await assert.rejects(h.source.read(), { retryAfterSeconds: 300 });
  h.now += 299_000;
  await assert.rejects(h.source.read(), { retryAfterSeconds: 1 });
  assert.equal(h.calls, 2);
});

test('publishes only drawn fields, and keeps missing readings null', () => {
  const fleet = fleetOf([system(1, { info: { cpu: undefined, mp: 0, dt: undefined } })]);
  for (const view of [compactSnapshot(fleet, false), systemsPage(fleet, false)]) {
    assert.doesNotMatch(JSON.stringify(view), /192\.0\.2|45876|private/);
  }
  const [host] = compactSnapshot(fleet, false).hosts;
  assert.deepEqual([host.cpu, host.mem, host.disk, host.temp], [null, 0, 50, null]);
});

test('the compact snapshot fits the firmware and puts urgent hosts first', () => {
  const records = Array.from({ length: 200 }, (_, i) => system(i, { name: `${'é'.repeat(40)}\u0007${i}` }));
  records.push(system(900, { status: 'paused' }), system(901, { name: 'hot', info: { cpu: 97 } }), system(902, { name: 'dead', status: 'down' }));
  const snapshot = compactSnapshot(fleetOf(records), false);
  const text = JSON.stringify(snapshot);
  assert.ok(Buffer.byteLength(text) <= COMPACT_MAX_BYTES);
  assert.ok(snapshot.hosts.length >= 8, `only ${snapshot.hosts.length} hosts fit`);
  assert.deepEqual(snapshot.hosts.slice(0, 2).map(({ name }) => name), ['dead', 'hot']);
  assert.ok(snapshot.hosts.every(({ status, name }) => ['up', 'down'].includes(status) && Buffer.byteLength(name) <= 31));
  assert.equal(snapshot.omitted, records.length - snapshot.hosts.length);
  assert.doesNotMatch(text, /\\u/);
});

test('the web kiosk accepts both views', () => {
  const fleet = fleetOf([system(1), system(2, { status: 'paused' }), system(3, { status: 'down' })]);
  for (const view of [compactSnapshot(fleet, true), systemsPage(fleet, true)]) {
    const document = parseKioskPayload(JSON.stringify(view));
    assert.equal(document.provenance, 'live');
    assert.equal(document.sampledAtMs, Date.parse('2026-12-30T10:00:00Z'));
    assert.equal(document.sourceIsStale, true);
  }
});

test('the web kiosk accepts more than 500 systems without losing the one that is down', () => {
  const records = Array.from({ length: 600 }, (_, i) => system(i, { status: i === 599 ? 'down' : 'up', name: 'n'.repeat(110) + i }));
  const page = systemsPage(fleetOf(records), false);
  assert.equal(page.items.length, 500);
  assert.equal(page.items[0].id, records[599].id);
  assert.match(JSON.stringify(parseKioskPayload(JSON.stringify(page))), /Showing 500 of 600 computers/);
});

test('staleness follows the measurement time, including unknown and future times', () => {
  assert.equal(isStale(fleetOf([]), T0), false);
  assert.equal(isStale(fleetOf([system(1, { updated: '' })]), T0), true);
  assert.equal(isStale(fleetOf([system(1, { updated: '2026-12-30 11:00:00.000Z' })]), T0), true);
});

test('synthetic hub data stays labeled synthetic', () => {
  const fleet = projectFleet([system(1)], true, T0);
  assert.equal(compactSnapshot(fleet, false).synthetic, true);
  assert.equal(parseKioskPayload(JSON.stringify(systemsPage(fleet, false))).provenance, 'fixture');
});
