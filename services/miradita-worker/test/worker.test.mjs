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
