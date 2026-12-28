import { readFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createWorker } from '../src/worker.mjs';
import { verifySandbox } from './verify-public-sandbox.mjs';

const publicDir = resolve(dirname(fileURLToPath(import.meta.url)), '../public');
const env = {
  ENABLE_PUBLIC: 'true',
  SCENARIO: 'healthy',
  SYNTHETIC_EMAIL: 'synthetic@example.invalid',
  SYNTHETIC_PASSWORD: 'synthetic-sandbox-test-password',
  SESSION_SIGNING_KEY: 'synthetic-unit-test-signing-key-at-least-32-bytes',
  REQUEST_LIMITER: { limit: async () => ({ success: true }) },
};

function makeLocalFetch(worker, overrides = {}) {
  return async (input, init) => {
    const req = new Request(input, init);
    const { pathname } = new URL(req.url);
    if (overrides[pathname]) {
      return overrides[pathname](req);
    }
    const staticMap = {
      '/': ['index.html', 'text/html; charset=utf-8'],
      '/reviewer': ['reviewer.html', 'text/html; charset=utf-8'],
      '/support': ['support.html', 'text/html; charset=utf-8'],
      '/privacy': ['privacy.html', 'text/html; charset=utf-8'],
      '/styles.css': ['styles.css', 'text/css; charset=utf-8'],
      '/miradita-logo.svg': ['miradita-logo.svg', 'image/svg+xml'],
    };
    if (req.method === 'GET' && staticMap[pathname]) {
      const [file, contentType] = staticMap[pathname];
      return new Response(readFileSync(resolve(publicDir, file), 'utf8'), {
        status: 200,
        headers: { 'content-type': contentType },
      });
    }
    return worker.fetch(req, env);
  };
}

test('verifySandbox passes anonymous-only and full authenticated modes against reviewer worker', async () => {
  const worker = createWorker(() => 1792177200000);
  const fetchImpl = makeLocalFetch(worker);

  const anonReport = await verifySandbox({
    origin: 'https://sandbox.example.invalid',
    fetchImpl,
  });
  assert.equal(anonReport.overall, 'PASS', JSON.stringify(anonReport));
  assert.equal(anonReport.authenticatedMode, false);
  assert.equal(anonReport.checksPassed, 4);

  const fullReport = await verifySandbox({
    origin: 'https://sandbox.example.invalid',
    email: env.SYNTHETIC_EMAIL,
    password: env.SYNTHETIC_PASSWORD,
    fetchImpl,
  });
  assert.equal(fullReport.overall, 'PASS', JSON.stringify(fullReport));
  assert.equal(fullReport.authenticatedMode, true);
  assert.equal(fullReport.checksPassed, 7);
  assert.ok(!JSON.stringify(fullReport).includes(env.SYNTHETIC_PASSWORD));
});

test('verifySandbox fails when anonymous protected route leaks 200, omits synthetic header, or echoes password', async () => {
  const worker = createWorker(() => 1792177200000);

  const bypassReport = await verifySandbox({
    origin: 'https://sandbox.example.invalid',
    fetchImpl: makeLocalFetch(worker, {
      '/api/services': () => new Response('[]', { status: 200, headers: { 'x-miradita-data': 'synthetic', 'cache-control': 'no-store' } }),
    }),
  });
  assert.equal(bypassReport.overall, 'FAIL');
  assert.equal(bypassReport.checks.find(c => c.name === 'anonymous_api_401')?.ok, false);

  const echoReport = await verifySandbox({
    origin: 'https://sandbox.example.invalid',
    fetchImpl: makeLocalFetch(worker, {
      '/api/collections/users/auth-with-password': async req => {
        const body = await req.text();
        return new Response(body, { status: 400, headers: { 'x-miradita-data': 'synthetic', 'cache-control': 'no-store' } });
      },
    }),
  });
  assert.equal(echoReport.overall, 'FAIL');
  assert.equal(echoReport.checks.find(c => c.name === 'invalid_login_redaction')?.ok, false);

  const missingPageReport = await verifySandbox({
    origin: 'https://sandbox.example.invalid',
    fetchImpl: makeLocalFetch(worker, {
      '/reviewer': () => new Response('not found', { status: 404 }),
    }),
  });
  assert.equal(missingPageReport.overall, 'FAIL');
  assert.equal(missingPageReport.checks.find(c => c.name === 'public_pages')?.ok, false);
});
