import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createWorker } from '../src/worker.mjs';

const env = {
  SYNTHETIC_PASSWORD: 'synthetic-test-password',
  SESSION_SIGNING_KEY: 'synthetic-unit-test-signing-key-at-least-32-bytes'
};
const epoch = 1792177200000;
const basicHeader = 'Basic ' + Buffer.from(`synthetic@example.invalid:${env.SYNTHETIC_PASSWORD}`, 'utf8').toString('base64');

const request = (path, authorization, options = {}) =>
  new Request(`http://127.0.0.1:8787${path}`, {
    ...options,
    headers: { ...(authorization ? { authorization } : {}), ...options.headers }
  });

const login = worker =>
  worker.fetch(
    request('/api/collections/users/auth-with-password', null, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ identity: 'synthetic@example.invalid', password: env.SYNTHETIC_PASSWORD })
    }),
    env
  );

test('GET /v1/eink-snapshot enforces Bearer or Basic auth and rejects invalid credentials', async () => {
  const worker = createWorker(() => epoch);
  assert.equal((await worker.fetch(request('/v1/eink-snapshot'), env)).status, 401);
  assert.equal((await worker.fetch(request('/v1/eink-snapshot', 'Bearer invalid.token'), env)).status, 401);
  assert.equal((await worker.fetch(request('/v1/eink-snapshot', 'Basic invalid'), env)).status, 401);

  const { token } = await (await login(worker)).json();
  assert.equal((await worker.fetch(request('/v1/eink-snapshot', `Bearer ${token}`), env)).status, 200);
  assert.equal((await worker.fetch(request('/v1/eink-snapshot', basicHeader), env)).status, 200);
});

test('GET /v1/eink-snapshot returns compact byte-bounded payload with host metrics and provenance', async () => {
  const worker = createWorker(() => epoch);
  const res = await worker.fetch(request('/v1/eink-snapshot', basicHeader), env);
  assert.equal(res.status, 200);
  assert.equal(res.headers.get('x-miradita-data'), 'synthetic');

  const raw = await res.text();
  assert.ok(Buffer.byteLength(raw, 'utf8') < 2048, `Expected payload < 2 KiB, got ${Buffer.byteLength(raw, 'utf8')} bytes`);

  const payload = JSON.parse(raw);
  assert.equal(payload.v, 1);
  assert.equal(payload.provenance, 'synthetic');
  assert.equal(payload.synthetic, true);
  assert.equal(payload.scenario, 'healthy');
  assert.equal(payload.stale, false);
  assert.ok(Date.parse(payload.ts) > 0);
  assert.equal(payload.hosts.length, 2);

  for (const host of payload.hosts) {
    assert.ok(typeof host.id === 'string' && host.id.length > 0);
    assert.ok(typeof host.name === 'string' && host.name.length > 0);
    assert.ok(['up', 'down'].includes(host.status));
    assert.equal(typeof host.cpu, 'number');
    assert.equal(typeof host.mem, 'number');
    assert.equal(typeof host.disk, 'number');
    assert.equal(typeof host.temp, 'number');
    assert.equal(host.updated, payload.ts);
  }
});

test('GET /v1/eink-snapshot honors SCENARIO bindings (stale, empty, offline, auth-required)', async () => {
  const worker = createWorker(() => epoch);

  const staleRes = await worker.fetch(request('/v1/eink-snapshot', basicHeader), { ...env, SCENARIO: 'stale' });
  assert.equal(staleRes.status, 200);
  const stale = await staleRes.json();
  assert.equal(stale.stale, true);
  assert.equal(stale.scenario, 'stale');
  assert.ok(epoch - Date.parse(stale.ts) >= 900000);
  assert.equal(stale.hosts.length, 2);

  const emptyRes = await worker.fetch(request('/v1/eink-snapshot', basicHeader), { ...env, SCENARIO: 'empty' });
  assert.equal(emptyRes.status, 200);
  const empty = await emptyRes.json();
  assert.equal(empty.stale, false);
  assert.deepEqual(empty.hosts, []);

  assert.equal((await worker.fetch(request('/v1/eink-snapshot', basicHeader), { ...env, SCENARIO: 'offline' })).status, 503);
  assert.equal((await worker.fetch(request('/v1/eink-snapshot', basicHeader), { ...env, SCENARIO: 'auth-required' })).status, 401);
});

test('GET /v1/eink-snapshot rejects unexpected queries, non-GET methods, and rate-limited requests', async () => {
  const worker = createWorker(() => epoch);
  assert.equal((await worker.fetch(request('/v1/eink-snapshot?extra=1', basicHeader), env)).status, 400);
  assert.equal((await worker.fetch(request('/v1/eink-snapshot', basicHeader, { method: 'POST' }), env)).status, 405);
  assert.equal(
    (await worker.fetch(request('/v1/eink-snapshot', basicHeader), { ...env, REQUEST_LIMITER: { limit: async () => ({ success: false }) } })).status,
    429
  );
});
