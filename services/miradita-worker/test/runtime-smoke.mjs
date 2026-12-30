import { readFileSync } from 'node:fs';
import { Miniflare } from 'miniflare';
import assert from 'node:assert/strict';
const password = 'synthetic-local-runtime-password';
const runtime = new Miniflare({ workers: [{ config: {
  name: 'miradita-local', compatibilityDate: '2026-10-16', compatibilityFlags: ['nodejs_compat'],
  manifest: { mainModule: 'worker.js', modulesRoot: process.cwd(), modules: { 'worker.js': {type: 'esm', contents: readFileSync('.out/worker.js','utf8')} } },
  env: Object.fromEntries(Object.entries({ SYNTHETIC_PASSWORD: password, SESSION_SIGNING_KEY: 'synthetic-local-runtime-key-at-least-32-bytes', SCENARIO: 'healthy' }).map(([key,value]) => [key,{type:'text',value}]))
} }] });
try {
  const origin = 'http://127.0.0.1';
  const auth = await runtime.dispatchFetch(origin + '/api/collections/users/auth-with-password', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ identity: 'synthetic@example.invalid', password }) });
  assert.equal(auth.status,200); const {token} = await auth.json();
  const hosts = await runtime.dispatchFetch(origin + '/api/collections/systems/records?perPage=100&page=1', {headers:{authorization:token}});
  assert.equal(hosts.status,200); assert.equal((await hosts.json()).items.length,2);
  const q=new URLSearchParams({filter:"system = 'synthetichost001' && type = '1m'",sort:'-created',perPage:'60'});
  const history=await runtime.dispatchFetch(origin+'/api/collections/system_stats/records?'+q,{headers:{authorization:token}});
  assert.equal(history.status,200); assert.equal((await history.json()).items.length,60);
  const board=await runtime.dispatchFetch(origin+'/api/services',{headers:{authorization:token}}); assert.equal((await board.json())[0].services.length,3);
  const basic = 'Basic ' + Buffer.from('synthetic@example.invalid:' + password).toString('base64');
  for (const path of ['/api/services', '/synthetic/deployment', '/api/services/proxy?group=Synthetic+systems&service=DEMO+queue&index=0', '/v1/eink-snapshot']) {
    assert.equal((await runtime.dispatchFetch(origin + path, {headers: {authorization: basic}})).status, 200);
    assert.equal((await runtime.dispatchFetch(origin + path, {headers: {authorization: 'Bearer ' + token}})).status, 200);
    assert.equal((await runtime.dispatchFetch(origin + path)).status, 401);
  }
  assert.equal((await runtime.dispatchFetch(origin + '/api/collections/systems/records', {headers: {authorization: basic}})).status, 401);
  console.log('Local workerd smoke PASS: direct token hosts=2/history=60; Basic and bearer board/proxy/deployment; anonymous and Basic-on-direct rejected. Synthetic only; no token output.');
} finally { await runtime.dispose(); }
