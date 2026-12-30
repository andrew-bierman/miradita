import { timingSafeEqual } from 'node:crypto';

const encoder = new TextEncoder();
const utf8Decoder = new TextDecoder();
const fatalUtf8Decoder = new TextDecoder('utf-8', { fatal: true });
const hostIDs = ['synthetichost001', 'synthetichost002'];
const accountID = 'syntheticuser01';
const provenance = 'MIRADITA SYNTHETIC DATA — no real systems';
const headers = { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store', 'x-content-type-options': 'nosniff', 'x-miradita-data': 'synthetic' };
const localHosts = new Set(['localhost', '127.0.0.1', '[::1]']);
const allowedMethods = new Set(['GET', 'POST']);
const validScenarios = new Set(['healthy', 'stale', 'empty', 'offline', 'auth-required']);
const operationalRoutes = new Set(['/api/services', '/api/services/proxy', '/synthetic/deployment', '/v1/eink-snapshot']);
const basicAuthRegex = /^Basic ([A-Za-z0-9+/]+={0,2})$/i;
const positiveIntRegex = /^[1-9]\d{0,3}$/;
const systemStatsFilterRegex = /^system = '(synthetichost001|synthetichost002)' && type = '1m'$/;
const MAX_CACHED_KEYS = 8;
const signingKeyCache = new Map();
const json = (value, status = 200) => new Response(JSON.stringify(value), { status, headers });
const failure = (status, message) => json({ code: status, message, data: {}, synthetic: true }, status);
const stamp = seconds => new Date(seconds * 1000).toISOString();
const encode64 = bytes => btoa(String.fromCharCode(...bytes)).replaceAll('+', '-').replaceAll('/', '_').replace(/=+$/, '');
const decode64 = text => Uint8Array.from(atob(text.replaceAll('-', '+').replaceAll('_', '/')), c => c.charCodeAt(0));

async function sameSecret(a, b) {
  const [left, right] = await Promise.all([
    crypto.subtle.digest('SHA-256', encoder.encode(a)),
    crypto.subtle.digest('SHA-256', encoder.encode(b))
  ]);
  return timingSafeEqual(new Uint8Array(left), new Uint8Array(right));
}
async function operationalBasicAuthorized(request, env) {
  const header = request.headers.get('authorization') ?? '';
  if (header.length > 16384) return false;
  const match = basicAuthRegex.exec(header);
  if (!match) return false;
  try {
    const binary = atob(match[1]);
    if (btoa(binary) !== match[1]) return false;
    const text = fatalUtf8Decoder.decode(Uint8Array.from(binary, value => value.charCodeAt(0)));
    const colon = text.indexOf(':');
    if (colon < 1) return false;
    const [identityOK, passwordOK] = await Promise.all([
      sameSecret(text.slice(0, colon), env.SYNTHETIC_EMAIL ?? 'synthetic@example.invalid'),
      sameSecret(text.slice(colon + 1), env.SYNTHETIC_PASSWORD)
    ]);
    return identityOK && passwordOK;
  } catch { return false; }
}
function signingKey(secret) {
  let pending = signingKeyCache.get(secret);
  if (!pending) {
    if (signingKeyCache.size >= MAX_CACHED_KEYS) signingKeyCache.clear();
    pending = crypto.subtle.importKey('raw', encoder.encode(secret), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign', 'verify']);
    pending.catch(() => { if (signingKeyCache.get(secret) === pending) signingKeyCache.delete(secret); });
    signingKeyCache.set(secret, pending);
  }
  return pending;
}
async function issueToken(secret, now) {
  const payload = encode64(encoder.encode(JSON.stringify({ sub: accountID, exp: now + 86400, nonce: crypto.randomUUID() })));
  const signature = await crypto.subtle.sign('HMAC', await signingKey(secret), encoder.encode(payload));
  return `${payload}.${encode64(new Uint8Array(signature))}`;
}
async function authorized(request, secret, now) {
  const raw = request.headers.get('authorization');
  if (!raw) return false;
  const token = raw.startsWith('Bearer ') ? raw.slice(7) : raw;
  if (!token || token.length > 1024) return false;
  const dot = token.indexOf('.');
  if (dot <= 0 || token.indexOf('.', dot + 1) !== -1) return false;
  const encodedPayload = token.slice(0, dot);
  const encodedSignature = token.slice(dot + 1);
  if (!encodedSignature) return false;
  try {
    if (!await crypto.subtle.verify('HMAC', await signingKey(secret), decode64(encodedSignature), encoder.encode(encodedPayload))) return false;
    const payload = JSON.parse(utf8Decoder.decode(decode64(encodedPayload)));
    return payload.sub === accountID && Number.isInteger(payload.exp) && payload.exp > now && payload.exp <= now + 86400;
  } catch { return false; }
}
async function readBody(request) {
  if (!request.headers.get('content-type')?.startsWith('application/json')) throw new Error('body');
  if (Number(request.headers.get('content-length') ?? 0) > 4096) throw new Error('body');
  const reader = request.body?.getReader();
  if (!reader) throw new Error('body');
  let count = 0; const chunks = [];
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      count += value.length;
      if (count > 4096) { await reader.cancel(); throw new Error('body'); }
      chunks.push(value);
    }
  } finally { reader.releaseLock(); }
  const bytes = new Uint8Array(count); let offset = 0;
  for (const chunk of chunks) { bytes.set(chunk, offset); offset += chunk.length; }
  return JSON.parse(utf8Decoder.decode(bytes));
}
function query(url, allowed) {
  const seen = new Set();
  for (const key of url.searchParams.keys()) {
    if (seen.has(key) || !allowed.includes(key)) return false;
    seen.add(key);
  }
  return true;
}
function integer(value, fallback, maximum) {
  if (value === null) return fallback;
  if (!positiveIntRegex.test(value)) return null;
  const parsed = Number(value); return parsed <= maximum ? parsed : null;
}
function stats(index, time) {
  const wave = Math.sin(time / 300 + index);
  const cpu = Math.round((28 + index * 12 + wave * 8) * 100) / 100;
  const m = index ? 32 : 16; const mu = m * (0.42 + index * 0.08 + wave * 0.025);
  return { cpu, mp: mu / m * 100, m, mu, mb: 2, s: 4, su: 0.25,
    d: 512, du: index ? 280 : 190, dp: (index ? 280 : 190) / 512 * 100,
    b: [Math.round(110000 + (wave + 1) * 40000), Math.round(410000 + (wave + 1) * 90000)],
    dio: [3000000 + Math.round((wave + 1) * 500000), 900000], la: [0.7 + cpu / 100, 0.8, 0.6],
    cpub: [cpu * .7, cpu * .3, 0, 0, 100 - cpu], cpus: [cpu, cpu, cpu, cpu],
    dios: [3, 2, 5, 1.2, 1.8, 7], diot: [8100000000, 3200000000],
    ni: { ethernet: [110000, 410000, 12000000000, 48000000000] },
    t: { synthetic_cpu: 42 + cpu / 4 }, f: { synthetic_fan: 1300 },
    efs: { synthetic_archive: { d: 1024, du: 330, rb: 200000, wb: 100000 } },
    g: { synthetic_gpu: { n: 'Synthetic graphics', u: 18 + wave * 3, mu: 512, mt: 4096, p: 25 } } };
}
function systems(now, scenario) {
  if (scenario === 'empty') return [];
  const time = Math.floor(now / 60) * 60 - (scenario === 'stale' ? 900 : 0);
  return hostIDs.map((id, index) => {
    const s = stats(index, time);
    return { id, name: `DEMO ${index ? 'Workstation' : 'Server'}`, status: 'up', updated: stamp(time),
      info: { cpu: s.cpu, mp: s.mp, dp: s.dp, bb: s.b[0] + s.b[1], u: 345600, v: 'synthetic-contract-1', la: s.la } };
  });
}
const round1 = value => Math.round(value * 10) / 10;
function einkSnapshot(now, scenario) {
  const stale = scenario === 'stale';
  const time = Math.floor(now / 60) * 60 - (stale ? 900 : 0);
  const hosts = scenario === 'empty' ? [] : hostIDs.map((id, index) => {
    const s = stats(index, time);
    return {
      id,
      name: `DEMO ${index ? 'Workstation' : 'Server'}`,
      status: 'up',
      cpu: round1(s.cpu),
      mem: round1(s.mp),
      disk: round1(s.dp),
      temp: round1(s.t.synthetic_cpu),
      updated: stamp(time)
    };
  });
  return { v: 1, provenance: 'synthetic', synthetic: true, scenario, ts: stamp(time), stale, hosts };
}
const page = (items, pageNumber, perPage) => ({ page: pageNumber, perPage, totalPages: Math.ceil(items.length / perPage), totalItems: items.length, items: items.slice((pageNumber - 1) * perPage, pageNumber * perPage), synthetic: true });
function board() {
  return [{ name: 'Synthetic systems', groups: [], services: [
    { name: 'DEMO systems', widgets: [{ type: 'beszel', service_group: 'Synthetic systems', service_name: 'DEMO systems', index: 0, version: 2, fields: ['systems', 'up'] }] },
    { name: 'DEMO server', widgets: [{ type: 'beszel', service_group: 'Synthetic systems', service_name: 'DEMO server', index: 0, version: 2, systemId: hostIDs[0], fields: ['name', 'status', 'updated', 'cpu', 'memory', 'disk', 'network'] }] },
    { name: 'DEMO queue', widgets: [{ type: 'customapi', service_group: 'Synthetic systems', service_name: 'DEMO queue', index: 0, mappings: ['pending', 'claimed', 'blocked', 'completed', 'state', 'age'].map(field => ({ field, label: field })) }] }
  ] }];
}
export function deployment(origin) {
  const endpoint = (service, beszel) => `${origin}/api/services/proxy?${new URLSearchParams({ group: 'Synthetic systems', service, index: '0', ...(beszel ? { endpoint: 'systems' } : {}) })}`;
  const fields = [['name', 'text'], ['status', 'text'], ['updated', 'text'], ['cpu', 'number'], ['memory', 'number'], ['disk', 'number'], ['network', 'number']];
  const field = ([key, kind]) => ({ key, label: key, kind, unit: ['cpu', 'memory', 'disk'].includes(key) ? '%' : key === 'network' ? 'B/s' : '', detail: '' });
  return { version: 1, boardURL: `${origin}/api/services`, sources: [
    { id: 'synthetic-overview', title: 'DEMO systems', presentation: 'statistics', endpoint: endpoint('DEMO systems', true), fields: [['systems', 'count'], ['up', 'text']].map(field), staleAfter: 180, provenance: 'fixture', homepage: { group: 'Synthetic systems', service: 'DEMO systems', index: 0 }, homepageBeszel: {} },
    { id: 'synthetic-host', title: 'DEMO server', presentation: 'statistics', endpoint: endpoint('DEMO server', true), fields: fields.map(field), staleAfter: 180, provenance: 'fixture', homepage: { group: 'Synthetic systems', service: 'DEMO server', index: 0 }, homepageBeszel: { systemID: hostIDs[0] } },
    { id: 'synthetic-queue', title: 'DEMO queue', presentation: 'statistics', endpoint: endpoint('DEMO queue', false), fields: ['pending', 'claimed', 'blocked', 'completed'].map(key => field([key, 'count'])), staleAfter: 180, provenance: 'fixture', homepage: { group: 'Synthetic systems', service: 'DEMO queue', index: 0 }, freshness: { stateKey: 'state', ageKey: 'age', freshValue: 'Fresh', staleValue: 'Stale', authenticationValue: 'Credential required' } }
  ] };
}
export function createWorker(clock = () => Date.now()) {
  return { async fetch(request, env) {
    try {
      const url = new URL(request.url); const now = Math.floor(clock() / 1000);
      const local = localHosts.has(url.hostname);
      if (!local && (env.ENABLE_PUBLIC !== 'true' || !env.REQUEST_LIMITER)) return failure(503, 'Public service is not enabled.');
      if (env.REQUEST_LIMITER && !(await env.REQUEST_LIMITER.limit({ key: request.headers.get('cf-connecting-ip') ?? 'local' })).success) return failure(429, 'Request limit reached.');
      if (!allowedMethods.has(request.method)) return failure(405, 'Method not supported.');
      if (!env.SYNTHETIC_PASSWORD || env.SYNTHETIC_PASSWORD.length < 12 || !env.SESSION_SIGNING_KEY || env.SESSION_SIGNING_KEY.length < 32) return failure(503, 'Service bindings are not configured.');
      const scenario = env.SCENARIO ?? 'healthy';
      if (!validScenarios.has(scenario)) return failure(503, 'Unknown synthetic scenario.');
      if (scenario === 'offline') return failure(503, 'Synthetic upstream outage.');
      if (url.pathname === '/api/collections/users/auth-with-password' && request.method === 'POST') {
        if (url.search) return failure(400, 'Unexpected query.');
        let body; try { body = await readBody(request); } catch { return failure(400, 'Invalid login request.'); }
        if (typeof body?.identity !== 'string' || typeof body?.password !== 'string') return failure(400, 'Invalid login request.');
        const [correctIdentity, correctPassword] = await Promise.all([
          sameSecret(body.identity, env.SYNTHETIC_EMAIL ?? 'synthetic@example.invalid'),
          sameSecret(body.password, env.SYNTHETIC_PASSWORD)
        ]);
        if (!correctIdentity || !correctPassword || scenario === 'auth-required') return failure(400, 'Failed to authenticate.');
        return json({ token: await issueToken(env.SESSION_SIGNING_KEY, now), record: { id: accountID }, synthetic: true });
      }
      if (url.pathname === '/api/collections/users/auth-refresh' && request.method === 'POST') {
        if (url.search) return failure(400, 'Unexpected query.');
        if (scenario === 'auth-required' || !await authorized(request, env.SESSION_SIGNING_KEY, now)) return failure(401, 'The request requires valid record authorization token.');
        return json({ token: await issueToken(env.SESSION_SIGNING_KEY, now), record: { id: accountID }, synthetic: true });
      }
      if (request.method !== 'GET') return failure(405, 'Read-only synthetic capability.');
      // Operational sources support explicit Basic or bearer access; direct Beszel remains token-only.
      const operational = operationalRoutes.has(url.pathname);
      const accepted = await authorized(request, env.SESSION_SIGNING_KEY, now)
        || (operational && await operationalBasicAuthorized(request, env));
      if (scenario === 'auth-required' || !accepted) return failure(401, 'Source credentials or session are invalid.');
      if (url.pathname === '/api/services' && !url.search) return json(board());
      if (url.pathname === '/synthetic/deployment' && !url.search) return json(deployment(url.origin));
      if (url.pathname === '/api/health' && !url.search) return json({ code: 200, message: provenance, data: {} });
      if (url.pathname === '/v1/eink-snapshot') {
        if (url.search) return failure(400, 'Unexpected query.');
        return json(einkSnapshot(now, scenario));
      }
      if (url.pathname === '/api/services/proxy') {
        if (!query(url, ['group', 'service', 'index', 'endpoint']) || url.searchParams.get('group') !== 'Synthetic systems' || url.searchParams.get('index') !== '0') return failure(400, 'Unknown widget binding.');
        const service = url.searchParams.get('service');
        if (['DEMO systems', 'DEMO server'].includes(service) && url.searchParams.get('endpoint') === 'systems') return json(page(systems(now, scenario), 1, 500));
        if (service === 'DEMO queue' && !url.searchParams.has('endpoint')) return json({ pending: 7, claimed: 2, blocked: 1, completed: 46, state: scenario === 'stale' ? 'Stale' : 'Fresh', age: scenario === 'stale' ? '900s' : '0s', provenance, checked_at: stamp(now - (scenario === 'stale' ? 900 : 0)) });
        return failure(400, 'Unknown widget binding.');
      }
      if (url.pathname.startsWith('/api/collections/')) {
        if (url.pathname === '/api/collections/systems/records') {
          if (!query(url, ['page', 'perPage'])) return failure(400, 'Unsupported systems query.');
          const p = integer(url.searchParams.get('page'), 1, 100), n = integer(url.searchParams.get('perPage'), 100, 500);
          return p && n ? json(page(systems(now, scenario), p, n)) : failure(400, 'Invalid pagination.');
        }
        if (url.pathname === '/api/collections/system_stats/records') {
          if (!query(url, ['filter', 'sort', 'perPage']) || url.searchParams.get('sort') !== '-created') return failure(400, 'Unsupported history query.');
          const match = systemStatsFilterRegex.exec(url.searchParams.get('filter') ?? '');
          const n = integer(url.searchParams.get('perPage'), 60, 60);
          if (!match || !n) return failure(400, 'Unsupported history query.');
          const index = hostIDs.indexOf(match[1]), end = Math.floor(now / 60) * 60 - (scenario === 'stale' ? 900 : 0);
          const rows = scenario === 'empty' ? [] : Array.from({ length: 60 }, (_, i) => ({ id: `sample${index}${i}`, created: stamp(end - i * 60), system: match[1], type: '1m', stats: stats(index, end - i * 60) }));
          return json(page(rows, 1, n));
        }
      }
      return failure(404, 'No such synthetic endpoint.');
    } catch { return failure(500, 'Service request failed.'); }
  } };
}
export default createWorker();
