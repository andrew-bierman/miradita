import { describe, test } from 'node:test';
import assert from 'node:assert/strict';

import { MAX_HISTORY_POINTS, parseKioskPayload } from '../src/contracts.mjs';
import {
  HISTORY_STORAGE_KEY,
  HostHistoryRecorder,
  MAX_HISTORY_BYTES,
  MAX_RECORDED_HOSTS,
  hostTrend,
  trendPoints,
} from '../src/host-history.mjs';
import { KioskCacheStore, createKioskController } from '../src/kiosk-engine.mjs';

const START = Date.parse('2026-12-29T13:00:00Z');
const SOURCE = 'https://status.example.com/v1/eink-snapshot';
const MINUTE = 60_000;

const payload = (atMs, hosts = [{ id: 'a', name: 'node', status: 'up', cpu: 20, memory: 40 }], extra = {}) =>
  JSON.stringify({ version: 1, provenance: 'live', ...(atMs === null ? {} : { sampledAt: new Date(atMs).toISOString() }), hosts, ...extra });
/** The compact format stops at 32 hosts; larger fleets arrive as Beszel record pages. */
const recordPage = (atMs, hosts) => payload(atMs, undefined, { hosts: undefined, items: hosts });
const hostOf = (document, index = 0) => document.snapshots[0].value.items[index];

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

/** Feeds one payload and returns the parsed document with trends attached. */
function feed(recorder, raw, nowMs, { source = SOURCE, pollIntervalMs = 30_000 } = {}) {
  const document = parseKioskPayload(raw);
  recorder.record(document, { source, nowMs, pollIntervalMs });
  return document;
}
const segmentsOf = (trend, metric = 'cpu') => trendPoints(trend, metric).map((p) => p.segment);

describe('Recording', () => {
  test('builds a trend from successive single-sample payloads', () => {
    const recorder = new HostHistoryRecorder(null);
    let document;
    for (let i = 0; i < 3; i += 1) {
      const at = START + i * MINUTE;
      document = feed(recorder, payload(at, [{ id: 'a', name: 'node', status: 'up', cpu: 20.04 + i, mem: 40 }]), at);
      if (i === 0) assert.equal(hostOf(document).trend, null, 'one sample is not a trend');
    }
    const { trend } = hostOf(document);
    assert.deepEqual(trend.samples.map((s) => [(s.dateMs - START) / MINUTE, s.cpu, s.memory]), [[0, 20, 40], [1, 21, 40], [2, 22, 40]]);
    assert.deepEqual(segmentsOf(trend), [0, 0, 0]);
  });

  test('keeps the latest sample of each minute', () => {
    const recorder = new HostHistoryRecorder(null);
    let document;
    for (const [seconds, cpu] of [[0, 1], [20, 2], [40, 3], [60, 4], [80, 5]]) {
      const at = START + seconds * 1000;
      document = feed(recorder, payload(at, [{ id: 'a', name: 'n', status: 'up', cpu }]), at);
    }
    assert.deepEqual(hostOf(document).trend.samples.map((s) => s.cpu), [3, 5]);
  });

  test('records measurement time only: repeated, older, undated and future samples add nothing', () => {
    const recorder = new HostHistoryRecorder(null);
    feed(recorder, payload(START), START);
    feed(recorder, payload(START), START + 5 * MINUTE);
    feed(recorder, payload(START - MINUTE), START + 6 * MINUTE);
    feed(recorder, payload(null), START + 7 * MINUTE);
    const document = feed(recorder, payload(START + 60 * MINUTE), START + 8 * MINUTE);
    assert.equal(hostOf(document).trend, null);
    assert.equal([...recorder.series.values()][0].length, 1);
  });

  test('prefers the host sample time over the payload time', () => {
    const recorder = new HostHistoryRecorder(null);
    feed(recorder, payload(START, [{ id: 'a', name: 'n', status: 'up', cpu: 1, updated: new Date(START - 5_000).toISOString() }]), START);
    assert.equal([...recorder.series.values()][0][0].dateMs, START - 5_000);
  });

  test('hosts sharing an id are not merged into one line', () => {
    const recorder = new HostHistoryRecorder(null);
    const hosts = [1, 90].map((cpu) => ({ id: 'dup', name: 'n', status: 'up', cpu }));
    feed(recorder, payload(START, hosts), START);
    const document = feed(recorder, payload(START + MINUTE, hosts), START + MINUTE);
    assert.equal(recorder.series.size, 0);
    assert.equal(hostOf(document).trend, undefined);
  });

  test('history supplied by the source wins and is not recorded', () => {
    const recorder = new HostHistoryRecorder(null);
    const history = [0, 1, 2, 3, 9].map((m) => ({ date: new Date(START + m * MINUTE).toISOString(), cpu: m, memory: 1 }));
    const document = feed(recorder, payload(START + 9 * MINUTE, [{ id: 'a', name: 'n', status: 'up', cpu: 9, history }]), START + 9 * MINUTE);
    assert.equal(recorder.series.size, 0);
    assert.deepEqual(segmentsOf(hostTrend(hostOf(document))), [0, 0, 0, 0, 1], 'a supplied gap is not bridged');
  });

  test('is bounded in points, age and hosts', () => {
    const recorder = new HostHistoryRecorder(null);
    let document;
    for (let i = 0; i < MAX_HISTORY_POINTS + 30; i += 1) document = feed(recorder, payload(START + i * MINUTE), START + i * MINUTE);
    assert.ok(hostOf(document).trend.samples.length <= MAX_HISTORY_POINTS);
    const later = START + 1_000 * MINUTE;
    feed(recorder, payload(later), later);
    assert.equal([...recorder.series.values()][0].length, 1, 'samples past the window are dropped');

    for (let batch = 0; batch < 2; batch += 1) {
      const hosts = Array.from({ length: MAX_RECORDED_HOSTS }, (_, i) => ({ id: `h${batch}-${i}`, name: 'n', status: 'up', cpu: 1 }));
      feed(recorder, recordPage(later + MINUTE, hosts), later + MINUTE);
    }
    assert.equal(recorder.series.size, MAX_RECORDED_HOSTS);
  });
});

describe('Gaps', () => {
  const run = (minutes, options) => {
    const recorder = new HostHistoryRecorder(null);
    let document;
    for (const [m, cpu = 10] of minutes.map((x) => [x].flat())) {
      const at = START + m * MINUTE;
      document = feed(recorder, payload(at, [{ id: 'a', name: 'n', status: 'up', cpu, memory: 5 }]), at, options);
    }
    return hostOf(document).trend;
  };

  test('an outage splits the line', () => {
    assert.deepEqual(segmentsOf(run([0, 1, 2, 10, 11])), [0, 0, 0, 1, 1]);
  });

  test('a missing value splits only its own metric', () => {
    const trend = run([0, 1, [2, null], 3, 4]);
    assert.deepEqual(segmentsOf(trend, 'cpu'), [0, 0, 1, 1]);
    assert.deepEqual(segmentsOf(trend, 'memory'), [0, 0, 0, 0, 0]);
  });

  test('a slow source connects once its own interval is known', () => {
    assert.deepEqual(segmentsOf(run([0, 5, 10])), [0, 1, 2]);
    assert.deepEqual(segmentsOf(run([0, 5, 10, 15, 40])), [0, 0, 0, 0, 1]);
  });

  test('every supported poll interval draws a continuous line', () => {
    for (const seconds of [5, 30, 45, 50, 60, 90, 300, 3_600]) {
      const at = Array.from({ length: 40 }, (_, i) => (i * seconds) / 60);
      const segments = segmentsOf(run(at, { pollIntervalMs: seconds * 1000 }));
      assert.ok(segments.length >= 2 && segments.every((s) => s === 0), `${seconds}s polls`);
    }
  });
});

describe('Persistence', () => {
  test('survives a reload, writes at most once a minute, and is tied to its source', () => {
    const storage = memoryStorage();
    const first = new HostHistoryRecorder(storage);
    for (let s = 0; s <= 180; s += 10) feed(first, payload(START + s * 1000), START + s * 1000, { pollIntervalMs: 10_000 });
    assert.equal(storage.writes, 4);

    const restored = parseKioskPayload(payload(START + 180_000));
    new HostHistoryRecorder(storage).attach(restored, { source: SOURCE, pollIntervalMs: 30_000 });
    assert.equal(hostOf(restored).trend.samples.length, 4);

    const other = parseKioskPayload(payload(START + 180_000));
    new HostHistoryRecorder(storage).attach(other, { source: 'https://other.example.com/x', pollIntervalMs: 30_000 });
    assert.equal(hostOf(other).trend, null);
    assert.equal(storage.getItem(HISTORY_STORAGE_KEY), null);
  });

  test('rejects corrupt or oversized storage and survives a throwing one', () => {
    const good = [START, 1, 2];
    const saved = (hosts, more = {}) => JSON.stringify({ version: 1, source: SOURCE, hosts, ...more });
    for (const text of [
      'nope', 'null', '[]', saved('x'), saved([null]), saved([[1, [good]]]), saved([['k', 'x']]),
      saved([['k', [good, good]]]), saved([['k', [[START, 'x', 1]]]]), saved([['k', [[null, 1, 1]]]]),
      saved([['k', [good]]], { version: 2 }), saved([], { pad: 'x'.repeat(MAX_HISTORY_BYTES) }),
    ]) {
      const storage = memoryStorage();
      storage.setItem(HISTORY_STORAGE_KEY, text);
      assert.equal(new HostHistoryRecorder(storage).series.size, 0, text.slice(0, 80));
    }
    const fail = () => { throw new Error('blocked'); };
    const recorder = new HostHistoryRecorder({ getItem: fail, setItem: fail, removeItem: fail });
    feed(recorder, payload(START), START);
    assert.ok(hostOf(feed(recorder, payload(START + MINUTE), START + MINUTE)).trend);
  });

  test('a host keeps its history when the fleet grows and it moves to another card', () => {
    const recorder = new HostHistoryRecorder(null);
    const fleet = (count, cpu) => Array.from({ length: count }, (_, i) => ({ id: `h${i}`, name: `h${i}`, status: 'up', cpu }));
    feed(recorder, recordPage(START, fleet(4, 10)), START);
    const document = feed(recorder, recordPage(START + MINUTE, fleet(5, 20)), START + MINUTE);
    const moved = document.snapshots.find((s) => s.id === 'eink-hosts-2').value.items[0];
    assert.equal(moved.id, 'h3');
    assert.deepEqual(moved.trend.samples.map((s) => s.cpu), [10, 20]);
  });

  test('a full recorder fits its storage budget', () => {
    const storage = memoryStorage();
    const recorder = new HostHistoryRecorder(storage);
    const hosts = Array.from({ length: MAX_RECORDED_HOSTS }, (_, i) => ({ id: `${i}`.padEnd(80, 'x'), name: 'n', status: 'up', cpu: 99.9, memory: 99.9 }));
    let at = START;
    for (let i = 0; i < MAX_HISTORY_POINTS; i += 1, at += MINUTE) feed(recorder, recordPage(at, hosts), at);
    const restored = new HostHistoryRecorder(storage);
    assert.equal(restored.series.size, MAX_RECORDED_HOSTS);
    assert.equal([...restored.series.values()][0].length, MAX_HISTORY_POINTS);
  });
});

describe('Controller integration', () => {
  const setup = (storage = memoryStorage()) => {
    const controller = createKioskController({
      endpointUrl: SOURCE, nowMs: START, cache: new KioskCacheStore(storage), history: new HostHistoryRecorder(storage),
    });
    return { storage, controller };
  };
  const ingest = (controller, minute) =>
    controller.ingestLivePayload(payload(START + minute * MINUTE), { sourceUrl: SOURCE, nowMs: START + minute * MINUTE });

  test('live payloads gain trends, which return with the cached snapshot after a reload', () => {
    const { storage, controller } = setup();
    ingest(controller, 0);
    assert.equal(hostOf(ingest(controller, 1).document).trend.samples.length, 2);
    const { restored, state } = setup(storage).controller.restoreFromCache(START + 2 * MINUTE);
    assert.equal(restored, true);
    assert.equal(hostOf(state.document).trend.samples.length, 2);
  });

  test('clearing history removes it from the screen and from storage', () => {
    const { storage, controller } = setup();
    ingest(controller, 0);
    const before = ingest(controller, 1).document;
    const after = controller.clearHistory().document;
    assert.notEqual(after, before, 'the renderer redraws cards when the document changes');
    assert.equal(hostOf(after).trend, null);
    assert.equal(storage.getItem(HISTORY_STORAGE_KEY), null);
  });

  test('demo data is never recorded', () => {
    const { storage, controller } = setup();
    controller.activateDemoMode(START);
    assert.equal(storage.getItem(HISTORY_STORAGE_KEY), null);
  });
});
