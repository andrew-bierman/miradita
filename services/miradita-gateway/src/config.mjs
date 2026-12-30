// @ts-check
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

export const DEFAULT_PORT = 8788;
export const MIN_TOKEN_LENGTH = 16;
const DEFAULT_KIOSK_DIR = fileURLToPath(new URL('../../../targets/web-kiosk/', import.meta.url));

/** A configuration mistake. The message names the variable and never its value. */
export class ConfigError extends Error {
  name = 'ConfigError';
}

/**
 * @typedef {Object} GatewayConfig
 * @property {URL} hubUrl
 * @property {string} email
 * @property {string} password
 * @property {string} host
 * @property {number} port
 * @property {string | null} token null means anyone who can reach the gateway may read it
 * @property {string[]} allowedHosts
 * @property {string} kioskDir
 */

/** @param {string} host */
export function isLoopback(host) {
  return host === 'localhost' || host === '::1' || /^127(\.\d{1,3}){3}$/.test(host);
}

/**
 * @param {Record<string, string | undefined>} env
 * @param {(path: string) => string} [readFile]
 * @returns {GatewayConfig}
 */
export function loadConfig(env, readFile = (path) => readFileSync(path, 'utf8')) {
  const optional = (/** @type {string} */ name) => env[name]?.trim() || null;
  const required = (/** @type {string} */ name) => {
    const value = optional(name);
    if (!value) throw new ConfigError(`${name} is required.`);
    return value;
  };
  /** Reads NAME, or the file named by NAME_FILE (Docker and systemd secrets). */
  const secret = (/** @type {string} */ name) => {
    const path = optional(`${name}_FILE`);
    if (path && env[name]) throw new ConfigError(`Set ${name} or ${name}_FILE, not both.`);
    if (!path) return env[name] || null;
    try {
      return readFile(path).replace(/\r?\n$/, '') || null;
    } catch {
      throw new ConfigError(`${name}_FILE could not be read.`);
    }
  };

  const hubUrl = parseHubUrl(required('MIRADITA_BESZEL_URL'));
  const email = required('MIRADITA_BESZEL_EMAIL');
  const password = secret('MIRADITA_BESZEL_PASSWORD');
  if (!password) throw new ConfigError('MIRADITA_BESZEL_PASSWORD or MIRADITA_BESZEL_PASSWORD_FILE is required.');

  const host = optional('MIRADITA_GATEWAY_HOST') ?? '127.0.0.1';
  const portText = optional('MIRADITA_GATEWAY_PORT') ?? String(DEFAULT_PORT);
  const port = Number(portText);
  if (!/^\d{1,5}$/.test(portText) || port > 65_535) throw new ConfigError('MIRADITA_GATEWAY_PORT must be a port number.');

  const token = secret('MIRADITA_GATEWAY_TOKEN');
  if (token && !/^[\x21-\x7e]+$/.test(token)) {
    throw new ConfigError('MIRADITA_GATEWAY_TOKEN must be printable ASCII without spaces.');
  }
  if (token && token.length < MIN_TOKEN_LENGTH) {
    throw new ConfigError(`MIRADITA_GATEWAY_TOKEN must have at least ${MIN_TOKEN_LENGTH} characters.`);
  }
  const publicRead = optional('MIRADITA_GATEWAY_PUBLIC_READ') === 'true';
  if (token && publicRead) throw new ConfigError('Set MIRADITA_GATEWAY_TOKEN or MIRADITA_GATEWAY_PUBLIC_READ, not both.');
  if (!token && !publicRead && !isLoopback(host)) {
    throw new ConfigError('Listening beyond this machine needs MIRADITA_GATEWAY_TOKEN, or MIRADITA_GATEWAY_PUBLIC_READ=true to let the whole network read host status.');
  }

  return {
    hubUrl,
    email,
    password,
    host,
    port,
    token,
    allowedHosts: (optional('MIRADITA_GATEWAY_ALLOWED_HOSTS') ?? '').split(',').map((name) => name.trim().toLowerCase()).filter(Boolean),
    kioskDir: optional('MIRADITA_KIOSK_DIR') ?? DEFAULT_KIOSK_DIR,
  };
}

/** @param {string} text */
function parseHubUrl(text) {
  let url;
  try {
    url = new URL(text);
  } catch {
    throw new ConfigError('MIRADITA_BESZEL_URL is not a valid URL.');
  }
  if (!['http:', 'https:'].includes(url.protocol)) throw new ConfigError('MIRADITA_BESZEL_URL must use http or https.');
  if (url.username || url.password || url.search || url.hash) {
    throw new ConfigError('MIRADITA_BESZEL_URL must not contain credentials, a query or a fragment.');
  }
  if (!url.pathname.endsWith('/')) url.pathname += '/';
  return url;
}
