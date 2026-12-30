import assert from 'node:assert/strict';
import { request as httpRequest } from 'node:http';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { parseQueryOptions } from '../../../targets/web-kiosk/src/app.mjs';
import { parseKioskPayload } from '../../../targets/web-kiosk/src/contracts.mjs';
import { createBeszelClient } from '../src/beszel.mjs';
import { createFleetSource } from '../src/fleet.mjs';
import { createGatewayServer, loadKiosk } from '../src/server.mjs';
import { ACCOUNT, listen, startHub, system } from './fake-hub.mjs';

const kiosk = loadKiosk(fileURLToPath(new URL('../../../targets/web-kiosk/', import.meta.url)));
const TOKEN = 'synthetic-access-token';

async function startGateway(t, { token = TOKEN, systems = [system(1)], ...options } = {}) {
  const hub = await startHub(t, systems);
  const { listSystems } = createBeszelClient({ hubUrl: hub.url, ...ACCOUNT });
  const source = createFleetSource({ listSystems });
  const url = await listen(t, createGatewayServer({ source, kiosk, token, ...options }));
  const get = (path, headers = {}, init = {}) => fetch(url + path, { redirect: 'manual', headers: token ? { authorization: `Bearer ${token}`, ...headers } : headers, ...init });
  return { hub, url, get };
}

/** fetch() normalizes paths and refuses to set Host. */
const rawStatus = (url, path, headers = {}) => new Promise((resolve, reject) => {
  const { hostname, port } = new URL(url);
  httpRequest({ hostname, port, path, headers }, (response) => { response.resume(); resolve(response.statusCode); }).on('error', reject).end();
});

test('serves live hub data that the kiosk accepts, from end to end', async (t) => {
  const { get } = await startGateway(t);
  for (const path of ['/v1/eink-snapshot', '/v1/systems']) {
    const response = await get(path);
    assert.equal(response.status, 200);
    assert.match(JSON.stringify(parseKioskPayload(await response.text())), /node-1/);
  }
});

test('requires the token for data and accepts it as Bearer or Basic', async (t) => {
  const { hub, get } = await startGateway(t);
  const basic = (value) => `Basic ${Buffer.from(value).toString('base64')}`;
  for (const authorization of ['', 'Bearer wrong', basic('panel:wrong'), basic(TOKEN.slice(1))]) {
    assert.equal((await get('/v1/systems', { authorization })).status, 401);
  }
  assert.deepEqual(hub.calls, [], 'a rejected display never reaches the hub');
  assert.equal((await get('/v1/systems', { authorization: basic(`panel:${TOKEN}`) })).status, 200);
});

test('an unchanged reading costs a bodiless 304', async (t) => {
  const { get } = await startGateway(t);
  const etag = (await get('/v1/systems')).headers.get('etag');
  for (const validator of [etag, `W/${etag}`]) {
    const response = await get('/v1/systems', { 'if-none-match': validator });
    assert.equal(response.status, 304);
    assert.equal(await response.text(), '');
  }
  assert.equal((await get('/v1/systems', { 'if-none-match': '"other"' })).status, 200);
});

test('a hub outage without an earlier reading is a 503 with Retry-After', async (t) => {
  const { hub, get } = await startGateway(t);
  assert.deepEqual(await (await get('/healthz')).json(), { status: 'starting' });
  hub.failWith = 500;
  const response = await get('/v1/eink-snapshot');
  assert.equal(response.status, 503);
  assert.ok(Number(response.headers.get('retry-after')) >= 1);
  assert.deepEqual(await (await get('/healthz')).json(), { status: 'degraded' });
});

test('opening the gateway shows live hosts, and keeps display options', async (t) => {
  const { url, get } = await startGateway(t);
  const location = (await get('/?theme=light')).headers.get('location');
  const options = parseQueryOptions(new URL(location, url).search);
  assert.equal(options.endpointUrl, `${url}/v1/systems`);
  assert.equal(options.theme, 'light');
  const page = await get(location);
  assert.equal(page.status, 200);
  assert.match(page.headers.get('content-type'), /^text\/html/);
  assert.equal((await get('/?demo=1')).status, 200);
  const secure = await get('/', { 'x-forwarded-proto': 'https' });
  assert.match(decodeURIComponent(secure.headers.get('location')), /endpoint=https:/);
});

test('serves every module the kiosk page loads, and nothing else', async (t) => {
  const { url, get } = await startGateway(t);
  for (const path of kiosk.keys()) {
    if (path === '/') continue;
    const response = await get(path);
    assert.equal(response.status, 200, path);
    assert.match(response.headers.get('content-type'), path.endsWith('.css') ? /^text\/css/ : /^text\/javascript/);
  }
  for (const path of ['/README.md', '/test/boot.test.mjs', '/../README.md', '/src/..%2f..%2fpackage.json', '//etc/passwd']) {
    assert.equal(await rawStatus(url, path), 404, path);
  }
});

test('without a token, refuses names that public DNS could point here', async (t) => {
  const { url } = await startGateway(t, { token: null, allowedHosts: ['status.example.com'] });
  assert.equal(await rawStatus(url, '/v1/systems', { host: 'attacker.example' }), 421);
  for (const host of ['127.0.0.1:8788', '[::1]:8788', 'nas:8788', 'nas.local', 'STATUS.example.com']) {
    assert.equal(await rawStatus(url, '/v1/systems', { host }), 200, host);
  }
});

test('is read-only', async (t) => {
  const { hub, get } = await startGateway(t);
  assert.equal((await get('/v1/systems', {}, { method: 'POST', body: '{}' })).status, 405);
  assert.deepEqual(hub.calls, []);
  const head = await get('/v1/systems', {}, { method: 'HEAD' });
  assert.equal(head.status, 200);
  assert.ok(Number(head.headers.get('content-length')) > 0);
});
