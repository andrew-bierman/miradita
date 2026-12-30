import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createWorker, einkSnapshot } from '../src/worker.mjs';

const env = {
  SYNTHETIC_PASSWORD: 'synthetic-test-password',
  SESSION_SIGNING_KEY: 'synthetic-unit-test-signing-key-at-least-32-bytes',
};
const epoch = 1792177200000;
const basic = 'Basic ' + Buffer.from(`synthetic@example.invalid:${env.SYNTHETIC_PASSWORD}`, 'utf8').toString('base64');
const makeRequest = (path, authorization, options = {}) =>
  new Request(`http://127.0.0.1:8787${path}`, {
    ...options,
    headers: { ...(authorization ? { authorization } : {}), ...options.headers },
  });

async function loginToken(worker) {
  const res = await worker.fetch(
    makeRequest('/api/collections/users/auth-with-password', null, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ identity: 'synthetic@example.invalid', password: env.SYNTHETIC_PASSWORD }),
    }),
    env,
  );
  assert.equal(res.status, 200);
  return (await res.json()).token;
}

test('GET /v1/eink-snapshot enforces Bearer and explicit Basic auth and rejects anonymous/malformed credentials', async () => {
  const worker = createWorker(() => epoch);
  const token = await loginToken(worker);

  const anon = await worker.fetch(makeRequest('/v1/eink-snapshot'), env);
  assert.equal(anon.status, 401);
  assert.equal(anon.headers.get('x-miradita-data'), 'synthetic');
  assert.equal(anon.headers.get('cache-control'), 'no-store');

  for (const invalid of [
    'Bearer tampered.token',
    'Basic !!!',
    'Basic ' + Buffer.from('synthetic@example.invalid:wrong-secret', 'utf8').toString('base64'),
    'Digest unsupported',
  ]) {
    const res = await worker.fetch(makeRequest('/v1/eink-snapshot', invalid), env);
    assert.equal(res.status, 401);
    const body = await res.text();
    assert.ok(!body.includes(invalid));
    assert.ok(!body.includes('wrong-secret'));
  }

  for (const auth of [`Bearer ${token}`, token, basic]) {
    const res = await worker.fetch(makeRequest('/v1/eink-snapshot', auth), env);
    assert.equal(res.status, 200);
    assert.equal(res.headers.get('x-miradita-data'), 'synthetic');
    assert.equal(res.headers.get('cache-control'), 'no-store');
    assert.equal(res.headers.get('x-content-type-options'), 'nosniff');
    const text = await res.text();
    assert.ok(Buffer.byteLength(text, 'utf8') < 2048);
    assert.ok(!text.includes(env.SYNTHETIC_PASSWORD));
    assert.ok(!text.includes(env.SESSION_SIGNING_KEY));
  }

  for (const method of ['POST', 'PUT', 'DELETE']) {
    const res = await worker.fetch(makeRequest('/v1/eink-snapshot', `Bearer ${token}`, { method }), env);
    assert.equal(res.status, 405);
  }
});

test('GET /v1/eink-snapshot returns compact byte-bounded host telemetry matching synthetic contract', async () => {
  const worker = createWorker(() => epoch);
  const token = await loginToken(worker);

  const res = await worker.fetch(makeRequest('/v1/eink-snapshot', `Bearer ${token}`), env);
  assert.equal(res.status, 200);
  const raw = await res.text();
  const byteLength = Buffer.byteLength(raw, 'utf8');
  assert.ok(byteLength < 2048, `payload must stay under 2 KiB, got ${byteLength} bytes`);

  const snap = JSON.parse(raw);
  assert.equal(snap.v, 1);
  assert.equal(snap.provenance, 'synthetic');
  assert.equal(snap.synthetic, true);
  assert.equal(snap.state, 'fresh');
  assert.equal(snap.ts, new Date(epoch).toISOString());
  assert.equal(snap.updated, new Date(epoch).toISOString());
  assert.equal(snap.age_s, 0);
  assert.equal(snap.stale_after_s, 180);
  assert.equal(snap.hosts.length, 2);

  for (const host of snap.hosts) {
    assert.equal(typeof host.id, 'string');
    assert.equal(typeof host.name, 'string');
    assert.ok(host.name.startsWith('DEMO '));
    assert.ok(['up', 'down'].includes(host.status));
    for (const metric of ['cpu', 'mem', 'disk', 'temp']) {
      assert.equal(typeof host[metric], 'number');
      assert.ok(Number.isFinite(host[metric]));
    }
    assert.ok(host.cpu >= 0 && host.cpu <= 100);
    assert.ok(host.mem >= 0 && host.mem <= 100);
    assert.ok(host.disk >= 0 && host.disk <= 100);
  }

  // Bounded limit query param works and invalid/unknown params are rejected.
  const limited = await (await worker.fetch(makeRequest('/v1/eink-snapshot?limit=1', basic), env)).json();
  assert.equal(limited.hosts.length, 1);
  assert.equal(limited.hosts[0].name, 'DEMO Server');

  for (const badPath of [
    '/v1/eink-snapshot?limit=0',
    '/v1/eink-snapshot?limit=9',
    '/v1/eink-snapshot?limit=abc',
    '/v1/eink-snapshot?limit=1&limit=2',
    '/v1/eink-snapshot?unknown=1',
  ]) {
    assert.equal((await worker.fetch(makeRequest(badPath, basic), env)).status, 400, badPath);
  }

  // Direct helper stays well below 2 KiB for default configuration.
  const directRaw = JSON.stringify(einkSnapshot(Math.floor(epoch / 1000), 'healthy', 4));
  assert.ok(Buffer.byteLength(directRaw, 'utf8') < 2048);
});

test('GET /v1/eink-snapshot respects all SCENARIO bindings and public gating', async () => {
  const worker = createWorker(() => epoch);
  const token = await loginToken(worker);

  const staleRes = await worker.fetch(makeRequest('/v1/eink-snapshot', `Bearer ${token}`), { ...env, SCENARIO: 'stale' });
  assert.equal(staleRes.status, 200);
  const stale = await staleRes.json();
  assert.equal(stale.state, 'stale');
  assert.equal(stale.provenance, 'synthetic');
  assert.ok(stale.age_s >= 900);
  assert.ok(Date.parse(stale.ts) - Date.parse(stale.updated) >= 900000);
  assert.equal(stale.hosts.length, 2);

  const emptyRes = await worker.fetch(makeRequest('/v1/eink-snapshot', basic), { ...env, SCENARIO: 'empty' });
  assert.equal(emptyRes.status, 200);
  const empty = await emptyRes.json();
  assert.equal(empty.state, 'empty');
  assert.equal(empty.provenance, 'synthetic');
  assert.equal(empty.updated, null);
  assert.equal(empty.age_s, null);
  assert.deepEqual(empty.hosts, []);

  assert.equal((await worker.fetch(makeRequest('/v1/eink-snapshot', `Bearer ${token}`), { ...env, SCENARIO: 'offline' })).status, 503);
  assert.equal((await worker.fetch(makeRequest('/v1/eink-snapshot', basic), { ...env, SCENARIO: 'offline' })).status, 503);

  assert.equal((await worker.fetch(makeRequest('/v1/eink-snapshot', `Bearer ${token}`), { ...env, SCENARIO: 'auth-required' })).status, 401);
  assert.equal((await worker.fetch(makeRequest('/v1/eink-snapshot', basic), { ...env, SCENARIO: 'auth-required' })).status, 401);

  // Public deployment gating (ENABLE_PUBLIC + REQUEST_LIMITER) applies to /v1/eink-snapshot.
  const pubReq = () => new Request('https://reviewer.example.invalid/v1/eink-snapshot', { headers: { authorization: basic, 'cf-connecting-ip': '192.0.2.55' } });
  assert.equal((await worker.fetch(pubReq(), env)).status, 503);
  assert.equal((await worker.fetch(pubReq(), { ...env, ENABLE_PUBLIC: 'true', REQUEST_LIMITER: { limit: async () => ({ success: false }) } })).status, 429);
  assert.equal((await worker.fetch(pubReq(), { ...env, ENABLE_PUBLIC: 'true', REQUEST_LIMITER: { limit: async () => ({ success: true }) } })).status, 200);
});
