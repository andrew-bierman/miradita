import assert from 'node:assert/strict';
import { test } from 'node:test';
import { loadConfig } from '../src/config.mjs';

const base = { MIRADITA_BESZEL_URL: 'https://hub.example/beszel', MIRADITA_BESZEL_EMAIL: 'viewer@example.invalid', MIRADITA_BESZEL_PASSWORD: 'hub-password' };
const token = 'a-long-enough-token';

test('defaults to this machine only', () => {
  const config = loadConfig(base);
  assert.deepEqual([config.host, config.port, config.token], ['127.0.0.1', 8788, null]);
  assert.equal(config.hubUrl.href, 'https://hub.example/beszel/');
});

test('reaching the network takes a token or an explicit choice to go without', () => {
  const open = { ...base, MIRADITA_GATEWAY_HOST: '0.0.0.0' };
  assert.throws(() => loadConfig(open), /MIRADITA_GATEWAY_TOKEN/);
  assert.equal(loadConfig({ ...open, MIRADITA_GATEWAY_PUBLIC_READ: 'true' }).token, null);
  assert.equal(loadConfig({ ...open, MIRADITA_GATEWAY_TOKEN: token }).token, token);
  assert.throws(() => loadConfig({ ...open, MIRADITA_GATEWAY_TOKEN: token, MIRADITA_GATEWAY_PUBLIC_READ: 'true' }), /not both/);
});

test('reads secrets from files', () => {
  const { MIRADITA_BESZEL_PASSWORD: _, ...rest } = base;
  assert.equal(loadConfig({ ...rest, MIRADITA_BESZEL_PASSWORD_FILE: '/run/secrets/hub' }, () => ' spaced password \n').password, ' spaced password ');
  assert.throws(() => loadConfig({ ...rest, MIRADITA_BESZEL_PASSWORD_FILE: '/missing' }, () => { throw new Error('ENOENT'); }), /could not be read/);
});

test('rejects unusable values without repeating them', () => {
  for (const [name, value] of [
    ['MIRADITA_BESZEL_URL', 'ftp://secret-value/'],
    ['MIRADITA_BESZEL_URL', 'https://user:secret-value@hub.example/'],
    ['MIRADITA_GATEWAY_PORT', '99999'],
    ['MIRADITA_GATEWAY_TOKEN', 'short'],
    ['MIRADITA_GATEWAY_TOKEN', 'secret-value with spaces'],
  ]) {
    assert.throws(() => loadConfig({ ...base, [name]: value }), (error) => error.message.includes(name) && !error.message.includes(value));
  }
});
