import { readFileSync, readdirSync } from 'node:fs';
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createWorker, deployment } from '../src/worker.mjs';
const env = { SYNTHETIC_PASSWORD: 'synthetic-test-password', SESSION_SIGNING_KEY: 'synthetic-unit-test-signing-key-at-least-32-bytes' };
const epoch = 1792177200000;
const request = (path, token, options = {}) => new Request(`http://127.0.0.1:8787${path}`, { ...options, headers: { ...(token ? { authorization: token } : {}), ...options.headers } });
const login = worker => worker.fetch(request('/api/collections/users/auth-with-password', null, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ identity: 'synthetic@example.invalid', password: env.SYNTHETIC_PASSWORD }) }), env);

test('explicit HTTP Basic source connections authorize operational routes only', async () => {
  const worker = createWorker(() => epoch);
  const basic = 'Basic ' + Buffer.from('synthetic@example.invalid:' + env.SYNTHETIC_PASSWORD, 'utf8').toString('base64');
  const paths = ['/api/services', '/synthetic/deployment', '/api/services/proxy?group=Synthetic+systems&service=DEMO+queue&index=0'];
  for (const path of paths) {
    assert.equal((await worker.fetch(request(path, basic), env)).status, 200);
    assert.equal((await worker.fetch(request(path), env)).status, 401);
  }
  for (const path of ['/api/collections/systems/records', '/api/health']) {
    assert.equal((await worker.fetch(request(path, basic), env)).status, 401);
  }
  for (const invalid of ['Basic !!!', 'Basic ' + Buffer.from('no-colon').toString('base64'), 'Basic ' + Buffer.from('synthetic@example.invalid:wrong').toString('base64'), 'Digest unsupported']) {
    const response = await worker.fetch(request('/api/services', invalid), env);
    assert.equal(response.status, 401);
    assert.ok(!(await response.text()).includes(invalid));
  }
});

test('real client route sequence: authenticate, validate, hosts, 60-point histories and restored token', async () => {
  const worker = createWorker(() => epoch);
  const auth = await login(worker); assert.equal(auth.status, 200);
  const { token, record } = await auth.json(); assert.equal(record.id, 'syntheticuser01');
  const validation = await worker.fetch(request('/api/collections/systems/records?perPage=1', token), env);
  assert.equal(validation.status, 200); assert.equal((await validation.json()).items.length, 1);
  const hosts = await (await worker.fetch(request('/api/collections/systems/records?page=1&perPage=100', token), env)).json();
  assert.equal(hosts.items.length, 2);
  for (const host of hosts.items) {
    const query = new URLSearchParams({ filter: `system = '${host.id}' && type = '1m'`, sort: '-created', perPage: '60' });
    const response = await worker.fetch(request(`/api/collections/system_stats/records?${query}`, token), env);
    const rows = await response.json(); assert.equal(rows.items.length, 60);
    assert.equal(rows.items[0].created, host.updated);
    assert.equal(rows.items[0].stats.cpu, host.info.cpu);
    assert.equal(rows.items[0].stats.mp, host.info.mp);
    assert.equal(rows.items[0].stats.b.reduce((a,b) => a+b), host.info.bb);
    assert.ok(rows.items.every(row => row.stats.mp === row.stats.mu / row.stats.m * 100));
    assert.ok(new Set(rows.items.map(row => row.stats.cpu)).size > 20);
    assert.ok(JSON.stringify(rows).length < 262144);
  }
  assert.equal((await createWorker(() => epoch + 1000).fetch(request('/api/collections/systems/records?perPage=1', token), env)).status, 200);
  assert.equal((await worker.fetch(request('/api/collections/systems/records?perPage=1'), env)).status, 401);
});

test('wrong credentials, expired/tampered/rotated token fail without echoing supplied material', async () => {
  const worker = createWorker(() => epoch), { token } = await (await login(worker)).json();
  for (const [clock, tokenValue, bindings] of [[epoch + 86400000, token, env], [epoch, token + 'x', env], [epoch, token, { ...env, SESSION_SIGNING_KEY: 'rotated-synthetic-key-at-least-32-bytes' }]]) {
    assert.equal((await createWorker(() => clock).fetch(request('/api/collections/systems/records', tokenValue), bindings)).status, 401);
  }
  const bad = await worker.fetch(request('/api/collections/users/auth-with-password', null, { method:'POST', headers:{'content-type':'application/json'}, body: JSON.stringify({identity:'synthetic@example.invalid',password:'do-not-echo-this'}) }), env);
  assert.equal(bad.status,400); assert.ok(!(await bad.text()).includes('do-not-echo'));
});

test('refresh renews a valid session and rejects missing, expired and tampered tokens', async () => {
  const { token } = await (await login(createWorker(() => epoch))).json();
  const path = '/api/collections/users/auth-refresh', post = { method: 'POST' };
  const later = createWorker(() => epoch + 43200000);
  const response = await later.fetch(request(path, token, post), env);
  assert.equal(response.status, 200);
  const renewed = await response.json();
  assert.equal(renewed.record.id, 'syntheticuser01');
  assert.notEqual(renewed.token, token);
  const nextDay = createWorker(() => epoch + 86400000 + 1000);
  assert.equal((await nextDay.fetch(request('/api/collections/systems/records', token), env)).status, 401);
  assert.equal((await nextDay.fetch(request('/api/collections/systems/records', renewed.token), env)).status, 200);
  for (const bad of [null, token + 'x', token]) assert.equal((await nextDay.fetch(request(path, bad, post), env)).status, 401);
  assert.equal((await later.fetch(request(path, token), env)).status, 404);
});

test('authenticated Homepage shapes are complete; current anonymous app transport is explicitly rejected', async () => {
  const worker = createWorker(() => epoch);
  const { token } = await (await login(worker)).json();
  for (const path of ['/api/services', '/api/services/proxy', '/synthetic/deployment', '/api/health']) {
    assert.equal((await worker.fetch(request(path),env)).status,401);
  }
  const board = await (await worker.fetch(request('/api/services',token),env)).json();
  const config = deployment('http://127.0.0.1:8787');
  assert.equal(board[0].services.length,3);
  for (const source of config.sources) {
    const res = await worker.fetch(new Request(source.endpoint,{headers:{authorization:token}}),env); assert.equal(res.status,200);
    const data = await res.json();
    assert.equal(source.provenance,'fixture');
    if (source.homepageBeszel) { assert.equal(data.totalItems,2); assert.equal(data.perPage,500); assert.equal(data.items[0].name,'DEMO Server'); }
    else { assert.equal(data.pending,7); assert.equal(data.claimed,2); assert.equal(data.state,'Fresh'); }
  }
  const paths = ['/api/services/proxy?group=Synthetic+systems&service=DEMO+server&index=0&endpoint=other', '/api/services/proxy?group=Synthetic+systems&service=DEMO+queue&index=0&index=0'];
  for (const path of paths) assert.equal((await worker.fetch(request(path,token),env)).status,400);
});

test('explicit scenario bindings produce stale/empty/outage/auth states and recover without mutation', async () => {
  const worker = createWorker(() => epoch), { token } = await (await login(worker)).json();
  const path='/api/collections/systems/records';
  const stale=await (await worker.fetch(request(path,token),{...env,SCENARIO:'stale'})).json();
  assert.ok(epoch-Date.parse(stale.items[0].updated)>=900000);
  const empty=await (await worker.fetch(request(path,token),{...env,SCENARIO:'empty'})).json(); assert.equal(empty.totalItems,0);
  assert.equal((await worker.fetch(request(path,token),{...env,SCENARIO:'offline'})).status,503);
  assert.equal((await worker.fetch(request(path,token),{...env,SCENARIO:'auth-required'})).status,401);
  assert.equal((await worker.fetch(request(path,token),env)).status,200);
});

test('public disabled, no bindings, writes, oversized body, pagination and unsupported ranges are bounded', async () => {
  const worker=createWorker(()=>epoch), {token}=await(await login(worker)).json();
  assert.equal((await worker.fetch(new Request('https://service.example.invalid/api/health'),env)).status,503);
  assert.equal((await worker.fetch(request('/api/health'),{})).status,503);
  assert.equal((await worker.fetch(request('/api/services',null,{method:'DELETE'}),env)).status,405);
  assert.equal((await worker.fetch(request('/api/collections/users/auth-with-password',null,{method:'POST',headers:{'content-type':'application/json'},body:'x'.repeat(4097)}),env)).status,400);
  assert.equal((await worker.fetch(request('/api/collections/systems/records?perPage=501',token),env)).status,400);
  assert.equal((await worker.fetch(request('/api/collections/system_stats/records?sort=-created&filter=anything',token),env)).status,400);
  assert.equal((await worker.fetch(request('/api/health'),{...env,REQUEST_LIMITER:{limit:async()=>({success:false})}})).status,429);
});

test('public reviewer API requires both enable flag and limiter, and limiter denial precedes login', async () => {
  const worker = createWorker(() => epoch);
  const url = 'https://reviewer.example.invalid/api/collections/users/auth-with-password';
  const body = JSON.stringify({ identity: 'synthetic@example.invalid', password: env.SYNTHETIC_PASSWORD });
  const makeRequest = () => new Request(url, { method: 'POST', headers: { 'content-type': 'application/json', 'cf-connecting-ip': '192.0.2.42' }, body });
  let calls = 0;
  const limiter = { limit: async ({ key }) => { assert.equal(key, '192.0.2.42'); calls++; return { success: true }; } };
  for (const bindings of [env, { ...env, ENABLE_PUBLIC: 'true' }, { ...env, REQUEST_LIMITER: limiter }, { ...env, ENABLE_PUBLIC: 'false', REQUEST_LIMITER: limiter }]) {
    assert.equal((await worker.fetch(makeRequest(), bindings)).status, 503);
  }
  assert.equal(calls, 0);
  assert.equal((await worker.fetch(makeRequest(), { ...env, ENABLE_PUBLIC: 'true', REQUEST_LIMITER: { limit: async () => ({ success: false }) } })).status, 429);
  assert.equal((await worker.fetch(makeRequest(), { ...env, ENABLE_PUBLIC: 'true', REQUEST_LIMITER: limiter })).status, 200);
  assert.equal(calls, 1);
});

test('public reviewer Homepage setup is origin-rebased and credential-free while unknown API stays JSON', async () => {
  const worker = createWorker(() => epoch);
  const publicEnv = { ...env, ENABLE_PUBLIC: 'true', REQUEST_LIMITER: { limit: async () => ({ success: true }) } };
  const origin = 'https://reviewer.example.invalid';
  const basic = 'Basic ' + Buffer.from('synthetic@example.invalid:' + env.SYNTHETIC_PASSWORD).toString('base64');
  const fetch = (path, authorization) => worker.fetch(new Request(origin + path, { headers: authorization ? { authorization } : {} }), publicEnv);
  for (const path of ['/api/services', '/synthetic/deployment', '/api/unknown']) assert.equal((await fetch(path)).status, 401);
  const response = await fetch('/synthetic/deployment', basic);
  assert.equal(response.status, 200);
  const text = await response.text();
  assert.ok(!text.includes(env.SYNTHETIC_PASSWORD));
  assert.ok(!text.includes(env.SESSION_SIGNING_KEY));
  assert.doesNotMatch(text, /"(?:authorization|credential|password|token)"\s*:/i);
  const config = JSON.parse(text);
  assert.equal(config.boardURL, origin + '/api/services');
  assert.equal(config.sources.length, 3);
  for (const source of config.sources) {
    const endpoint = new URL(source.endpoint);
    assert.equal(endpoint.origin, origin);
    assert.equal(endpoint.username, '');
    assert.equal(endpoint.password, '');
    assert.equal(source.provenance, 'fixture');
    assert.equal((await worker.fetch(new Request(source.endpoint, { headers: { authorization: basic } }), publicEnv)).status, 200);
  }
  const unknown = await fetch('/api/unknown', basic);
  assert.equal(unknown.status, 401); // Basic remains scoped to known operational routes.
  assert.match(unknown.headers.get('content-type'), /^application\/json/);
  const auth = await worker.fetch(new Request(origin + '/api/collections/users/auth-with-password', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ identity: 'synthetic@example.invalid', password: env.SYNTHETIC_PASSWORD }) }), publicEnv);
  const { token } = await auth.json();
  assert.equal((await fetch('/api/unknown', token)).status, 404);
});

test('compact reviewer attachment matches public deployment and protected routes', async () => {
  const folder = new URL('./reviewer/', import.meta.url);
  assert.deepEqual(readdirSync(folder).sort(), ['README.txt', 'reviewer-source.json']);
  const text = readFileSync(new URL('reviewer-source.json', folder), 'utf8').trimEnd();
  const origin = 'https://reviewer.example.invalid';
  const attachment = JSON.parse(text);
  assert.equal(text, JSON.stringify(attachment));
  assert.doesNotMatch(text, /password|authorization|token|secret|apiKey/i);
  const worker = createWorker(() => epoch);
  const bindings = { ...env, ENABLE_PUBLIC: 'true', REQUEST_LIMITER: { limit: async () => ({ success: true }) } };
  const headers = { authorization: 'Basic ' + Buffer.from('synthetic@example.invalid:' + env.SYNTHETIC_PASSWORD).toString('base64') };
  for (const base of [origin, 'http://127.0.0.1:8787']) {
    const document = JSON.parse(text.replaceAll(origin, base));
    const response = await worker.fetch(new Request(base + '/synthetic/deployment', { headers }), bindings);
    assert.equal(response.status, 200);
    assert.deepEqual(document, await response.json());
    assert.deepEqual(document.sources.map(s => s.id), ['synthetic-overview', 'synthetic-host', 'synthetic-queue']);
    for (const url of [document.boardURL, ...document.sources.map(s => s.endpoint)]) {
      assert.equal(new URL(url).origin, base);
      assert.equal((await worker.fetch(new Request(url), bindings)).status, 401);
      assert.equal((await worker.fetch(new Request(url, { headers }), bindings)).status, 200);
    }
  }
});

test('auth, body streaming, scenario, and pagination guardrails reject malformed inputs', async () => {
  const worker = createWorker(() => epoch);
  const { token } = await (await login(worker)).json();

  // Oversized Basic header, invalid UTF-8, empty identity, wrong identity
  const badUtf8Basic = 'Basic ' + Buffer.from([0xff, 0xfe, 0x3a, 0x78]).toString('base64');
  const emptyUserBasic = 'Basic ' + Buffer.from(':' + env.SYNTHETIC_PASSWORD, 'utf8').toString('base64');
  const wrongUserBasic = 'Basic ' + Buffer.from('other@example.invalid:' + env.SYNTHETIC_PASSWORD, 'utf8').toString('base64');
  const hugeBasic = 'Basic ' + 'A'.repeat(16400);
  for (const auth of [badUtf8Basic, emptyUserBasic, wrongUserBasic, hugeBasic]) {
    assert.equal((await worker.fetch(request('/api/services', auth), env)).status, 401);
  }

  // Bearer token length > 1024, missing dot, and exp beyond 24h window
  assert.equal((await worker.fetch(request('/api/health', 'Bearer ' + 'a'.repeat(1025)), env)).status, 401);
  assert.equal((await worker.fetch(request('/api/health', 'Bearer nodot'), env)).status, 401);
  assert.equal((await createWorker(() => epoch - 1000).fetch(request('/api/health', token), env)).status, 401);

  // Login / refresh query and body validation (including chunked stream > 4096 without content-length)
  assert.equal((await worker.fetch(request('/api/collections/users/auth-with-password?extra=1', null, {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ identity: 'synthetic@example.invalid', password: env.SYNTHETIC_PASSWORD })
  }), env)).status, 400);
  assert.equal((await worker.fetch(request('/api/collections/users/auth-refresh?extra=1', token, { method: 'POST' }), env)).status, 400);
  assert.equal((await worker.fetch(request('/api/collections/users/auth-with-password', null, {
    method: 'POST',
    headers: { 'content-type': 'text/plain' },
    body: JSON.stringify({ identity: 'synthetic@example.invalid', password: env.SYNTHETIC_PASSWORD })
  }), env)).status, 400);
  assert.equal((await worker.fetch(request('/api/collections/users/auth-with-password', null, {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ identity: 123, password: env.SYNTHETIC_PASSWORD })
  }), env)).status, 400);

  const stream = new ReadableStream({
    start(controller) {
      controller.enqueue(new Uint8Array(2500).fill(120));
      controller.enqueue(new Uint8Array(2500).fill(120));
      controller.close();
    }
  });
  assert.equal((await worker.fetch(new Request('http://127.0.0.1:8787/api/collections/users/auth-with-password', {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: stream,
    duplex: 'half'
  }), env)).status, 400);

  // Unsupported method, unknown scenario, and zero/invalid pagination
  assert.equal((await worker.fetch(request('/api/health', token, { method: 'PUT' }), env)).status, 405);
  assert.equal((await worker.fetch(request('/api/health', token), { ...env, SCENARIO: 'bogus' })).status, 503);
  assert.equal((await worker.fetch(request('/api/collections/systems/records?page=0', token), env)).status, 400);
  assert.equal((await worker.fetch(request('/api/collections/systems/records?perPage=0', token), env)).status, 400);
});

test('auth-refresh, proxy widget bindings, rate limiter, and read-only method guards', async () => {
  const worker = createWorker(() => epoch);
  const { token } = await (await login(worker)).json();

  // auth-refresh: rejects query string, unauthenticated/auth-required, and refreshes valid tokens
  assert.equal((await worker.fetch(request('/api/collections/users/auth-refresh?extra=1', token, { method: 'POST' }), env)).status, 400);
  assert.equal((await worker.fetch(request('/api/collections/users/auth-refresh', null, { method: 'POST' }), env)).status, 401);
  assert.equal((await worker.fetch(request('/api/collections/users/auth-refresh', token, { method: 'POST' }), { ...env, SCENARIO: 'auth-required' })).status, 401);
  const refreshed = await worker.fetch(request('/api/collections/users/auth-refresh', token, { method: 'POST' }), env);
  assert.equal(refreshed.status, 200);
  const refreshedBody = await refreshed.json();
  assert.equal(refreshedBody.synthetic, true);
  assert.ok(refreshedBody.token);

  // /api/services/proxy: DEMO systems & DEMO server succeed, invalid bindings fail with 400
  for (const service of ['DEMO systems', 'DEMO server']) {
    const res = await worker.fetch(request(`/api/services/proxy?group=Synthetic+systems&service=${encodeURIComponent(service)}&index=0&endpoint=systems`, token), env);
    assert.equal(res.status, 200);
    assert.equal((await res.json()).items.length, 2);
  }
  assert.equal((await worker.fetch(request('/api/services/proxy?group=Synthetic+systems&service=DEMO+queue&index=0&endpoint=systems', token), env)).status, 400);
  assert.equal((await worker.fetch(request('/api/services/proxy?group=Other&service=DEMO+queue&index=0', token), env)).status, 400);
  assert.equal((await worker.fetch(request('/api/services/proxy?group=Synthetic+systems&service=DEMO+queue&index=1', token), env)).status, 400);

  // POST to read-only endpoint -> 405, unknown GET route -> 404
  assert.equal((await worker.fetch(request('/api/health', token, { method: 'POST' }), env)).status, 405);
  assert.equal((await worker.fetch(request('/api/unknown', token), env)).status, 404);

  // Rate limiter and public host gating
  assert.equal((await worker.fetch(request('/api/health', token), { ...env, REQUEST_LIMITER: { limit: async () => ({ success: false }) } })).status, 429);
  assert.equal((await worker.fetch(new Request('https://demo.example.invalid/api/health'), env)).status, 503);
});

test('cached HMAC signing keys support concurrent auth and clean rotation past cache capacity', async () => {
  const worker = createWorker(() => epoch);
  const rotatedKeys = Array.from({ length: 12 }, (_, i) => `synthetic-rotated-signing-key-${String(i).padStart(2, '0')}-padding`);
  const tokens = await Promise.all(
    rotatedKeys.map(async (SESSION_SIGNING_KEY) => {
      const res = await worker.fetch(request('/api/collections/users/auth-with-password', null, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ identity: 'synthetic@example.invalid', password: env.SYNTHETIC_PASSWORD })
      }), { ...env, SESSION_SIGNING_KEY });
      assert.equal(res.status, 200);
      return (await res.json()).token;
    })
  );

  // Every key verifies its own token concurrently and rejects tokens signed by other keys
  const checks = await Promise.all(
    rotatedKeys.map(async (SESSION_SIGNING_KEY, i) => {
      const own = await worker.fetch(request('/api/health', tokens[i]), { ...env, SESSION_SIGNING_KEY });
      const other = await worker.fetch(request('/api/health', tokens[(i + 1) % tokens.length]), { ...env, SESSION_SIGNING_KEY });
      return [own.status, other.status];
    })
  );
  for (const [ownStatus, otherStatus] of checks) {
    assert.equal(ownStatus, 200);
    assert.equal(otherStatus, 401);
  }
});
