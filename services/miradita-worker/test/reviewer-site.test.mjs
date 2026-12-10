import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync, statSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { resolve, relative } from 'node:path';

const service = fileURLToPath(new URL('../', import.meta.url));
const publicDirectory = resolve(service, 'public');
const pages = ['index.html', 'support.html', 'privacy.html', 'reviewer.html'];

// Deployment contract, not proof of Cloudflare's routing: verify the latter with
// the local/deployed runtime before publishing the support and privacy URLs.
test('reviewer deployment isolates the service and keeps assets ahead of protected API fallback', () => {
  const config = JSON.parse(readFileSync(resolve(service, 'wrangler.reviewer.jsonc'), 'utf8'));
  assert.equal(config.name, 'miradita-reviewer-sandbox');
  assert.equal(config.main, 'src/worker.mjs');
  assert.equal(config.workers_dev, true);
  assert.equal(config.preview_urls, false);
  assert.equal(config.observability.enabled, false);
  assert.equal(config.assets.directory, './public');
  assert.equal(config.assets.run_worker_first, false);
  assert.equal(config.assets.not_found_handling, 'none');
  assert.equal(config.assets.html_handling, 'drop-trailing-slash');
  assert.deepEqual(config.vars, { ENABLE_PUBLIC: 'true', SCENARIO: 'healthy', SYNTHETIC_EMAIL: 'synthetic@example.invalid' });
  assert.equal(config.ratelimits.length, 1);
  assert.equal(config.ratelimits[0].name, 'REQUEST_LIMITER');
  assert.match(config.ratelimits[0].namespace_id, /^[1-9]\d*$/);
  assert.deepEqual(config.ratelimits[0].simple, { limit: 120, period: 60 });
  for (const property of ['account_id', 'routes', 'route', 'services', 'kv_namespaces', 'd1_databases']) assert.ok(!(property in config), property);
  assert.ok(!('SYNTHETIC_PASSWORD' in config.vars));
  assert.ok(!('SESSION_SIGNING_KEY' in config.vars));
});

test('reviewer public pages have usable landmarks and no broken local resource or navigation links', () => {
  for (const page of pages) {
    const html = readFileSync(resolve(publicDirectory, page), 'utf8');
    assert.match(html, /<html\b[^>]*lang="en"/);
    assert.match(html, /<meta\b[^>]*name="viewport"/);
    assert.match(html, /<title>[^<]+<\/title>/);
    assert.equal((html.match(/<h1\b/g) ?? []).length, 1, page);
    assert.match(html, /<main\b[^>]*id="main"/);
    assert.match(html, /href="#main"/);
    for (const path of ['/', '/support', '/privacy', '/reviewer']) assert.ok(html.includes(`href="${path}"`), `${page}: ${path}`);
    for (const [, reference] of html.matchAll(/(?:href|src)="([^"]+)"/g)) {
      if (reference.startsWith('#') || reference.startsWith('mailto:') || reference.startsWith('https://')) continue;
      assert.ok(reference.startsWith('/'), `${page}: use an origin-relative resource URL`);
      const pathname = new URL(reference, 'https://reviewer.example.invalid').pathname;
      const filename = pathname === '/' ? 'index.html' : pathname.slice(1) + (pathname.includes('.') ? '' : '.html');
      assert.ok(statSync(resolve(publicDirectory, filename)).isFile(), `${page}: ${reference}`);
    }
    assert.doesNotMatch(html, /<script\b|<iframe\b|<form\b|https?:\/\/[^"\s]+\.(?:js|css)(?:["?\s])/i);
  }
  assert.equal(readFileSync(resolve(publicDirectory, 'miradita-logo.svg'), 'utf8'), readFileSync(resolve(service, '../../docs/branding/miradita-logo.svg'), 'utf8'));
});

test('reviewer upload directory contains only intended public assets', () => {
  const files = readdirSync(publicDirectory).sort();
  assert.deepEqual(files, [...pages, 'styles.css', 'miradita-logo.svg'].sort());
  for (const file of files) {
    assert.ok(!relative(publicDirectory, resolve(publicDirectory, file)).startsWith('..'));
    const text = readFileSync(resolve(publicDirectory, file), 'utf8');
    assert.doesNotMatch(text, /PRIVATE KEY|SESSION_SIGNING_KEY\s*[=:]|SYNTHETIC_PASSWORD\s*[=:]|Bearer\s+[A-Za-z0-9_-]{20,}|\b(?:TODO|TBD|FIXME)\b|\+1[\s().-]*\d{3}[\s().-]*\d{3}[\s.-]*\d{4}/i);
  }
});
