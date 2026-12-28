#!/usr/bin/env node
/**
 * Public App Store Review sandbox verifier for Miradita (#13).
 *
 * Anonymous checks (always run):
 *   - Public info pages (/, /reviewer, /support, /privacy) return HTTP 200 HTML with no scripts/forms.
 *   - Static assets (/styles.css, /miradita-logo.svg) return HTTP 200.
 *   - Protected Beszel & Homepage API routes reject anonymous requests with HTTP 401,
 *     x-miradita-data: synthetic, and cache-control: no-store.
 *   - Bad login returns HTTP 400 without echoing supplied password material.
 *
 * Authenticated checks (opt-in via MIRADITA_SANDBOX_PASSWORD env var; never pass secrets on argv):
 *   - Direct Beszel auth-with-password -> systems (2 hosts) -> 60-point 1m history -> auth-refresh.
 *   - Confirms HTTP Basic is rejected (401) on direct Beszel collection/health routes.
 *   - Homepage HTTP Basic -> /api/services, /synthetic/deployment (origin-rebased, credential-free),
 *     and /api/services/proxy (DEMO systems, DEMO server, DEMO queue).
 */

import { pathToFileURL } from 'node:url';

const PUBLIC_PAGES = ['/', '/reviewer', '/support', '/privacy'];
const PUBLIC_ASSETS = ['/styles.css', '/miradita-logo.svg'];
const PROTECTED_ROUTES = [
  '/api/collections/systems/records',
  '/api/collections/system_stats/records',
  '/api/health',
  '/api/services',
  '/synthetic/deployment',
  '/api/services/proxy?group=Synthetic+systems&service=DEMO+queue&index=0',
];
const HOMEPAGE_PROXY_QUERIES = [
  { group: 'Synthetic systems', service: 'DEMO systems', index: '0', endpoint: 'systems' },
  { group: 'Synthetic systems', service: 'DEMO server', index: '0', endpoint: 'systems' },
  { group: 'Synthetic systems', service: 'DEMO queue', index: '0' },
];

function assertSyntheticHeaders(response, label) {
  const dataHeader = response.headers.get('x-miradita-data');
  const cacheControl = response.headers.get('cache-control') ?? '';
  if (dataHeader !== 'synthetic') {
    return `${label}: missing x-miradita-data=synthetic (got ${JSON.stringify(dataHeader)})`;
  }
  if (!cacheControl.toLowerCase().includes('no-store')) {
    return `${label}: missing cache-control no-store (got ${JSON.stringify(cacheControl)})`;
  }
  return null;
}

export async function verifySandbox({
  origin,
  email = 'synthetic@example.invalid',
  password = '',
  fetchImpl = globalThis.fetch,
}) {
  const parsedOrigin = new URL(origin);
  if (parsedOrigin.protocol !== 'https:' && parsedOrigin.protocol !== 'http:') {
    throw new Error(`Unsupported origin protocol: ${parsedOrigin.protocol}`);
  }
  const base = parsedOrigin.origin;
  const checks = [];
  const record = (name, ok, detail) => checks.push({ name, ok: Boolean(ok), detail });

  // 1. Anonymous public HTML pages
  const badPages = [];
  for (const page of PUBLIC_PAGES) {
    const res = await fetchImpl(base + page, { redirect: 'follow' });
    const text = await res.text();
    if (res.status !== 200) {
      badPages.push(`${page}=HTTP ${res.status}`);
    } else if (/<script\b|<iframe\b|<form\b/i.test(text)) {
      badPages.push(`${page}=unexpected script/iframe/form`);
    } else if (/SESSION_SIGNING_KEY\s*[=:]|SYNTHETIC_PASSWORD\s*[=:]/i.test(text)) {
      badPages.push(`${page}=leaked secret marker`);
    }
  }
  record(
    'public_pages',
    badPages.length === 0,
    badPages.length === 0 ? `${PUBLIC_PAGES.length}/${PUBLIC_PAGES.length} public pages HTTP 200` : badPages.join('; '),
  );

  // 2. Public static assets
  const badAssets = [];
  for (const asset of PUBLIC_ASSETS) {
    const res = await fetchImpl(base + asset, { redirect: 'follow' });
    const body = await res.text();
    if (res.status !== 200 || body.length === 0) {
      badAssets.push(`${asset}=HTTP ${res.status}`);
    }
  }
  record(
    'public_assets',
    badAssets.length === 0,
    badAssets.length === 0 ? `${PUBLIC_ASSETS.length}/${PUBLIC_ASSETS.length} assets HTTP 200` : badAssets.join('; '),
  );

  // 3. Anonymous protected routes must fail closed (401 + synthetic headers)
  const badAnon = [];
  for (const route of PROTECTED_ROUTES) {
    const res = await fetchImpl(base + route);
    await res.text();
    if (res.status !== 401) {
      badAnon.push(`${route}=HTTP ${res.status} (want 401)`);
      continue;
    }
    const headerErr = assertSyntheticHeaders(res, route);
    if (headerErr) badAnon.push(headerErr);
  }
  record(
    'anonymous_api_401',
    badAnon.length === 0,
    badAnon.length === 0 ? `${PROTECTED_ROUTES.length}/${PROTECTED_ROUTES.length} routes rejected anonymous with 401 + synthetic headers` : badAnon.join('; '),
  );

  // 4. Invalid login must reject with 400 and never echo supplied password
  const probeSecret = 'invalid-probe-password-do-not-echo';
  const badLoginRes = await fetchImpl(base + '/api/collections/users/auth-with-password', {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ identity: email, password: probeSecret }),
  });
  const badLoginText = await badLoginRes.text();
  const badLoginProblems = [];
  if (badLoginRes.status !== 400) badLoginProblems.push(`HTTP ${badLoginRes.status} (want 400)`);
  if (badLoginText.includes(probeSecret)) badLoginProblems.push('echoed supplied password');
  const badLoginHdr = assertSyntheticHeaders(badLoginRes, 'bad_login');
  if (badLoginHdr) badLoginProblems.push(badLoginHdr);
  record(
    'invalid_login_redaction',
    badLoginProblems.length === 0,
    badLoginProblems.length === 0 ? 'HTTP 400 without echoing credentials' : badLoginProblems.join('; '),
  );

  // 5. Optional authenticated Beszel + Homepage verification (when password supplied via env)
  const authenticatedMode = Boolean(password);
  if (authenticatedMode) {
    const loginRes = await fetchImpl(base + '/api/collections/users/auth-with-password', {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ identity: email, password }),
    });
    const loginData = loginRes.status === 200 ? await loginRes.json() : null;
    const token = loginData?.token ?? '';
    if (loginRes.status !== 200 || !token) {
      record('beszel_auth', false, `login failed with HTTP ${loginRes.status}`);
    } else {
      record('beszel_auth', true, `authenticated record=${loginData?.record?.id ?? 'unknown'}`);

      // Systems + 60-point 1m history + refresh
      const sysRes = await fetchImpl(base + '/api/collections/systems/records?page=1&perPage=100', {
        headers: { authorization: token },
      });
      const sysData = sysRes.status === 200 ? await sysRes.json() : null;
      const hosts = sysData?.items ?? [];
      const historyProblems = [];
      if (sysRes.status !== 200 || hosts.length < 2) {
        historyProblems.push(`systems HTTP ${sysRes.status}, count=${hosts.length}`);
      } else {
        for (const host of hosts) {
          const qs = new URLSearchParams({
            filter: `system = '${host.id}' && type = '1m'`,
            sort: '-created',
            perPage: '60',
          });
          const histRes = await fetchImpl(`${base}/api/collections/system_stats/records?${qs}`, {
            headers: { authorization: token },
          });
          const histData = histRes.status === 200 ? await histRes.json() : null;
          if (histRes.status !== 200 || (histData?.items?.length ?? 0) !== 60) {
            historyProblems.push(`${host.id} history HTTP ${histRes.status} items=${histData?.items?.length ?? 0}`);
          }
        }
      }
      const refreshRes = await fetchImpl(base + '/api/collections/users/auth-refresh', {
        method: 'POST',
        headers: { authorization: token },
      });
      if (refreshRes.status !== 200) historyProblems.push(`auth-refresh HTTP ${refreshRes.status}`);
      record(
        'beszel_hosts_history_refresh',
        historyProblems.length === 0,
        historyProblems.length === 0 ? `${hosts.length} hosts, 60-pt histories, auth-refresh HTTP 200` : historyProblems.join('; '),
      );
    }

    // Homepage HTTP Basic checks (and confirm Basic is rejected on direct Beszel routes)
    const basic = 'Basic ' + Buffer.from(`${email}:${password}`, 'utf8').toString('base64');
    const hpProblems = [];
    const directBasicRes = await fetchImpl(base + '/api/collections/systems/records', {
      headers: { authorization: basic },
    });
    if (directBasicRes.status !== 401) {
      hpProblems.push(`Basic on direct Beszel returned HTTP ${directBasicRes.status} (want 401)`);
    }
    const boardRes = await fetchImpl(base + '/api/services', { headers: { authorization: basic } });
    if (boardRes.status !== 200) hpProblems.push(`/api/services HTTP ${boardRes.status}`);

    const depRes = await fetchImpl(base + '/synthetic/deployment', { headers: { authorization: basic } });
    if (depRes.status !== 200) {
      hpProblems.push(`/synthetic/deployment HTTP ${depRes.status}`);
    } else {
      const depText = await depRes.text();
      const dep = JSON.parse(depText);
      const boardURL = String(dep.boardURL ?? '');
      if (!boardURL.startsWith(base + '/')) {
        hpProblems.push(`boardURL ${JSON.stringify(boardURL)} not rebased to ${base}`);
      }
      if (depText.includes(password)) {
        hpProblems.push('deployment JSON echoed password');
      }
    }

    for (const params of HOMEPAGE_PROXY_QUERIES) {
      const qs = new URLSearchParams(params);
      const proxyRes = await fetchImpl(`${base}/api/services/proxy?${qs}`, {
        headers: { authorization: basic },
      });
      if (proxyRes.status !== 200) hpProblems.push(`proxy(${params.service}) HTTP ${proxyRes.status}`);
    }
    record(
      'homepage_basic_and_deployment',
      hpProblems.length === 0,
      hpProblems.length === 0 ? 'Basic board, origin-rebased deployment, 3 proxies OK; direct Beszel Basic rejected (401)' : hpProblems.join('; '),
    );
  }

  const passed = checks.filter(c => c.ok).length;
  return {
    issue: 'andrew-bierman/miradita#13',
    origin: base,
    authenticatedMode,
    overall: passed === checks.length ? 'PASS' : 'FAIL',
    checksPassed: passed,
    checksTotal: checks.length,
    checks,
  };
}

function parseArgs(argv) {
  let origin = process.env.MIRADITA_SANDBOX_ORIGIN ?? 'https://miradita-reviewer-sandbox.abbierman101.workers.dev';
  let asJson = false;
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === '--help' || arg === '-h') {
      console.log(`Usage: node test/verify-public-sandbox.mjs [--origin URL] [--json]

Environment:
  MIRADITA_SANDBOX_ORIGIN    Target sandbox origin (default: https://miradita-reviewer-sandbox.abbierman101.workers.dev)
  MIRADITA_SANDBOX_EMAIL     Dedicated synthetic identity (default: synthetic@example.invalid)
  MIRADITA_SANDBOX_PASSWORD  Optional dedicated password to also run authenticated Beszel + Homepage checks`);
      process.exit(0);
    } else if (arg === '--json') {
      asJson = true;
    } else if (arg === '--origin') {
      if (i + 1 >= argv.length) throw new Error('--origin requires a value');
      origin = argv[++i];
    } else if (arg.startsWith('--origin=')) {
      origin = arg.slice('--origin='.length);
    } else {
      throw new Error(`Unknown argument: ${arg}`);
    }
  }
  return { origin, asJson };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try {
    const { origin, asJson } = parseArgs(process.argv.slice(2));
    const report = await verifySandbox({
      origin,
      email: process.env.MIRADITA_SANDBOX_EMAIL || 'synthetic@example.invalid',
      password: process.env.MIRADITA_SANDBOX_PASSWORD || '',
    });
    if (asJson) {
      console.log(JSON.stringify(report, null, 2));
    } else {
      console.log(`Miradita Public Sandbox Verification (${report.overall}) — ${report.origin}`);
      console.log(`Mode: ${report.authenticatedMode ? 'anonymous + authenticated' : 'anonymous-only'} (${report.checksPassed}/${report.checksTotal} passed)`);
      for (const c of report.checks) {
        console.log(`  ${c.ok ? 'PASS' : 'FAIL'}  ${c.name}: ${c.detail}`);
      }
    }
    process.exit(report.overall === 'PASS' ? 0 : 1);
  } catch (err) {
    console.error(`verify-public-sandbox error: ${err.message}`);
    process.exit(2);
  }
}
