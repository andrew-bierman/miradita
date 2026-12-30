import { describe, test } from 'node:test';
import assert from 'node:assert/strict';
import { createServer } from 'node:http';

import { MAX_SNAPSHOT_BYTES } from '../src/contracts.mjs';
import { createKioskController } from '../src/kiosk-engine.mjs';
import {
  FETCH_TIMEOUT_MS,
  MAX_RETRY_AFTER_MS,
  computeRetryDelayMs,
  createSyncEngine,
  parseRetryAfterMs,
} from '../src/sync-engine.mjs';

const URL_A = 'https://status.example.com/v1/eink-snapshot';
const POLL_MS = 30_000;
const START = Date.parse('2026-12-29T13:00:00Z');

/** Lets promise chains (fetch, body reads) settle without real time passing. */
const settle = () => new Promise((resolve) => setImmediate(() => setImmediate(resolve)));

/** Engine on a manual clock; `respond` handles each request in turn. */
function harness(respond, options = {}) {
  let nowMs = START;
  let nextId = 1;
  const timers = new Map();
  const requests = [];
  const events = [];
  const target = { url: URL_A, pollIntervalMs: POLL_MS, pollable: true, ...options.target };
  const engine = createSyncEngine({
    getTarget: () => target,
    getBearerToken: () => options.token?.() ?? '',
    onPayload: options.onPayload ?? ((text) => events.push(['payload', text])),
    onUnchanged: () => events.push(['unchanged']),
    onFailure: (failure) => events.push(['failure', failure]),
    now: () => nowMs,
    random: () => 1,
    setTimer(fn, ms) {
      timers.set(nextId, { at: nowMs + ms, fn });
      return nextId++;
    },
    clearTimer: (id) => timers.delete(id),
    async fetchImpl(url, init) {
      requests.push({ url, init, atMs: nowMs - START });
      return respond(requests.length, init);
    },
  });
  return {
    engine,
    events,
    requests,
    target,
    pendingTimers: () => timers.size,
    async advance(ms) {
      const end = nowMs + ms;
      while (true) {
        const due = [...timers].filter(([, t]) => t.at <= end).sort((a, b) => a[1].at - b[1].at)[0];
        if (!due) break;
        timers.delete(due[0]);
        nowMs = Math.max(nowMs, due[1].at);
        due[1].fn();
        await settle();
      }
      nowMs = end;
    },
  };
}

const ok = (body = '{}', headers = {}) => new Response(body, { status: 200, headers });
const status = (code, headers = {}) => new Response('nope', { status: code, headers });
const hang = (init) => new Promise((_, reject) => {
  init.signal.addEventListener('abort', () => reject(new DOMException('Aborted', 'AbortError')));
});

describe('Retry policy', () => {
  test('doubles from two seconds to a ceiling of the poll interval or one minute', () => {
    const delays = (pollIntervalMs) => [1, 2, 3, 4, 5, 6, 7, 500].map((failures) =>
      computeRetryDelayMs({ failures, pollIntervalMs, random: () => 1 }) / 1000);
    assert.deepEqual(delays(30_000), [2, 4, 8, 16, 32, 60, 60, 60]);
    assert.deepEqual(delays(120_000), [2, 4, 8, 16, 32, 64, 120, 120]);
  });

  test('jitter stays inside the upper half of the step', () => {
    const at = (r) => computeRetryDelayMs({ failures: 4, pollIntervalMs: POLL_MS, random: () => r });
    assert.equal(at(0), 8_000);
    assert.equal(at(0.5), 12_000);
    assert.equal(at(1), 16_000);
  });

  test('rejected credentials start at the ceiling, and Retry-After is a floor', () => {
    assert.equal(computeRetryDelayMs({ failures: 1, pollIntervalMs: POLL_MS, kind: 'auth', random: () => 0 }), 30_000);
    assert.equal(computeRetryDelayMs({ failures: 1, pollIntervalMs: POLL_MS, retryAfterMs: 45_000 }), 45_000);
    assert.equal(computeRetryDelayMs({ failures: 9, pollIntervalMs: POLL_MS, retryAfterMs: 1_000, random: () => 1 }), 60_000);
  });

  test('parseRetryAfterMs reads seconds and HTTP-dates, caps them, and ignores junk', () => {
    assert.equal(parseRetryAfterMs('120', START), 120_000);
    assert.equal(parseRetryAfterMs(new Date(START + 90_000).toUTCString(), START), 90_000);
    assert.equal(parseRetryAfterMs(new Date(START - 90_000).toUTCString(), START), 0);
    assert.equal(parseRetryAfterMs('99999999999', START), MAX_RETRY_AFTER_MS);
    for (const junk of [null, undefined, '', '-5', '1.5', 'soon']) assert.equal(parseRetryAfterMs(junk, START), null);
  });
});

describe('Scheduling', () => {
  test('polls at the interval, recovers from a blip in seconds, then returns to the interval', async () => {
    const h = harness((n) => (n === 2 ? status(503) : ok()));
    await h.engine.refresh();
    await h.advance(63_000);
    assert.deepEqual(h.requests.map((r) => r.atMs), [0, 30_000, 32_000, 62_000]);
    assert.deepEqual(h.events.map((e) => e[0]), ['payload', 'failure', 'payload', 'payload']);
  });

  test('backs off through a long outage and reports when it will retry', async () => {
    const h = harness(() => { throw new TypeError('Failed to fetch'); });
    await h.engine.refresh();
    await h.advance(62_000);
    assert.deepEqual(h.requests.map((r) => r.atMs / 1000), [0, 2, 6, 14, 30, 62]);
    const last = h.events.at(-1)[1];
    assert.equal(last.failures, 6);
    assert.equal(last.kind, 'network');
    assert.equal(last.message, 'Failed to fetch');
    assert.equal(last.retryAtMs, START + 122_000);
  });

  test('waits out Retry-After, but a manual refresh does not', async () => {
    const h = harness((n) => (n === 1 ? status(429, { 'retry-after': '300' }) : ok()));
    await h.engine.refresh();
    await h.advance(200_000);
    assert.equal(h.requests.length, 1);
    await h.engine.refresh();
    assert.equal(h.requests.length, 2);
    assert.equal(h.events.at(-1)[0], 'payload');
  });

  test('a slow source is never overlapped, times out, and is reported as a timeout', async () => {
    const h = harness((_, init) => hang(init));
    void h.engine.refresh();
    await h.advance(FETCH_TIMEOUT_MS - 1);
    assert.equal(h.requests.length, 1);
    assert.equal(h.events.length, 0);
    await h.advance(1);
    assert.equal(h.events[0][1].message, 'Request timed out.');
    assert.equal(h.events[0][1].kind, 'timeout');
  });

  test('a superseded request reports nothing and does not disturb its successor', async () => {
    const h = harness((n, init) => (n === 1 ? hang(init) : ok('{"n":2}')));
    void h.engine.refresh();
    await settle();
    await h.engine.refresh();
    await settle();
    assert.deepEqual(h.events, [['payload', '{"n":2}']]);
    assert.equal(h.pendingTimers(), 1);
  });

  test('reset aborts the request in flight and leaves nothing scheduled', async () => {
    const h = harness((_, init) => hang(init));
    void h.engine.refresh();
    await settle();
    h.engine.reset();
    await settle();
    assert.equal(h.requests[0].init.signal.aborted, true);
    assert.equal(h.pendingTimers(), 0);
    assert.deepEqual(h.events, []);
  });

  test('hidden pages stop polling and catch up once when shown', async () => {
    const h = harness(() => ok());
    await h.engine.refresh();
    h.engine.setVisible(false);
    await h.advance(600_000);
    assert.equal(h.requests.length, 1);
    h.engine.setVisible(true);
    await h.advance(0);
    assert.equal(h.requests.length, 2);
  });

  test('showing a page before its next poll is due does not request early', async () => {
    const h = harness(() => ok());
    await h.engine.refresh();
    h.engine.setVisible(false);
    await h.advance(10_000);
    h.engine.setVisible(true);
    await h.advance(19_999);
    assert.equal(h.requests.length, 1);
    await h.advance(1);
    assert.equal(h.requests.length, 2);
  });

  test('network return retries at once and restarts the backoff', async () => {
    let up = false;
    const h = harness(() => { if (up) return ok(); throw new TypeError('Failed to fetch'); });
    await h.engine.refresh();
    await h.advance(40_000);
    const before = h.requests.length;
    h.engine.networkRestored();
    await settle();
    assert.equal(h.requests.length, before + 1);
    assert.equal(h.events.at(-1)[1].failures, 1);
    up = true;
    await h.advance(2_000);
    assert.equal(h.events.at(-1)[0], 'payload');
  });

  test('demo mode blocks scheduled requests but not a manual refresh', async () => {
    const h = harness(() => ok(), { target: { pollable: false } });
    h.engine.networkRestored();
    await settle();
    assert.equal(h.requests.length, 0);
    await h.engine.refresh();
    assert.equal(h.requests.length, 1);
    await h.advance(POLL_MS * 3);
    assert.equal(h.requests.length, 1);
  });

  test('an unsafe URL is reported and never requested', async () => {
    const h = harness(() => ok(), { target: { url: 'http://public.example.com/x' } });
    await h.engine.refresh();
    assert.equal(h.requests.length, 0);
    assert.equal(h.events[0][1].kind, 'config');
  });
});

describe('Requests and revalidation', () => {
  test('never sends ambient credentials, follows redirects, or leaks the token', async () => {
    const h = harness(() => status(401), { token: () => 'session-secret' });
    await h.engine.refresh();
    const { init } = h.requests[0];
    assert.equal(init.credentials, 'omit');
    assert.equal(init.redirect, 'error');
    assert.equal(init.cache, 'no-store');
    assert.equal(init.headers.Authorization, 'Bearer session-secret');
    assert.equal(h.events[0][1].kind, 'auth');
    assert.doesNotMatch(JSON.stringify(h.events), /session-secret/);
  });

  test('revalidates only the payload on screen, for the same URL and token', async () => {
    let token = 'one';
    const sent = (h) => h.requests.at(-1).init.headers['If-None-Match'];
    const h = harness((_, init) => (init.headers['If-None-Match'] ? new Response(null, { status: 304 }) : ok('{}', { etag: '"v1"' })), { token: () => token });
    await h.engine.refresh();
    assert.equal(sent(h), undefined);
    await h.engine.refresh();
    assert.equal(sent(h), '"v1"');
    assert.equal(h.events.at(-1)[0], 'unchanged');
    token = 'two';
    await h.engine.refresh();
    assert.equal(sent(h), undefined);
    h.target.url = 'https://other.example.com/x';
    await h.engine.refresh();
    assert.equal(sent(h), undefined);
    h.engine.reset();
    await h.engine.refresh();
    assert.equal(sent(h), undefined);
  });

  test('a rejected payload is not remembered, so the next request asks for a full body', async () => {
    const h = harness(() => ok('{}', { etag: '"bad"' }), { onPayload: () => { throw new Error('Unrecognized payload.'); } });
    await h.engine.refresh();
    assert.equal(h.events[0][1].kind, 'payload');
    assert.equal(h.events[0][1].message, 'Unrecognized payload.');
    await h.engine.refresh();
    assert.equal(h.requests[1].init.headers['If-None-Match'], undefined);
  });

  test('an unsolicited 304 and an oversized body are failures', async () => {
    const h = harness((n) => (n === 1 ? new Response(null, { status: 304 }) : ok('x'.repeat(MAX_SNAPSHOT_BYTES + 1))));
    await h.engine.refresh();
    await h.engine.refresh();
    assert.deepEqual(h.events.map((e) => e[1].kind), ['http', 'payload']);
  });
});

test('end to end over HTTP: live, 304, outage and recovery reach the controller honestly', async (t) => {
  const body = JSON.stringify({ version: 1, provenance: 'live', sampledAt: new Date(START).toISOString(), hosts: [{ id: 'a', name: 'node', status: 'up' }] });
  let failing = false;
  const seen = [];
  const server = createServer((req, res) => {
    if (failing) return res.writeHead(503, { 'retry-after': '7' }).end();
    const hit = req.headers['if-none-match'] === '"v1"';
    seen.push(hit ? 304 : 200);
    res.writeHead(hit ? 304 : 200, { etag: '"v1"' }).end(hit ? undefined : body);
  });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  t.after(() => { server.closeAllConnections(); server.close(); });

  const url = `http://127.0.0.1:${server.address().port}/v1/eink-snapshot`;
  let nowMs = START;
  const controller = createKioskController({ endpointUrl: url, nowMs });
  const engine = createSyncEngine({
    getTarget: () => ({ url, pollIntervalMs: POLL_MS, pollable: true }),
    onPayload: (text, meta) => controller.ingestLivePayload(text, { sourceUrl: meta.url, nowMs: meta.nowMs }),
    onUnchanged: (meta) => controller.confirmUnchanged(meta.nowMs),
    onFailure: (f) => controller.recordFetchFailure(f.message, f.nowMs, f.retryAtMs),
    now: () => nowMs,
    random: () => 1,
  });
  t.after(() => engine.reset());

  await engine.refresh();
  assert.equal(controller.getState().freshness.label, 'LIVE');

  failing = true;
  nowMs += 10_000;
  await engine.refresh();
  let state = controller.getState();
  assert.equal(state.lastError, 'Endpoint returned HTTP 503.');
  assert.equal(state.retryAtMs, nowMs + 7_000);
  assert.equal(state.document.snapshots.length, 4, 'last known data stays up');

  failing = false;
  nowMs += 10_000;
  await engine.refresh();
  state = controller.getState();
  assert.equal(state.lastError, null);
  assert.equal(state.retryAtMs, null);
  assert.equal(state.freshness.label, 'LIVE');
  assert.equal(state.freshness.ageSeconds, 20, 'a 304 must not make the sample look newer');

  nowMs += 300_000;
  await engine.refresh();
  assert.equal(controller.getState().freshness.label, 'STALE', 'unchanged data still goes stale');
  assert.deepEqual(seen, [200, 304, 304]);
});
