import assert from 'node:assert/strict';
import { test } from 'node:test';
import { createBeszelClient } from '../src/beszel.mjs';
import { ACCOUNT, startHub, system } from './fake-hub.mjs';

const client = (hub, options = {}) => createBeszelClient({ hubUrl: hub.url, ...ACCOUNT, ...options });
const names = ({ records }) => records.map(({ name }) => name);

test('signs in once and reuses the session', async (t) => {
  const hub = await startHub(t, [system(1)]);
  const { listSystems } = client(hub);
  assert.deepEqual(names(await listSystems()), ['node-1']);
  await listSystems();
  assert.deepEqual(hub.calls, ['auth-with-password', 'list', 'list']);
});

test('an expired session signs in again instead of reporting an empty fleet', async (t) => {
  const hub = await startHub(t, [system(1)]);
  const { listSystems } = client(hub);
  await listSystems();
  hub.validToken = 'expired-elsewhere';
  hub.calls.length = 0;
  assert.deepEqual(names(await listSystems()), ['node-1']);
  assert.deepEqual(hub.calls, ['list', 'auth-refresh', 'auth-with-password', 'list']);
});

test('an empty fleet is believed once the hub confirms the session', async (t) => {
  const hub = await startHub(t, []);
  const { listSystems } = client(hub);
  await listSystems();
  hub.calls.length = 0;
  assert.deepEqual((await listSystems()).records, []);
  assert.deepEqual(hub.calls, ['list', 'auth-refresh']);
});

test('reads every page of a large fleet', async (t) => {
  const hub = await startHub(t, Array.from({ length: 1_201 }, (_, i) => system(i)));
  assert.equal((await client(hub).listSystems()).records.length, 1_201);
  assert.equal(hub.calls.filter((call) => call === 'list').length, 3);
});

test('separates a rejected account, an outage and a hub that never answers', async (t) => {
  const hub = await startHub(t, [system(1)]);
  await assert.rejects(client(hub, { password: 'wrong' }).listSystems(), { kind: 'auth' });
  hub.failWith = 502;
  await assert.rejects(client(hub).listSystems(), { kind: 'http', status: 502 });
  hub.failWith = null;
  hub.hang = true;
  await assert.rejects(client(hub, { deadlineMs: 50 }).listSystems(), { kind: 'network', message: 'Hub did not answer in time.' });
});

test('never follows a redirect, which would forward the password', async () => {
  const seen = [];
  const fetch = async (url, init) => {
    seen.push([String(url), init.redirect]);
    return new Response(null, { status: 307, headers: { location: 'https://elsewhere.example/' } });
  };
  const { listSystems } = createBeszelClient({ hubUrl: new URL('https://hub.example/base/'), ...ACCOUNT, fetch });
  await assert.rejects(listSystems(), { kind: 'http', status: 307 });
  assert.deepEqual(seen, [['https://hub.example/base/api/collections/users/auth-with-password', 'manual']]);
});
