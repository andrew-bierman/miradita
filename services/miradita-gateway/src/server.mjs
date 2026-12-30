// @ts-check
import { createHash, timingSafeEqual } from 'node:crypto';
import { readFileSync, readdirSync } from 'node:fs';
import { createServer } from 'node:http';
import { isIP } from 'node:net';
import { join } from 'node:path';
import { FleetUnavailable, compactSnapshot, createRenderer, systemsPage } from './fleet.mjs';

const TYPES = { html: 'text/html; charset=utf-8', css: 'text/css; charset=utf-8', mjs: 'text/javascript; charset=utf-8' };
const JSON_TYPE = 'application/json; charset=utf-8';
/** Any of these already tells the kiosk what to show. See parseQueryOptions in the kiosk's app.mjs. */
const KIOSK_SOURCE_PARAMETERS = ['endpoint', 'eink', 'config', 'worker', 'demo'];

/** @typedef {{ body: Buffer, type: string, etag: string }} StaticFile */

/**
 * Loads the kiosk into memory. Requests are matched against these names only, so no request path
 * ever reaches the file system.
 * @param {string} directory
 * @returns {Map<string, StaticFile>}
 */
export function loadKiosk(directory) {
  const names = ['index.html', 'styles.css', ...readdirSync(join(directory, 'src')).filter((name) => name.endsWith('.mjs')).map((name) => `src/${name}`)];
  return new Map(names.map((name) => {
    const body = readFileSync(join(directory, name));
    const type = TYPES[/** @type {keyof typeof TYPES} */ (name.slice(name.lastIndexOf('.') + 1))];
    return [name === 'index.html' ? '/' : `/${name}`, { body, type, etag: `"${createHash('sha256').update(body).digest('base64url')}"` }];
  }));
}

/**
 * @param {{ source: ReturnType<typeof import('./fleet.mjs').createFleetSource>, kiosk: Map<string, StaticFile>, token: string | null, allowedHosts?: string[], now?: () => number }} options
 */
export function createGatewayServer({ source, kiosk, token, allowedHosts = [], now = Date.now }) {
  const views = new Map([
    ['/v1/eink-snapshot', createRenderer(compactSnapshot)],
    ['/v1/systems', createRenderer(systemsPage)],
  ]);
  const isAuthorized = createAuthorizer(token);

  /**
   * @param {import('node:http').IncomingMessage} request
   * @param {import('node:http').ServerResponse} response
   */
  async function handle(request, response) {
    /** @param {number} status @param {Record<string, string | number>} headers @param {string | Buffer} [body] */
    const send = (status, headers, body = '') => {
      response.writeHead(status, {
        'x-content-type-options': 'nosniff',
        'referrer-policy': 'no-referrer',
        ...headers,
        ...(status === 304 ? {} : { 'content-length': Buffer.byteLength(body) }),
      });
      response.end(request.method === 'HEAD' || status === 304 ? undefined : body);
    };
    const fail = (/** @type {number} */ status, /** @type {string} */ message, headers = {}) =>
      send(status, { 'content-type': JSON_TYPE, 'cache-control': 'no-store', ...headers }, JSON.stringify({ code: status, message }));
    /** @param {string | Buffer} body @param {string} etag @param {Record<string, string>} headers */
    const sendTagged = (body, etag, headers) => {
      const tagged = { etag, 'cache-control': 'private, no-cache', ...headers };
      return matchesEtag(request.headers['if-none-match'], etag) ? send(304, tagged) : send(200, tagged, body);
    };

    if (request.method !== 'GET' && request.method !== 'HEAD') return fail(405, 'This gateway is read-only.', { allow: 'GET, HEAD' });
    const target = request.url ?? '/';
    const mark = target.indexOf('?');
    const path = mark < 0 ? target : target.slice(0, mark);
    const query = mark < 0 ? '' : target.slice(mark + 1);

    if (path === '/healthz') return send(200, { 'content-type': JSON_TYPE, 'cache-control': 'no-store' }, JSON.stringify({ status: source.state }));

    const host = parseHostHeader(request.headers.host);
    // Without a token, a page elsewhere could point its own name at this address and read the reply.
    if (!host || (!token && !isLocalName(host.hostname, allowedHosts))) return fail(421, 'Unrecognized host name.');

    const render = views.get(path);
    if (render) {
      if (!isAuthorized(request.headers.authorization)) return fail(401, 'Access token required.', { 'www-authenticate': 'Bearer' });
      try {
        const { body, etag } = render(await source.read(), now());
        return sendTagged(body, etag, { 'content-type': JSON_TYPE });
      } catch (error) {
        if (!(error instanceof FleetUnavailable)) throw error;
        return fail(503, error.message, { 'retry-after': error.retryAfterSeconds });
      }
    }

    const file = kiosk.get(path);
    if (!file) return fail(404, 'Not found.');
    if (path === '/') {
      const parameters = new URLSearchParams(query);
      if (!KIOSK_SOURCE_PARAMETERS.some((name) => parameters.has(name))) {
        const scheme = request.headers['x-forwarded-proto'] === 'https' ? 'https' : 'http';
        parameters.set('endpoint', `${scheme}://${host.host}/v1/systems`);
        return send(302, { location: `/?${parameters}`, 'cache-control': 'no-store' });
      }
    }
    return sendTagged(file.body, file.etag, { 'content-type': file.type, 'content-security-policy': "frame-ancestors 'none'" });
  }

  return createServer({ headersTimeout: 10_000, requestTimeout: 15_000 }, (request, response) => {
    request.resume();
    handle(request, response).catch(() => {
      if (!response.headersSent) response.writeHead(500, { 'cache-control': 'no-store' });
      response.end();
    });
  });
}

/** Accepts `Bearer <token>`, or Basic with the token as password. @param {string | null} token */
function createAuthorizer(token) {
  if (token === null) return () => true;
  const digest = (/** @type {string} */ value) => createHash('sha256').update(value).digest();
  const expected = digest(token);
  return (/** @type {string | undefined} */ header) => {
    const match = /^(Bearer|Basic) +(\S+)$/i.exec(header ?? '');
    if (!match) return false;
    let candidate = match[2];
    if (match[1].toLowerCase() === 'basic') {
      const pair = Buffer.from(candidate, 'base64').toString('utf8');
      candidate = pair.slice(pair.indexOf(':') + 1);
    }
    return timingSafeEqual(digest(candidate), expected);
  };
}

/** @param {string | undefined} header */
function parseHostHeader(header) {
  if (!header || !/^[A-Za-z0-9._:[\]-]+$/.test(header)) return null;
  try {
    return new URL(`http://${header}`);
  } catch {
    return null;
  }
}

/**
 * Names public DNS cannot serve: addresses, single labels and .local.
 * @param {string} hostname
 * @param {string[]} allowedHosts
 */
function isLocalName(hostname, allowedHosts) {
  return isIP(hostname.replace(/^\[|\]$/g, '')) !== 0 || !hostname.includes('.') || hostname.endsWith('.local') || allowedHosts.includes(hostname);
}

/** @param {string | undefined} header @param {string} etag */
function matchesEtag(header, etag) {
  // A compressing proxy may have weakened the validator.
  return header !== undefined && header.split(',').some((value) => ['*', etag].includes(value.trim().replace(/^W\//, '')));
}
