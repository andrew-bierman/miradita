// @ts-check
/**
 * Miradita Web Kiosk — Wire Contracts, Strict Bounds Validation & Sanitization.
 *
 * Mirrors the canonical Swift contracts in:
 * - Sources/DashboardCore/DashboardConfiguration.swift
 * - Sources/DashboardCore/WidgetContract.swift
 * - Sources/DashboardCore/Models.swift
 * - Sources/DashboardCore/DashboardPresentationRules.swift
 * - services/miradita-worker/src/worker.mjs
 *
 * Security invariants:
 * - Zero external dependencies; pure browser & Node ESM.
 * - Strict UTF-8 payload byte ceilings and array/string bounds.
 * - Strips ASCII control chars and Unicode bidirectional overrides.
 * - Suppresses credential-like keys before values ever reach the presentation layer.
 * - Never trusts unvalidated URLs (rejects javascript:, data:, file:, embedded credentials).
 */

import { isPrometheusResponse, prometheusHosts } from './prometheus.mjs';

export const MAX_CONFIG_BYTES = 262_144;
export const MAX_SNAPSHOT_BYTES = 524_288;
export const MAX_EINK_BYTES = 16_384;
export const EINK_COMPACT_BUDGET_BYTES = 2_048;

export const MAX_CARDS = 32;
export const MAX_SECTIONS = 32;
export const MAX_FIELD_KEYS = 32;
export const MAX_FIELD_LABELS = 32;
export const MAX_ITEMS_PER_WIDGET = 64;
export const MAX_HISTORY_POINTS = 120;
export const MAX_HOSTS = 32;
/** Largest page Beszel (PocketBase) serves. */
export const MAX_RECORD_PAGE_HOSTS = 500;
/** Beyond this, one card no longer fits a wall screen and the fleet is split across pages. */
export const MAX_SINGLE_PAGE_HOSTS = 4;
export const HOSTS_PER_CARD = 3;
const FLEET_COLUMNS = 3;
const MAX_ATTENTION_ITEMS = 8;

export const MIN_COLUMNS = 1;
export const MAX_COLUMNS = 4;

export const MAX_ID_LENGTH = 80;
export const MAX_TITLE_LENGTH = 120;
export const MAX_TYPE_LENGTH = 80;
export const MAX_SOURCE_LENGTH = 120;
export const MAX_DETAIL_LENGTH = 240;
export const MAX_UNIT_LENGTH = 40;
export const MAX_NOTICE_LENGTH = 500;
export const MAX_SERIES_ID_LENGTH = 512;

export const DEFAULT_STALE_AFTER_SECONDS = 180;
export const MAX_STALE_AFTER_SECONDS = 86_400;
export const FUTURE_CLOCK_SKEW_SECONDS = 60;

export const DENSITIES = Object.freeze(/** @type {const} */ (['compact', 'standard', 'detailed']));
export const VISUAL_DENSITIES = Object.freeze(/** @type {const} */ (['compact', 'standard', 'comfortable']));
export const WIDGET_SIZES = Object.freeze(/** @type {const} */ (['small', 'medium', 'large']));
export const APPEARANCE_BACKGROUNDS = Object.freeze(/** @type {const} */ (['system', 'midnight', 'slate']));
export const APPEARANCE_ACCENTS = Object.freeze(/** @type {const} */ (['system', 'blue', 'teal', 'purple']));
export const CHART_STYLES = Object.freeze(/** @type {const} */ (['line', 'area', 'bar']));
export const WIDGET_FAMILIES = Object.freeze(/** @type {const} */ ([
  'metrics',
  'statistics',
  'list',
  'health',
  'gauges',
  'timeSeries',
  'unsupported',
]));
export const HEALTH_STATES = Object.freeze(/** @type {const} */ (['healthy', 'warning', 'critical', 'unknown']));
export const HOST_STATES = Object.freeze(/** @type {const} */ (['up', 'down', 'paused', 'pending', 'unknown']));
export const WIDGET_ISSUES = Object.freeze(/** @type {const} */ (['unavailable', 'authentication', 'unsupported']));
export const PROVENANCES = Object.freeze(/** @type {const} */ (['live', 'fixture']));

const textEncoder = new TextEncoder();

// Control characters (excluding \t, \n) + Unicode bidi overrides/isolates
const UNSAFE_CONTROL_AND_BIDI_RE = /[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F-\u009F\u202A-\u202E\u2066-\u2069]/g;
const ALL_LINEBREAKS_RE = /[\r\n\t]+/g;

const CREDENTIAL_KEY_PATTERNS = [
  'password',
  'passwd',
  'passphrase',
  'secret',
  'token',
  'apikey',
  'api_key',
  'accesskey',
  'access_key',
  'privatekey',
  'private_key',
  'authorization',
  'authheader',
  'bearer',
  'cookie',
  'set-cookie',
  'credential',
  'sessionid',
  'session_id',
  'clientsecret',
  'client_secret',
];

const HTML_ESCAPE_MAP = Object.freeze({
  '&': '&amp;',
  '<': '&lt;',
  '>': '&gt;',
  '"': '&quot;',
  "'": '&#39;',
  '`': '&#96;',
});

export class ContractValidationError extends Error {
  /**
   * @param {string} code
   * @param {string} message
   * @param {string} [path]
   */
  constructor(code, message, path = '') {
    super(path ? `${message} (${path})` : message);
    this.name = 'ContractValidationError';
    this.code = code;
    this.path = path;
  }
}

/**
 * Computes exact UTF-8 byte length of a string.
 * @param {string} text
 * @returns {number}
 */
export function utf8ByteLength(text) {
  return textEncoder.encode(text).byteLength;
}

/**
 * Strips ASCII control characters and Unicode bidirectional override characters.
 * @param {unknown} value
 * @param {{ collapseWhitespace?: boolean }} [options]
 * @returns {string}
 */
export function stripControlChars(value, options = {}) {
  if (typeof value !== 'string') return '';
  let cleaned = value.replace(UNSAFE_CONTROL_AND_BIDI_RE, '');
  if (options.collapseWhitespace) {
    cleaned = cleaned.replace(ALL_LINEBREAKS_RE, ' ');
  }
  return cleaned;
}

/**
 * Sanitizes untrusted display text with strict length clamping.
 * Never HTML-encodes (renderers must use textContent); use escapeHtml() only when serializing HTML.
 * @param {unknown} value
 * @param {number} [maxLength]
 * @param {{ trim?: boolean, collapseWhitespace?: boolean, fallback?: string }} [options]
 * @returns {string}
 */
export function sanitizeText(value, maxLength = MAX_TITLE_LENGTH, options = {}) {
  const { trim = true, collapseWhitespace = true, fallback = '' } = options;
  if (typeof value !== 'string') return fallback;
  let cleaned = stripControlChars(value, { collapseWhitespace });
  if (trim) cleaned = cleaned.trim();
  if (cleaned.length > maxLength) {
    cleaned = cleaned.slice(0, maxLength);
  }
  return cleaned || fallback;
}

/**
 * Escapes HTML special characters for safe HTML serialization and XSS defense-in-depth.
 * @param {unknown} value
 * @returns {string}
 */
export function escapeHtml(value) {
  const text = stripControlChars(String(value ?? ''));
  return text.replace(/[&<>"'`]/g, (ch) => HTML_ESCAPE_MAP[/** @type {keyof typeof HTML_ESCAPE_MAP} */ (ch)] ?? ch);
}

/**
 * Returns true if a field/notice key looks like a credential or secret.
 * Mirrors SourceDocument.isCredentialKey in DashboardCore.
 * @param {unknown} key
 * @returns {boolean}
 */
export function isCredentialLikeKey(key) {
  if (typeof key !== 'string') return false;
  const normalized = key.toLowerCase().replace(/[^a-z0-9_-]/g, '');
  const compact = normalized.replace(/[_-]/g, '');
  return CREDENTIAL_KEY_PATTERNS.some((pattern) => {
    const compactPattern = pattern.replace(/[_-]/g, '');
    return normalized.includes(pattern) || compact.includes(compactPattern);
  });
}

/**
 * Validates an endpoint URL.
 * Rejects non-HTTP(S) schemes, embedded credentials, and URL fragments.
 * By default allows https: everywhere and http: only on localhost / private LAN hosts
 * unless allowInsecureHttp is explicitly enabled.
 *
 * @param {unknown} rawUrl
 * @param {{ allowHttp?: boolean, allowLocalHttp?: boolean, allowQuery?: boolean }} [options]
 * @returns {string}
 */
export function validateEndpointUrl(rawUrl, options = {}) {
  const { allowHttp = false, allowLocalHttp = true, allowQuery = true } = options;
  if (typeof rawUrl !== 'string') {
    throw new ContractValidationError('UNSAFE_URL', 'Endpoint URL must be a string.');
  }
  const trimmed = stripControlChars(rawUrl, { collapseWhitespace: false }).trim();
  if (!trimmed || trimmed.length > 2_048) {
    throw new ContractValidationError('UNSAFE_URL', 'Endpoint URL is empty or exceeds 2048 characters.');
  }

  let parsed;
  try {
    parsed = new URL(trimmed);
  } catch {
    throw new ContractValidationError('UNSAFE_URL', 'Endpoint URL is malformed.');
  }

  const protocol = parsed.protocol.toLowerCase();
  if (protocol !== 'https:' && protocol !== 'http:') {
    throw new ContractValidationError('UNSAFE_URL', `Unsupported URL scheme: ${protocol}`);
  }
  if (!parsed.hostname) {
    throw new ContractValidationError('UNSAFE_URL', 'Endpoint URL must include a hostname.');
  }
  if (parsed.username || parsed.password) {
    throw new ContractValidationError('UNSAFE_URL', 'Endpoint URL must not embed credentials.');
  }
  if (parsed.hash) {
    throw new ContractValidationError('UNSAFE_URL', 'Endpoint URL must not include a fragment.');
  }
  if (!allowQuery && parsed.search) {
    throw new ContractValidationError('UNSAFE_URL', 'Endpoint URL must not include query parameters.');
  }
  if (protocol === 'http:' && !allowHttp) {
    const host = parsed.hostname.toLowerCase().replace(/^\[|\]$/g, '');
    const isLocal =
      host === 'localhost' ||
      host === '127.0.0.1' ||
      host === '::1' ||
      host.endsWith('.local') ||
      /^10\.\d{1,3}\.\d{1,3}\.\d{1,3}$/.test(host) ||
      /^192\.168\.\d{1,3}\.\d{1,3}$/.test(host) ||
      /^172\.(1[6-9]|2\d|3[0-1])\.\d{1,3}\.\d{1,3}$/.test(host);
    if (!allowLocalHttp || !isLocal) {
      throw new ContractValidationError('UNSAFE_URL', 'Plain HTTP is restricted to localhost, .local, or private LAN addresses.');
    }
  }

  return parsed.toString();
}

/**
 * Checks whether a value is a non-null plain object (not an array).
 * @param {unknown} value
 * @returns {value is Record<string, unknown>}
 */
function isPlainObject(value) {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

/**
 * Parses a finite number or returns null.
 * @param {unknown} value
 * @returns {number | null}
 */
export function finiteNumber(value) {
  if (typeof value === 'number' && Number.isFinite(value)) return value;
  return null;
}

/**
 * Parses an ISO-8601 string (including PocketBase space-separated UTC timestamps),
 * Unix epoch seconds, or Unix epoch milliseconds into epoch milliseconds.
 * Mirrors PBDate.parse in Sources/DashboardCore/Models.swift.
 *
 * @param {unknown} input
 * @returns {number | null}
 */
export function parseTimestampMs(input) {
  if (input === null || input === undefined) return null;
  if (input instanceof Date) {
    const ms = input.getTime();
    return Number.isFinite(ms) ? ms : null;
  }
  if (typeof input === 'number') {
    if (!Number.isFinite(input) || input <= 0) return null;
    // Heuristic: < 1e11 is epoch seconds (up to year 5138 in seconds), >= 1e11 is ms
    return input < 1e11 ? Math.round(input * 1000) : Math.round(input);
  }
  if (typeof input === 'string') {
    const trimmed = stripControlChars(input).trim();
    if (!trimmed || trimmed.length > 64) return null;
    if (/^\d+(\.\d+)?$/.test(trimmed)) {
      return parseTimestampMs(Number(trimmed));
    }
    const normalized = trimmed.includes(' ') && !trimmed.includes('T')
      ? trimmed.replace(' ', 'T')
      : trimmed;
    const parsed = Date.parse(normalized);
    return Number.isFinite(parsed) ? parsed : null;
  }
  return null;
}

/**
 * Decodes raw JSON string or object with a strict UTF-8 byte ceiling.
 * @param {unknown} input
 * @param {number} maxBytes
 * @returns {{ data: unknown, byteLength: number }}
 */
function parseBoundedInput(input, maxBytes) {
  if (typeof input === 'string') {
    const byteLength = utf8ByteLength(input);
    if (byteLength > maxBytes) {
      throw new ContractValidationError('TOO_LARGE', `Payload exceeds ${maxBytes} byte limit (${byteLength} bytes).`);
    }
    try {
      return { data: JSON.parse(input), byteLength };
    } catch {
      throw new ContractValidationError('INVALID_JSON', 'Payload is not valid JSON.');
    }
  }
  const serialized = JSON.stringify(input);
  if (serialized === undefined) {
    throw new ContractValidationError('INVALID_JSON', 'Payload could not be serialized.');
  }
  const byteLength = utf8ByteLength(serialized);
  if (byteLength > maxBytes) {
    throw new ContractValidationError('TOO_LARGE', `Payload exceeds ${maxBytes} byte limit (${byteLength} bytes).`);
  }
  return { data: input, byteLength };
}

/**
 * Validates and normalizes a Miradita DashboardConfiguration payload.
 * Enforces every invariant from Sources/DashboardCore/DashboardConfiguration.swift.
 *
 * @param {unknown} input
 */
export function parseDashboardConfiguration(input) {
  const { data, byteLength } = parseBoundedInput(input, MAX_CONFIG_BYTES);
  if (!isPlainObject(data)) {
    throw new ContractValidationError('INVALID_SCHEMA', 'Dashboard configuration must be a JSON object.');
  }

  if (data.version !== 1) {
    throw new ContractValidationError('UNSUPPORTED_VERSION', 'Configuration version must be 1.', 'version');
  }

  if (typeof data.columns !== 'number' || !Number.isInteger(data.columns) || data.columns < MIN_COLUMNS || data.columns > MAX_COLUMNS) {
    throw new ContractValidationError('INVALID_SCHEMA', `columns must be an integer between ${MIN_COLUMNS} and ${MAX_COLUMNS}.`, 'columns');
  }

  if (typeof data.title !== 'string') {
    throw new ContractValidationError('INVALID_SCHEMA', 'title must be a string.', 'title');
  }
  const rawTitle = stripControlChars(data.title, { collapseWhitespace: true });
  if (!rawTitle.trim() || rawTitle.length > MAX_TITLE_LENGTH) {
    throw new ContractValidationError('INVALID_SCHEMA', `title must be non-empty and at most ${MAX_TITLE_LENGTH} characters.`, 'title');
  }
  const title = rawTitle.trim();

  let visualDensity = /** @type {'compact' | 'standard' | 'comfortable'} */ ('standard');
  if (data.visualDensity !== undefined && data.visualDensity !== null) {
    if (typeof data.visualDensity !== 'string' || !VISUAL_DENSITIES.includes(/** @type {any} */ (data.visualDensity))) {
      throw new ContractValidationError('INVALID_SCHEMA', 'Invalid visualDensity value.', 'visualDensity');
    }
    visualDensity = /** @type {any} */ (data.visualDensity);
  }

  let appearance = {
    background: /** @type {'system' | 'midnight' | 'slate'} */ ('system'),
    accent: /** @type {'system' | 'blue' | 'teal' | 'purple'} */ ('system'),
  };
  if (data.appearance !== undefined && data.appearance !== null) {
    if (!isPlainObject(data.appearance)) {
      throw new ContractValidationError('INVALID_SCHEMA', 'appearance must be an object.', 'appearance');
    }
    const bg = data.appearance.background ?? 'system';
    const accent = data.appearance.accent ?? 'system';
    if (typeof bg !== 'string' || !APPEARANCE_BACKGROUNDS.includes(/** @type {any} */ (bg))) {
      throw new ContractValidationError('INVALID_SCHEMA', 'Invalid appearance.background value.', 'appearance.background');
    }
    if (typeof accent !== 'string' || !APPEARANCE_ACCENTS.includes(/** @type {any} */ (accent))) {
      throw new ContractValidationError('INVALID_SCHEMA', 'Invalid appearance.accent value.', 'appearance.accent');
    }
    appearance = { background: /** @type {any} */ (bg), accent: /** @type {any} */ (accent) };
  }

  let screenPaging = false;
  if (data.screenPaging !== undefined && data.screenPaging !== null) {
    if (typeof data.screenPaging !== 'boolean') {
      throw new ContractValidationError('INVALID_SCHEMA', 'screenPaging must be a boolean.', 'screenPaging');
    }
    screenPaging = data.screenPaging;
  }

  if (!Array.isArray(data.cards) || data.cards.length > MAX_CARDS) {
    throw new ContractValidationError('INVALID_SCHEMA', `cards must be an array with at most ${MAX_CARDS} items.`, 'cards');
  }

  const cardIdSet = new Set();
  const cards = data.cards.map((rawCard, idx) => {
    const basePath = `cards[${idx}]`;
    if (!isPlainObject(rawCard)) {
      throw new ContractValidationError('INVALID_SCHEMA', 'Card must be an object.', basePath);
    }

    if (typeof rawCard.id !== 'string' || !rawCard.id || rawCard.id.length > MAX_ID_LENGTH) {
      throw new ContractValidationError('INVALID_SCHEMA', `Card id must be a non-empty string up to ${MAX_ID_LENGTH} chars.`, `${basePath}.id`);
    }
    const id = stripControlChars(rawCard.id, { collapseWhitespace: true });
    if (!id.trim()) {
      throw new ContractValidationError('INVALID_SCHEMA', 'Card id must not be blank.', `${basePath}.id`);
    }
    if (cardIdSet.has(id)) {
      throw new ContractValidationError('INVALID_SCHEMA', `Duplicate card id "${id}".`, `${basePath}.id`);
    }
    cardIdSet.add(id);

    if (typeof rawCard.type !== 'string' || !rawCard.type || rawCard.type.length > MAX_TYPE_LENGTH) {
      throw new ContractValidationError('INVALID_SCHEMA', `Card type must be a non-empty string up to ${MAX_TYPE_LENGTH} chars.`, `${basePath}.type`);
    }
    const type = stripControlChars(rawCard.type, { collapseWhitespace: true }).trim();
    if (!type) {
      throw new ContractValidationError('INVALID_SCHEMA', 'Card type must not be blank.', `${basePath}.type`);
    }

    let cardTitle = null;
    if (rawCard.title !== undefined && rawCard.title !== null) {
      if (typeof rawCard.title !== 'string' || rawCard.title.length > MAX_TITLE_LENGTH) {
        throw new ContractValidationError('INVALID_SCHEMA', `Card title must be a string up to ${MAX_TITLE_LENGTH} chars.`, `${basePath}.title`);
      }
      cardTitle = stripControlChars(rawCard.title, { collapseWhitespace: true }).trim() || null;
    }

    let notice = null;
    if (rawCard.notice !== undefined && rawCard.notice !== null) {
      if (typeof rawCard.notice !== 'string' || rawCard.notice.length > MAX_NOTICE_LENGTH) {
        throw new ContractValidationError('INVALID_SCHEMA', `Card notice must be a string up to ${MAX_NOTICE_LENGTH} chars.`, `${basePath}.notice`);
      }
      notice = stripControlChars(rawCard.notice, { collapseWhitespace: true }).trim() || null;
    }

    let capability = null;
    if (rawCard.capability !== undefined && rawCard.capability !== null) {
      if (typeof rawCard.capability !== 'string' || !rawCard.capability.trim() || rawCard.capability.length > MAX_ID_LENGTH) {
        throw new ContractValidationError('INVALID_SCHEMA', `Card capability must be non-empty and up to ${MAX_ID_LENGTH} chars.`, `${basePath}.capability`);
      }
      capability = stripControlChars(rawCard.capability, { collapseWhitespace: true }).trim();
    }

    let size = null;
    if (rawCard.size !== undefined && rawCard.size !== null) {
      if (typeof rawCard.size !== 'string' || !WIDGET_SIZES.includes(/** @type {any} */ (rawCard.size))) {
        throw new ContractValidationError('INVALID_SCHEMA', 'Invalid card size.', `${basePath}.size`);
      }
      size = /** @type {'small' | 'medium' | 'large'} */ (rawCard.size);
    }

    let compact = null;
    if (rawCard.compact !== undefined && rawCard.compact !== null) {
      if (typeof rawCard.compact !== 'boolean') {
        throw new ContractValidationError('INVALID_SCHEMA', 'Card compact flag must be boolean.', `${basePath}.compact`);
      }
      compact = rawCard.compact;
    }

    let density = null;
    if (rawCard.density !== undefined && rawCard.density !== null) {
      if (typeof rawCard.density !== 'string' || !DENSITIES.includes(/** @type {any} */ (rawCard.density))) {
        throw new ContractValidationError('INVALID_SCHEMA', 'Invalid card density.', `${basePath}.density`);
      }
      density = /** @type {'compact' | 'standard' | 'detailed'} */ (rawCard.density);
    }
    const presentationDensity = density ?? (compact === true ? 'compact' : 'standard');

    if (!isPlainObject(rawCard.binding)) {
      throw new ContractValidationError('INVALID_SCHEMA', 'Card binding must be an object.', `${basePath}.binding`);
    }
    if (typeof rawCard.binding.source !== 'string' || !rawCard.binding.source || rawCard.binding.source.length > MAX_SOURCE_LENGTH) {
      throw new ContractValidationError('INVALID_SCHEMA', `binding.source must be a non-empty string up to ${MAX_SOURCE_LENGTH} chars.`, `${basePath}.binding.source`);
    }
    const source = stripControlChars(rawCard.binding.source, { collapseWhitespace: true }).trim();
    if (!source) {
      throw new ContractValidationError('INVALID_SCHEMA', 'binding.source must not be blank.', `${basePath}.binding.source`);
    }

    let hostId = null;
    if (rawCard.binding.hostId !== undefined && rawCard.binding.hostId !== null) {
      if (typeof rawCard.binding.hostId !== 'string' || rawCard.binding.hostId.length > MAX_SOURCE_LENGTH) {
        throw new ContractValidationError('INVALID_SCHEMA', `binding.hostId must be a string up to ${MAX_SOURCE_LENGTH} chars.`, `${basePath}.binding.hostId`);
      }
      hostId = stripControlChars(rawCard.binding.hostId, { collapseWhitespace: true }).trim() || null;
    }

    let fieldKeys = null;
    if (rawCard.binding.fieldKeys !== undefined && rawCard.binding.fieldKeys !== null) {
      if (!Array.isArray(rawCard.binding.fieldKeys) || rawCard.binding.fieldKeys.length > MAX_FIELD_KEYS) {
        throw new ContractValidationError('INVALID_SCHEMA', `binding.fieldKeys must be an array with at most ${MAX_FIELD_KEYS} entries.`, `${basePath}.binding.fieldKeys`);
      }
      const seenKeys = new Set();
      fieldKeys = rawCard.binding.fieldKeys.map((key, keyIdx) => {
        if (typeof key !== 'string' || !key || key.length > MAX_SOURCE_LENGTH) {
          throw new ContractValidationError('INVALID_SCHEMA', 'Each fieldKey must be a non-empty string up to 120 chars.', `${basePath}.binding.fieldKeys[${keyIdx}]`);
        }
        const cleaned = stripControlChars(key, { collapseWhitespace: true });
        if (seenKeys.has(cleaned)) {
          throw new ContractValidationError('INVALID_SCHEMA', `Duplicate fieldKey "${cleaned}".`, `${basePath}.binding.fieldKeys[${keyIdx}]`);
        }
        seenKeys.add(cleaned);
        return cleaned;
      });
    }

    let fieldLabels = null;
    if (rawCard.binding.fieldLabels !== undefined && rawCard.binding.fieldLabels !== null) {
      if (!isPlainObject(rawCard.binding.fieldLabels)) {
        throw new ContractValidationError('INVALID_SCHEMA', 'binding.fieldLabels must be an object.', `${basePath}.binding.fieldLabels`);
      }
      const entries = Object.entries(rawCard.binding.fieldLabels);
      if (entries.length > MAX_FIELD_LABELS) {
        throw new ContractValidationError('INVALID_SCHEMA', `binding.fieldLabels may have at most ${MAX_FIELD_LABELS} entries.`, `${basePath}.binding.fieldLabels`);
      }
      /** @type {Record<string, string>} */
      const normalizedLabels = {};
      const keySet = fieldKeys ? new Set(fieldKeys) : null;
      for (const [k, v] of entries) {
        if (!k || k.length > MAX_SOURCE_LENGTH || typeof v !== 'string' || v.length > MAX_SOURCE_LENGTH) {
          throw new ContractValidationError('INVALID_SCHEMA', 'Invalid fieldLabels entry.', `${basePath}.binding.fieldLabels`);
        }
        const cleanK = stripControlChars(k, { collapseWhitespace: true });
        if (keySet && !keySet.has(cleanK)) {
          throw new ContractValidationError('INVALID_SCHEMA', `fieldLabels key "${cleanK}" is not in fieldKeys.`, `${basePath}.binding.fieldLabels`);
        }
        normalizedLabels[cleanK] = stripControlChars(v, { collapseWhitespace: true }).trim();
      }
      fieldLabels = normalizedLabels;
    }

    let chart = null;
    if (rawCard.chart !== undefined && rawCard.chart !== null) {
      if (!isPlainObject(rawCard.chart)) {
        throw new ContractValidationError('INVALID_SCHEMA', 'card.chart must be an object.', `${basePath}.chart`);
      }
      if (typeof rawCard.chart.seriesID !== 'string' || !rawCard.chart.seriesID.trim() || rawCard.chart.seriesID.length > MAX_SERIES_ID_LENGTH) {
        throw new ContractValidationError('INVALID_SCHEMA', `chart.seriesID must be non-empty and up to ${MAX_SERIES_ID_LENGTH} chars.`, `${basePath}.chart.seriesID`);
      }
      const style = rawCard.chart.style ?? 'line';
      if (typeof style !== 'string' || !CHART_STYLES.includes(/** @type {any} */ (style))) {
        throw new ContractValidationError('INVALID_SCHEMA', 'Invalid chart.style.', `${basePath}.chart.style`);
      }
      chart = {
        seriesID: stripControlChars(rawCard.chart.seriesID, { collapseWhitespace: true }).trim(),
        style: /** @type {'line' | 'area' | 'bar'} */ (style),
      };
    }

    if (type === 'hostChart' && (!chart || !hostId)) {
      throw new ContractValidationError('INVALID_SCHEMA', 'hostChart card requires both chart and non-empty binding.hostId.', basePath);
    }

    return {
      id,
      type,
      title: cardTitle,
      binding: { source, hostId, fieldKeys, fieldLabels },
      chart,
      size,
      compact,
      density,
      presentationDensity,
      capability,
      notice,
    };
  });

  let sections = null;
  if (data.sections !== undefined && data.sections !== null) {
    if (!Array.isArray(data.sections) || data.sections.length > MAX_SECTIONS) {
      throw new ContractValidationError('INVALID_SCHEMA', `sections must be an array with at most ${MAX_SECTIONS} items.`, 'sections');
    }
    const sectionIds = new Set();
    const referencedCardIds = [];
    sections = data.sections.map((rawSection, idx) => {
      const basePath = `sections[${idx}]`;
      if (!isPlainObject(rawSection)) {
        throw new ContractValidationError('INVALID_SCHEMA', 'Section must be an object.', basePath);
      }
      if (typeof rawSection.id !== 'string' || !rawSection.id.trim() || rawSection.id.length > MAX_ID_LENGTH) {
        throw new ContractValidationError('INVALID_SCHEMA', `Section id must be non-empty up to ${MAX_ID_LENGTH} chars.`, `${basePath}.id`);
      }
      const secId = stripControlChars(rawSection.id, { collapseWhitespace: true }).trim();
      if (sectionIds.has(secId)) {
        throw new ContractValidationError('INVALID_SCHEMA', `Duplicate section id "${secId}".`, `${basePath}.id`);
      }
      sectionIds.add(secId);

      if (typeof rawSection.title !== 'string' || !rawSection.title.trim() || rawSection.title.length > MAX_TITLE_LENGTH) {
        throw new ContractValidationError('INVALID_SCHEMA', `Section title must be non-empty up to ${MAX_TITLE_LENGTH} chars.`, `${basePath}.title`);
      }
      const secTitle = stripControlChars(rawSection.title, { collapseWhitespace: true }).trim();

      if (!Array.isArray(rawSection.cardIDs) || rawSection.cardIDs.length > MAX_CARDS) {
        throw new ContractValidationError('INVALID_SCHEMA', `Section cardIDs must be an array up to ${MAX_CARDS} items.`, `${basePath}.cardIDs`);
      }
      const cardIDs = rawSection.cardIDs.map((ref, refIdx) => {
        if (typeof ref !== 'string' || !ref) {
          throw new ContractValidationError('INVALID_SCHEMA', 'Section cardID must be a non-empty string.', `${basePath}.cardIDs[${refIdx}]`);
        }
        const cleanedRef = stripControlChars(ref, { collapseWhitespace: true });
        referencedCardIds.push(cleanedRef);
        return cleanedRef;
      });
      return { id: secId, title: secTitle, cardIDs };
    });

    const refSet = new Set(referencedCardIds);
    if (referencedCardIds.length !== cards.length || refSet.size !== cards.length || ![...refSet].every((id) => cardIdSet.has(id))) {
      throw new ContractValidationError('INVALID_SCHEMA', 'sections must partition every card id exactly once.', 'sections');
    }
  }

  const orderedSections = sections ?? [{ id: 'dashboard', title, cardIDs: cards.map((c) => c.id) }];

  return {
    version: 1,
    title,
    columns: data.columns,
    visualDensity,
    resolvedVisualDensity: visualDensity,
    appearance,
    resolvedAppearance: appearance,
    screenPaging,
    usesScreenPaging: screenPaging,
    cards,
    sections,
    orderedSections,
    byteLength,
  };
}

/**
 * Mirrors DashboardConfiguration.Card.selectStatistics in Swift.
 * @param {{ binding: { fieldKeys: string[] | null, fieldLabels: Record<string, string> | null } }} card
 * @param {Array<{ id: string, label: string, value: { kind: string, value: unknown, displayText: string }, unit: string }>} statistics
 */
export function selectCardStatistics(card, statistics) {
  const keys = card.binding.fieldKeys ?? statistics.map((s) => s.id);
  const labels = card.binding.fieldLabels ?? {};
  return keys
    .filter((key) => !isCredentialLikeKey(key))
    .map((key) => {
      const stat = statistics.find((item) => item.id === key);
      return {
        id: key,
        label: labels[key] ?? stat?.label ?? key,
        value: stat?.value ?? { kind: 'missing', value: null, displayText: 'Unavailable' },
        unit: stat?.unit ?? '',
      };
    });
}

/**
 * Mirrors WidgetSize.span(inColumns:) and WidgetGridPlacement.place(sizes:columns:).
 * @param {'small' | 'medium' | 'large' | null | undefined} size
 * @param {number} columns
 */
export function widgetSizeSpan(size, columns) {
  const clampedCols = Math.min(MAX_COLUMNS, Math.max(MIN_COLUMNS, Math.trunc(columns) || 1));
  const wide = Math.min(2, clampedCols);
  if (size === 'large') return { columns: wide, rows: wide };
  if (size === 'medium') return { columns: wide, rows: 1 };
  return { columns: 1, rows: 1 };
}

/**
 * Forward-only grid placement preserving visual reading order (no backfill).
 * @param {Array<'small' | 'medium' | 'large' | null | undefined>} sizes
 * @param {number} requestedColumns
 */
export function computeWidgetGridPlacement(sizes, requestedColumns) {
  const columns = Math.min(MAX_COLUMNS, Math.max(MIN_COLUMNS, Math.trunc(requestedColumns) || 1));
  const occupied = new Set();
  let cursor = 0;

  return sizes.map((size) => {
    const span = widgetSizeSpan(size, columns);
    while (true) {
      const row = Math.floor(cursor / columns);
      const column = cursor % columns;
      if (column + span.columns <= columns) {
        let fits = true;
        for (let r = row; r < row + span.rows && fits; r += 1) {
          for (let c = column; c < column + span.columns; c += 1) {
            if (occupied.has(`${r}:${c}`)) {
              fits = false;
              break;
            }
          }
        }
        if (fits) {
          for (let r = row; r < row + span.rows; r += 1) {
            for (let c = column; c < column + span.columns; c += 1) {
              occupied.add(`${r}:${c}`);
            }
          }
          cursor += span.columns;
          return { row, column, span };
        }
      }
      cursor += 1;
    }
  });
}

/**
 * Normalizes a Miradita StatisticValue preserving 0, false, text, and missing distinctly.
 * @param {unknown} raw
 */
export function normalizeStatisticValue(raw) {
  if (raw === null || raw === undefined) {
    return { kind: /** @type {const} */ ('missing'), value: null, displayText: 'Unavailable' };
  }
  // Support tagged Swift-style or JSON-encoded objects like { number: 42 }, { kind: 'number', value: 42 }
  if (isPlainObject(raw)) {
    if ('missing' in raw || raw.kind === 'missing') {
      return { kind: /** @type {const} */ ('missing'), value: null, displayText: 'Unavailable' };
    }
    if ('boolean' in raw && typeof raw.boolean === 'boolean') {
      return { kind: /** @type {const} */ ('boolean'), value: raw.boolean, displayText: raw.boolean ? 'Yes' : 'No' };
    }
    if ('number' in raw && typeof raw.number === 'number' && Number.isFinite(raw.number)) {
      return { kind: /** @type {const} */ ('number'), value: raw.number, displayText: formatStatisticNumber(raw.number) };
    }
    if ('text' in raw && typeof raw.text === 'string') {
      const text = sanitizeText(raw.text, MAX_DETAIL_LENGTH, { trim: false });
      return { kind: /** @type {const} */ ('text'), value: text, displayText: text };
    }
    if (typeof raw.kind === 'string' && 'value' in raw) {
      return normalizeStatisticValue(raw.value);
    }
    return { kind: /** @type {const} */ ('missing'), value: null, displayText: 'Unavailable' };
  }
  if (typeof raw === 'boolean') {
    return { kind: /** @type {const} */ ('boolean'), value: raw, displayText: raw ? 'Yes' : 'No' };
  }
  if (typeof raw === 'number') {
    if (!Number.isFinite(raw)) {
      return { kind: /** @type {const} */ ('missing'), value: null, displayText: 'Unavailable' };
    }
    return { kind: /** @type {const} */ ('number'), value: raw, displayText: formatStatisticNumber(raw) };
  }
  if (typeof raw === 'string') {
    const text = sanitizeText(raw, MAX_DETAIL_LENGTH, { trim: false });
    return { kind: /** @type {const} */ ('text'), value: text, displayText: text };
  }
  return { kind: /** @type {const} */ ('missing'), value: null, displayText: 'Unavailable' };
}

/**
 * Formats numbers matching Swift's `.number.precision(.fractionLength(0...1))`.
 * @param {number} value
 * @returns {string}
 */
function formatStatisticNumber(value) {
  if (Object.is(value, -0)) return '0';
  const rounded = Math.round(value * 10) / 10;
  return Number.isInteger(rounded) ? String(rounded) : rounded.toFixed(1);
}

/**
 * Computes clamped gauge fill fraction matching Swift GaugeItem.fraction.
 * @param {number | null} value
 * @param {number} minimum
 * @param {number} maximum
 * @returns {number | null}
 */
export function computeGaugeFraction(value, minimum, maximum) {
  if (value === null || !Number.isFinite(value)) return null;
  if (!Number.isFinite(minimum) || !Number.isFinite(maximum) || maximum <= minimum || !Number.isFinite(maximum - minimum)) {
    return null;
  }
  if (value <= minimum) return 0;
  if (value >= maximum) return 1;
  return (value - minimum) / (maximum - minimum);
}

/**
 * Normalizes a host snapshot item (from WidgetValue.metrics, Beszel RecordPage, or e-ink payload).
 * Also accepts its own output, because compact snapshots are normalized again as widgets.
 * @param {unknown} raw
 * @param {number} index
 */
function normalizeHostItem(raw, index) {
  if (!isPlainObject(raw)) {
    throw new ContractValidationError('INVALID_SCHEMA', 'Host entry must be an object.', `hosts[${index}]`);
  }
  const info = isPlainObject(raw.info) ? raw.info : null;
  const rawName = raw.name ?? raw.id ?? `Host ${index + 1}`;
  const name = sanitizeText(String(rawName), MAX_TITLE_LENGTH, { fallback: `Host ${index + 1}` });
  const rawId = typeof raw.id === 'string' && raw.id.trim()
    ? raw.id
    : name.toLowerCase().replace(/[^a-z0-9_-]+/g, '-').replace(/^-|-$/g, '') || `host-${index + 1}`;
  const id = sanitizeText(rawId, MAX_ID_LENGTH, { fallback: `host-${index + 1}` });

  const rawStatus = String(raw.status ?? 'unknown').toLowerCase().trim();
  const status = HOST_STATES.includes(/** @type {any} */ (rawStatus))
    ? /** @type {'up' | 'down' | 'paused' | 'pending' | 'unknown'} */ (rawStatus)
    : 'unknown';

  const cpu = finiteNumber(raw.cpu ?? info?.cpu);
  const memory = finiteNumber(raw.memory ?? raw.mem ?? info?.mp);
  const disk = finiteNumber(raw.disk ?? info?.dp);
  const temperatureC = finiteNumber(raw.temperatureC ?? raw.temperature ?? raw.temp ?? info?.dt);
  const bytesPerSecond = finiteNumber(raw.bytesPerSecond ?? raw.net ?? raw.bb ?? info?.bb ?? info?.b);
  const uptimeSeconds = finiteNumber(raw.uptimeSeconds ?? raw.uptime ?? raw.u ?? info?.u);
  const agentVersion = typeof (raw.agentVersion ?? info?.v) === 'string'
    ? sanitizeText(String(raw.agentVersion ?? info?.v), 48)
    : null;

  const rawLa = raw.loadAverage ?? raw.la ?? info?.la;
  const loadAverage = Array.isArray(rawLa)
    ? rawLa.slice(0, 3).map(finiteNumber).filter((n) => n !== null)
    : null;

  const sampledAtMs = parseTimestampMs(raw.sampledAt ?? raw.sampledAtMs ?? raw.updated ?? raw.ts ?? raw.timestamp);

  const rawHistory = Array.isArray(raw.history) ? raw.history.slice(-MAX_HISTORY_POINTS) : [];
  const history = rawHistory
    .filter(isPlainObject)
    .map((point) => ({
      dateMs: parseTimestampMs(point.date ?? point.dateMs ?? point.ts ?? point.created),
      cpu: finiteNumber(point.cpu),
      memory: finiteNumber(point.memory ?? point.mp),
    }))
    .filter((point) => point.dateMs !== null);

  return {
    id,
    name,
    status,
    sampledAtMs,
    cpu,
    memory,
    disk,
    temperatureC,
    bytesPerSecond,
    uptimeSeconds,
    agentVersion,
    loadAverage: loadAverage && loadAverage.length > 0 ? loadAverage : null,
    history,
  };
}

/**
 * Unwraps a WidgetValue from either `{ family, items/reason }` or Swift-style `{ statistics: [...] }` shapes.
 * @param {unknown} rawValue
 * @param {string} fallbackFamily
 */
function unwrapWidgetValue(rawValue, fallbackFamily) {
  if (isPlainObject(rawValue)) {
    if (typeof rawValue.family === 'string' && WIDGET_FAMILIES.includes(/** @type {any} */ (rawValue.family))) {
      const fam = /** @type {typeof WIDGET_FAMILIES[number]} */ (rawValue.family);
      if (fam === 'unsupported') {
        return { family: fam, payload: rawValue.reason ?? rawValue.message ?? rawValue.value ?? 'Unsupported widget.' };
      }
      return { family: fam, payload: rawValue.items ?? rawValue.value ?? rawValue[fam] ?? [] };
    }
    for (const fam of WIDGET_FAMILIES) {
      if (fam in rawValue) {
        return { family: fam, payload: rawValue[fam] };
      }
    }
  }
  if (Array.isArray(rawValue) && WIDGET_FAMILIES.includes(/** @type {any} */ (fallbackFamily))) {
    return { family: /** @type {typeof WIDGET_FAMILIES[number]} */ (fallbackFamily), payload: rawValue };
  }
  if (typeof rawValue === 'string' && fallbackFamily === 'unsupported') {
    return { family: /** @type {const} */ ('unsupported'), payload: rawValue };
  }
  return { family: /** @type {const} */ ('unsupported'), payload: 'Unsupported widget value shape.' };
}

/**
 * Normalizes a WidgetSnapshot matching Sources/DashboardCore/WidgetContract.swift.
 * Enforces family match, credential suppression, and strict bounds.
 *
 * @param {unknown} input
 */
export function parseWidgetSnapshot(input) {
  const { data } = typeof input === 'string'
    ? parseBoundedInput(input, MAX_SNAPSHOT_BYTES)
    : { data: input };

  if (!isPlainObject(data)) {
    throw new ContractValidationError('INVALID_SCHEMA', 'WidgetSnapshot must be an object.');
  }

  const rawConfig = isPlainObject(data.config) ? data.config : data;
  const rawId = rawConfig.id ?? data.id;
  if (typeof rawId !== 'string' || !rawId.trim() || rawId.length > MAX_ID_LENGTH) {
    throw new ContractValidationError('INVALID_SCHEMA', 'WidgetSnapshot config.id must be a non-empty string.', 'config.id');
  }
  const id = sanitizeText(rawId, MAX_ID_LENGTH);

  const rawTitle = rawConfig.title ?? data.title ?? id;
  const title = sanitizeText(String(rawTitle), MAX_TITLE_LENGTH, { fallback: id });

  const rawFamily = String(rawConfig.family ?? data.family ?? 'unsupported');
  if (!WIDGET_FAMILIES.includes(/** @type {any} */ (rawFamily))) {
    throw new ContractValidationError('INVALID_SCHEMA', `Unknown widget family "${rawFamily}".`, 'config.family');
  }
  const family = /** @type {typeof WIDGET_FAMILIES[number]} */ (rawFamily);

  const source = sanitizeText(String(rawConfig.source ?? data.source ?? 'unknown'), MAX_SOURCE_LENGTH, { fallback: 'unknown' });
  const rawProvenance = String(rawConfig.provenance ?? data.provenance ?? 'live').toLowerCase();
  const provenance = /** @type {'live' | 'fixture'} */ (
    rawProvenance === 'fixture' || rawProvenance === 'synthetic' ? 'fixture' : 'live'
  );

  const rawStale = finiteNumber(rawConfig.staleAfter ?? data.staleAfter);
  const staleAfter = rawStale === null
    ? DEFAULT_STALE_AFTER_SECONDS
    : Math.min(MAX_STALE_AFTER_SECONDS, Math.max(0, rawStale));

  const sampledAtMs = parseTimestampMs(data.sampledAt ?? data.sampledAtMs);
  const sourceIsStale = data.sourceIsStale === true;

  let issue = /** @type {'unavailable' | 'authentication' | 'unsupported' | null} */ (null);
  if (typeof data.issue === 'string' && WIDGET_ISSUES.includes(/** @type {any} */ (data.issue))) {
    issue = /** @type {any} */ (data.issue);
  }

  /** @type {Record<string, string>} */
  const fieldNotices = {};
  if (isPlainObject(data.fieldNotices)) {
    for (const [k, v] of Object.entries(data.fieldNotices).slice(0, MAX_FIELD_LABELS)) {
      if (isCredentialLikeKey(k)) continue;
      if (typeof v === 'string') {
        fieldNotices[sanitizeText(k, MAX_SOURCE_LENGTH)] = sanitizeText(v, MAX_NOTICE_LENGTH);
      }
    }
  }

  const unwrapped = unwrapWidgetValue(data.value, family);
  /** @type {{ family: typeof WIDGET_FAMILIES[number], items?: any[], reason?: string }} */
  let value;

  // Enforce WidgetSnapshot.init family invariant from Swift!
  if (unwrapped.family !== family) {
    value = { family: 'unsupported', reason: `Unsupported value for ${title}` };
    issue = 'unsupported';
  } else if (family === 'unsupported') {
    value = {
      family: 'unsupported',
      reason: sanitizeText(String(unwrapped.payload ?? 'This widget has no browser view yet.'), MAX_NOTICE_LENGTH, {
        fallback: 'This widget has no browser view yet.',
      }),
    };
  } else if (!Array.isArray(unwrapped.payload)) {
    value = { family: 'unsupported', reason: `Unsupported value for ${title}` };
    issue = 'unsupported';
  } else {
    const rawItems = unwrapped.payload.slice(0, MAX_ITEMS_PER_WIDGET);
    if (family === 'metrics') {
      value = { family: 'metrics', items: rawItems.map((item, i) => normalizeHostItem(item, i)) };
    } else if (family === 'statistics') {
      const items = rawItems
        .filter(isPlainObject)
        .filter((item) => !isCredentialLikeKey(item.id) && !isCredentialLikeKey(item.label))
        .map((item, i) => ({
          id: sanitizeText(String(item.id ?? `stat-${i}`), MAX_ID_LENGTH, { fallback: `stat-${i}` }),
          label: sanitizeText(String(item.label ?? item.id ?? `Metric ${i + 1}`), MAX_TITLE_LENGTH, { fallback: `Metric ${i + 1}` }),
          value: normalizeStatisticValue(item.value),
          unit: sanitizeText(String(item.unit ?? ''), MAX_UNIT_LENGTH),
        }));
      value = { family: 'statistics', items };
    } else if (family === 'list') {
      const items = rawItems
        .filter(isPlainObject)
        .filter((item) => !isCredentialLikeKey(item.id) && !isCredentialLikeKey(item.title))
        .map((item, i) => ({
          id: sanitizeText(String(item.id ?? `item-${i}`), MAX_ID_LENGTH, { fallback: `item-${i}` }),
          title: sanitizeText(String(item.title ?? item.id ?? `Item ${i + 1}`), MAX_TITLE_LENGTH, { fallback: `Item ${i + 1}` }),
          detail: sanitizeText(String(item.detail ?? ''), MAX_DETAIL_LENGTH),
          state: sanitizeText(String(item.state ?? 'Unknown'), 64, { fallback: 'Unknown' }),
        }));
      value = { family: 'list', items };
    } else if (family === 'health') {
      const items = rawItems
        .filter(isPlainObject)
        .filter((item) => !isCredentialLikeKey(item.id) && !isCredentialLikeKey(item.title))
        .map((item, i) => {
          const st = String(item.state ?? 'unknown').toLowerCase().trim();
          return {
            id: sanitizeText(String(item.id ?? `health-${i}`), MAX_ID_LENGTH, { fallback: `health-${i}` }),
            title: sanitizeText(String(item.title ?? item.id ?? `Check ${i + 1}`), MAX_TITLE_LENGTH, { fallback: `Check ${i + 1}` }),
            detail: sanitizeText(String(item.detail ?? ''), MAX_DETAIL_LENGTH),
            state: HEALTH_STATES.includes(/** @type {any} */ (st))
              ? /** @type {'healthy' | 'warning' | 'critical' | 'unknown'} */ (st)
              : 'unknown',
          };
        });
      value = { family: 'health', items };
    } else if (family === 'gauges') {
      const items = rawItems
        .filter(isPlainObject)
        .filter((item) => !isCredentialLikeKey(item.id) && !isCredentialLikeKey(item.title))
        .map((item, i) => {
          const measured = finiteNumber(item.value);
          const minimum = finiteNumber(item.minimum) ?? 0;
          const maximum = finiteNumber(item.maximum) ?? 100;
          return {
            id: sanitizeText(String(item.id ?? `gauge-${i}`), MAX_ID_LENGTH, { fallback: `gauge-${i}` }),
            title: sanitizeText(String(item.title ?? item.id ?? `Gauge ${i + 1}`), MAX_TITLE_LENGTH, { fallback: `Gauge ${i + 1}` }),
            value: measured,
            unit: sanitizeText(String(item.unit ?? ''), MAX_UNIT_LENGTH),
            minimum,
            maximum,
            fraction: computeGaugeFraction(measured, minimum, maximum),
          };
        });
      value = { family: 'gauges', items };
    } else {
      // timeSeries
      const items = rawItems
        .filter(isPlainObject)
        .filter((item) => !isCredentialLikeKey(item.id) && !isCredentialLikeKey(item.title))
        .map((item, i) => {
          const rawPoints = Array.isArray(item.points) ? item.points.slice(-MAX_HISTORY_POINTS) : [];
          const points = rawPoints
            .filter(isPlainObject)
            .map((pt) => ({
              dateMs: parseTimestampMs(pt.date ?? pt.ts ?? pt.timestamp),
              value: finiteNumber(pt.value),
              segment: typeof pt.segment === 'number' && Number.isInteger(pt.segment) && pt.segment >= 0 ? pt.segment : 0,
            }))
            .filter((pt) => pt.dateMs !== null && pt.value !== null);
          return {
            id: sanitizeText(String(item.id ?? `series-${i}`), MAX_ID_LENGTH, { fallback: `series-${i}` }),
            title: sanitizeText(String(item.title ?? item.id ?? `Series ${i + 1}`), MAX_TITLE_LENGTH, { fallback: `Series ${i + 1}` }),
            unit: sanitizeText(String(item.unit ?? ''), MAX_UNIT_LENGTH),
            points,
          };
        });
      value = { family: 'timeSeries', items };
    }
  }

  let failedResponse = null;
  if (isPlainObject(data.failedResponse)) {
    const failIssue = typeof data.failedResponse.issue === 'string' && WIDGET_ISSUES.includes(/** @type {any} */ (data.failedResponse.issue))
      ? /** @type {any} */ (data.failedResponse.issue)
      : 'unavailable';
    failedResponse = {
      issue: failIssue,
      reason: typeof data.failedResponse.reason === 'string' ? sanitizeText(data.failedResponse.reason, MAX_NOTICE_LENGTH) : null,
      receivedAtMs: parseTimestampMs(data.failedResponse.receivedAt ?? data.failedResponse.receivedAtMs),
      source: sanitizeText(String(data.failedResponse.source ?? source), MAX_SOURCE_LENGTH, { fallback: source }),
    };
  }

  return {
    id,
    config: { id, title, family, source, provenance, staleAfter },
    value,
    sampledAtMs,
    issue,
    sourceIsStale,
    fieldNotices,
    failedResponse,
  };
}

/**
 * Parses an array or `{ snapshots: [...] }` envelope of WidgetSnapshots.
 * @param {unknown} input
 */
export function parseWidgetSnapshots(input) {
  const { data, byteLength } = parseBoundedInput(input, MAX_SNAPSHOT_BYTES);
  const list = Array.isArray(data)
    ? data
    : isPlainObject(data) && Array.isArray(data.snapshots)
      ? data.snapshots
      : isPlainObject(data) && Array.isArray(data.widgets)
        ? data.widgets
        : null;

  if (!list) {
    throw new ContractValidationError('INVALID_SCHEMA', 'Expected an array of WidgetSnapshot objects.');
  }
  if (list.length > MAX_CARDS) {
    throw new ContractValidationError('INVALID_SCHEMA', `WidgetSnapshot collection exceeds maximum of ${MAX_CARDS} items.`);
  }
  return {
    snapshots: list.map((item) => parseWidgetSnapshot(item)),
    byteLength,
  };
}

/**
 * Exact port of Swift WidgetSnapshot.isStale(at:) in Sources/DashboardCore/WidgetContract.swift.
 * Returns true if sourceIsStale, sampledAtMs is null, clock skew < -60s, or age >= staleAfter.
 *
 * @param {{ sourceIsStale?: boolean, sampledAtMs: number | null, config: { staleAfter: number } }} snapshot
 * @param {number} nowMs
 * @returns {boolean}
 */
export function isSnapshotStale(snapshot, nowMs) {
  if (snapshot.sourceIsStale || snapshot.sampledAtMs === null) return true;
  const ageSeconds = (nowMs - snapshot.sampledAtMs) / 1000;
  return ageSeconds < -FUTURE_CLOCK_SKEW_SECONDS || ageSeconds >= snapshot.config.staleAfter;
}

/**
 * Parses a compact `/v1/eink-snapshot` payload or a Miradita Worker Beszel `RecordPage<SystemRecord>`
 * payload with strict size & field bounds. A record page holds full Beszel records for up to 500
 * systems, so it gets the snapshot byte budget; the compact format keeps its device-sized one.
 *
 * Reads the worker's host keys (`name`, `status`, `cpu`, `mem`, `disk`, `temp`, `updated`)
 * and Beszel record keys (`info.*`).
 *
 * @param {unknown} input
 */
export function parseEinkSnapshot(input) {
  const { data, byteLength } = parseBoundedInput(input, MAX_SNAPSHOT_BYTES);
  return normalizeEinkSnapshot(data, byteLength);
}

/**
 * @param {unknown} data
 * @param {number} byteLength
 */
function normalizeEinkSnapshot(data, byteLength) {
  if (!isPlainObject(data)) {
    throw new ContractValidationError('INVALID_SCHEMA', 'Compact e-ink snapshot must be a JSON object.');
  }

  const version = data.version ?? data.v ?? 1;
  if (version !== 1) {
    throw new ContractValidationError('UNSUPPORTED_VERSION', 'Compact e-ink snapshot version must be 1.', 'version');
  }

  const rawHosts = Array.isArray(data.hosts)
    ? data.hosts
    : Array.isArray(data.systems)
      ? data.systems
      : Array.isArray(data.items)
        ? data.items
        : null;

  if (!rawHosts) {
    throw new ContractValidationError('INVALID_SCHEMA', 'Compact e-ink snapshot must contain a hosts/systems/items array.');
  }
  const isRecordPage = rawHosts === data.items;
  if (!isRecordPage && byteLength > MAX_EINK_BYTES) {
    throw new ContractValidationError('TOO_LARGE', `Payload exceeds ${MAX_EINK_BYTES} byte limit (${byteLength} bytes).`);
  }
  if (isRecordPage && rawHosts.length > MAX_RECORD_PAGE_HOSTS) {
    throw new ContractValidationError('INVALID_SCHEMA', `Record page exceeds maximum of ${MAX_RECORD_PAGE_HOSTS} hosts.`, 'items');
  }
  if (!isRecordPage && rawHosts.length > MAX_HOSTS) {
    throw new ContractValidationError('INVALID_SCHEMA', `Compact e-ink snapshot exceeds maximum of ${MAX_HOSTS} hosts.`, 'hosts');
  }
  // PocketBase reports -1 when the total was not counted.
  const totalItems = isRecordPage ? finiteNumber(data.totalItems) : null;
  const hostsTotal = totalItems !== null && Number.isInteger(totalItems) && totalItems > rawHosts.length ? totalItems : rawHosts.length;

  // Only a first page smaller than the maximum can be fixed by asking for a larger one.
  const canLoadMore = hostsTotal > rawHosts.length && (finiteNumber(data.page) ?? 1) === 1
    && (finiteNumber(data.perPage) ?? rawHosts.length) < MAX_RECORD_PAGE_HOSTS;

  const hosts = rawHosts.map((host, idx) => normalizeHostItem(host, idx));

  const rawProv = typeof data.provenance === 'string' ? data.provenance.toLowerCase() : null;
  const isSynthetic = data.synthetic === true || rawProv === 'synthetic' || rawProv === 'fixture';
  const provenance = /** @type {'live' | 'fixture'} */ (isSynthetic ? 'fixture' : 'live');

  const topTimestamp = parseTimestampMs(data.sampledAt ?? data.generatedAt ?? data.updated ?? data.ts ?? data.timestamp);
  const hostTimestamps = hosts.map((h) => h.sampledAtMs).filter((t) => t !== null);
  const sampledAtMs = topTimestamp ?? (hostTimestamps.length > 0 ? Math.max(...hostTimestamps) : null);

  const rawStaleAfter = finiteNumber(data.staleAfter ?? data.staleAfterSeconds);
  const staleAfter = rawStaleAfter === null
    ? DEFAULT_STALE_AFTER_SECONDS
    : Math.min(MAX_STALE_AFTER_SECONDS, Math.max(0, rawStaleAfter));

  const stale = data.stale === true || data.sourceIsStale === true;
  const title = sanitizeText(String(data.title ?? data.boardTitle ?? 'Miradita Fleet'), MAX_TITLE_LENGTH, {
    fallback: 'Miradita Fleet',
  });

  return {
    version: 1,
    title,
    provenance,
    synthetic: isSynthetic,
    sampledAtMs,
    stale,
    staleAfter,
    hosts,
    hostsTotal,
    canLoadMore,
    source: 'Compact snapshot',
    notice: /** @type {string | null} */ (null),
    byteLength,
    withinCompactBudget: byteLength <= EINK_COMPACT_BUDGET_BYTES,
  };
}

/**
 * Unhealthy hosts, worst first: down, then warnings, then unknown; ties by highest utilization.
 * @param {Array<{ host: any, item: { state: string } }>} entries
 */
function attentionFirst(entries) {
  const rank = { critical: 0, warning: 1, unknown: 2 };
  const peak = (/** @type {any} */ host) => Math.max(host.cpu ?? -1, host.memory ?? -1, host.disk ?? -1);
  return entries
    .filter(({ item }) => item.state !== 'healthy')
    .sort((a, b) => rank[/** @type {keyof typeof rank} */ (a.item.state)] - rank[/** @type {keyof typeof rank} */ (b.item.state)]
      || peak(b.host) - peak(a.host));
}

/**
 * Projects a parsed `/v1/eink-snapshot` payload into a canonical DashboardConfiguration + WidgetSnapshot[] bundle.
 *
 * A wall cannot be scrolled, so a fleet too big for one card opens on the hosts that need attention
 * and then pages through every host in source order, which keeps each host in the same place.
 * @param {ReturnType<typeof parseEinkSnapshot>} eink
 */
export function einkSnapshotToKioskDocument(eink) {
  const hostsUp = eink.hosts.filter((h) => h.status === 'up').length;
  const cpuValues = eink.hosts.map((h) => h.cpu).filter((v) => v !== null);
  const memValues = eink.hosts.map((h) => h.memory).filter((v) => v !== null);
  const diskValues = eink.hosts.map((h) => h.disk).filter((v) => v !== null);
  const avg = (/** @type {number[]} */ arr) => (arr.length > 0 ? arr.reduce((a, b) => a + b, 0) / arr.length : null);

  const fleetHealthItems = eink.hosts.map((host) => {
    /** @type {'healthy' | 'warning' | 'critical' | 'unknown'} */
    let state = 'unknown';
    if (host.status === 'down') state = 'critical';
    else if (host.status === 'paused' || host.status === 'pending') state = 'warning';
    else if (host.status === 'up') {
      const hotCpu = host.cpu !== null && host.cpu >= 90;
      const hotMem = host.memory !== null && host.memory >= 90;
      const hotDisk = host.disk !== null && host.disk >= 90;
      state = hotCpu || hotMem || hotDisk ? 'warning' : 'healthy';
    }
    const parts = [];
    if (host.cpu !== null) parts.push(`CPU ${formatStatisticNumber(host.cpu)}%`);
    if (host.memory !== null) parts.push(`RAM ${formatStatisticNumber(host.memory)}%`);
    if (host.disk !== null) parts.push(`Disk ${formatStatisticNumber(host.disk)}%`);
    if (host.temperatureC !== null) parts.push(`${formatStatisticNumber(host.temperatureC)}°C`);
    return {
      id: host.id,
      title: host.name,
      detail: parts.join(' · ') || `Status: ${host.status}`,
      state,
    };
  });

  const paged = eink.hosts.length > MAX_SINGLE_PAGE_HOSTS;
  // The overview needs three of the cards; past the card limit, cards grow instead.
  const hostsPerCard = paged ? Math.max(HOSTS_PER_CARD, Math.ceil(eink.hosts.length / (MAX_CARDS - 3))) : MAX_SINGLE_PAGE_HOSTS;
  /** @type {Array<{ id: string, title: string, hosts: typeof eink.hosts }>} */
  const hostCards = [];
  for (let start = 0; start === 0 || start < eink.hosts.length; start += hostsPerCard) {
    const hosts = eink.hosts.slice(start, start + hostsPerCard);
    hostCards.push({
      id: start === 0 ? 'eink-hosts' : `eink-hosts-${hostCards.length + 1}`,
      title: !paged ? 'Computers' : hosts.length === 1 ? `Computer ${start + 1}` : `Computers ${start + 1}–${start + hosts.length}`,
      hosts,
    });
  }

  let healthItems = fleetHealthItems;
  let attentionNotice = null;
  if (paged) {
    const attention = attentionFirst(eink.hosts.map((host, i) => ({ host, item: fleetHealthItems[i] })));
    healthItems = attention.slice(0, MAX_ATTENTION_ITEMS).map(({ item }) => item);
    if (attention.length > healthItems.length) attentionNotice = `${attention.length - healthItems.length} more need attention.`;
    if (attention.length === 0) {
      healthItems = [{ id: 'all-clear', title: 'All clear', detail: `${eink.hosts.length} computers up, none at 90% or more`, state: 'healthy' }];
    }
  }

  let partialNotice = null;
  if (eink.hostsTotal > eink.hosts.length) {
    partialNotice = `Showing ${eink.hosts.length} of ${eink.hostsTotal} computers.`;
    if (eink.canLoadMore) partialNotice += ` Set perPage=${MAX_RECORD_PAGE_HOSTS} in the endpoint URL to load more.`;
  }
  const summaryNotice = [eink.notice, partialNotice].filter(Boolean).join(' ') || null;

  const binding = { source: 'eink-snapshot' };
  const healthCard = { id: 'eink-health', type: 'health', title: paged ? 'Needs Attention' : 'Host Health', size: 'medium', binding, notice: attentionNotice };
  const summaryCards = [
    { id: 'eink-summary', type: 'statistics', title: 'Fleet Summary', size: 'small', binding, notice: summaryNotice },
    { id: 'eink-capacity', type: 'gauges', title: 'Fleet Averages', size: 'small', binding },
  ];
  const hostCardConfigs = hostCards.map((card) => ({
    id: card.id, type: 'hosts', title: card.title, size: paged ? 'small' : 'medium', binding,
  }));
  const overview = paged ? [healthCard, ...summaryCards] : [...hostCardConfigs, ...summaryCards, healthCard];

  const sections = [{ id: 'overview', title: eink.title, cardIDs: overview.map((card) => card.id) }];
  if (paged) {
    const pageCount = Math.ceil(hostCards.length / FLEET_COLUMNS);
    for (let page = 0; page < pageCount; page += 1) {
      sections.push({
        id: `computers-${page + 1}`,
        title: 'Computers',
        cardIDs: hostCards.slice(page * FLEET_COLUMNS, (page + 1) * FLEET_COLUMNS).map((card) => card.id),
      });
    }
  }

  const configuration = parseDashboardConfiguration({
    version: 1,
    title: eink.title,
    columns: eink.hosts.length > 2 ? FLEET_COLUMNS : 2,
    visualDensity: 'standard',
    screenPaging: true,
    cards: paged ? [...overview, ...hostCardConfigs] : overview,
    sections,
  });

  const sourceLabel = eink.provenance === 'fixture' ? `${eink.source} (synthetic)` : eink.source;
  const toSnapshot = (/** @type {string} */ id, /** @type {string} */ title, /** @type {string} */ family, /** @type {any[]} */ items) =>
    parseWidgetSnapshot({
      config: { id, title, family, source: sourceLabel, provenance: eink.provenance, staleAfter: eink.staleAfter },
      value: { family, items },
      sampledAt: eink.sampledAtMs,
      sourceIsStale: eink.stale,
    });
  const healthSnapshot = toSnapshot('eink-health', healthCard.title, 'health', []);
  const snapshots = [
    ...hostCards.map((card) => toSnapshot(card.id, card.title, 'metrics', card.hosts)),
    toSnapshot('eink-summary', 'Fleet Summary', 'statistics', [
      { id: 'hosts-up', label: 'Hosts Online', value: `${hostsUp} / ${eink.hosts.length}`, unit: '' },
      { id: 'avg-cpu', label: 'Avg CPU', value: avg(cpuValues), unit: '%' },
      { id: 'avg-mem', label: 'Avg Memory', value: avg(memValues), unit: '%' },
      { id: 'avg-disk', label: 'Avg Disk', value: avg(diskValues), unit: '%' },
    ]),
    toSnapshot('eink-capacity', 'Fleet Averages', 'gauges', [
      { id: 'gauge-cpu', title: 'CPU Load', value: avg(cpuValues), unit: '%', minimum: 0, maximum: 100 },
      { id: 'gauge-mem', title: 'Memory Usage', value: avg(memValues), unit: '%', minimum: 0, maximum: 100 },
      { id: 'gauge-disk', title: 'Disk Usage', value: avg(diskValues), unit: '%', minimum: 0, maximum: 100 },
    ]),
    // Set after parsing: these titles are computer names, and the credential-name filter for
    // source fields would hide a down host called `secrets-vault`. The text is already sanitized.
    { ...healthSnapshot, value: { family: 'health', items: healthItems } },
  ];

  return {
    payloadType: /** @type {const} */ ('eink-snapshot'),
    configuration,
    snapshots,
    provenance: eink.provenance,
    sampledAtMs: eink.sampledAtMs,
    sourceIsStale: eink.stale,
    staleAfter: eink.staleAfter,
    byteLength: eink.byteLength,
  };
}

/**
 * Unified auto-detecting parser for any supported Miradita wire payload:
 * 1. Combined kiosk bundle `{ configuration, snapshots }`
 * 2. Compact `/v1/eink-snapshot` or Beszel `RecordPage<SystemRecord>`
 * 3. `WidgetSnapshot[]` or `{ snapshots: [...] }`
 * 4. Standalone `DashboardConfiguration`
 * 5. Prometheus instant query response
 *
 * @param {unknown} input
 */
export function parseKioskPayload(input) {
  const { data, byteLength } = parseBoundedInput(input, MAX_SNAPSHOT_BYTES);

  // 1. Combined kiosk bundle
  if (isPlainObject(data) && isPlainObject(data.configuration) && (Array.isArray(data.snapshots) || Array.isArray(data.widgets))) {
    const configuration = parseDashboardConfiguration(data.configuration);
    const { snapshots } = parseWidgetSnapshots(data.snapshots ?? data.widgets);
    const timestamps = snapshots.map((s) => s.sampledAtMs).filter((t) => t !== null);
    const sampledAtMs = parseTimestampMs(data.sampledAt) ?? (timestamps.length > 0 ? Math.max(...timestamps) : null);
    const allFixture = snapshots.length > 0 && snapshots.every((s) => s.config.provenance === 'fixture');
    return {
      payloadType: /** @type {const} */ ('kiosk-bundle'),
      configuration,
      snapshots,
      provenance: /** @type {'live' | 'fixture'} */ (allFixture ? 'fixture' : 'live'),
      sampledAtMs,
      sourceIsStale: snapshots.some((s) => s.sourceIsStale),
      staleAfter: snapshots.reduce((min, s) => Math.min(min, s.config.staleAfter), DEFAULT_STALE_AFTER_SECONDS),
      byteLength,
    };
  }

  // 2. Compact /v1/eink-snapshot or Beszel systems RecordPage
  if (isPlainObject(data) && (Array.isArray(data.hosts) || Array.isArray(data.systems) || Array.isArray(data.items))) {
    return einkSnapshotToKioskDocument(normalizeEinkSnapshot(data, byteLength));
  }

  // Prometheus instant query. A fleet like any other from here on, so it pages, ranks what needs
  // attention and records trends the same way.
  if (isPrometheusResponse(data)) {
    const { hosts, sampledAt, notice } = prometheusHosts(data);
    const fleet = normalizeEinkSnapshot({ title: 'Prometheus Fleet', sampledAt, items: hosts }, byteLength);
    return einkSnapshotToKioskDocument({ ...fleet, source: 'Prometheus', notice });
  }

  // 3. Single WidgetSnapshot object
  if (isPlainObject(data) && isPlainObject(data.config) && 'value' in data) {
    return parseKioskPayload([data]);
  }

  // 4. WidgetSnapshot list or envelope
  if (Array.isArray(data) || (isPlainObject(data) && (Array.isArray(data.snapshots) || Array.isArray(data.widgets)))) {
    const { snapshots } = parseWidgetSnapshots(data);
    const cards = snapshots.map((snap) => ({
      id: snap.id,
      type: snap.config.family === 'metrics' ? 'hosts' : snap.config.family,
      title: snap.config.title,
      binding: { source: snap.config.source },
    }));
    const configuration = parseDashboardConfiguration({
      version: 1,
      title: isPlainObject(data) && typeof data.title === 'string' ? data.title : 'Miradita Dashboard',
      columns: cards.length > 2 ? 3 : Math.max(1, cards.length),
      screenPaging: cards.length > 4,
      cards,
    });
    const timestamps = snapshots.map((s) => s.sampledAtMs).filter((t) => t !== null);
    const sampledAtMs = timestamps.length > 0 ? Math.max(...timestamps) : null;
    const allFixture = snapshots.length > 0 && snapshots.every((s) => s.config.provenance === 'fixture');
    return {
      payloadType: /** @type {const} */ ('widget-snapshots'),
      configuration,
      snapshots,
      provenance: /** @type {'live' | 'fixture'} */ (allFixture ? 'fixture' : 'live'),
      sampledAtMs,
      sourceIsStale: snapshots.some((s) => s.sourceIsStale),
      staleAfter: snapshots.reduce((min, s) => Math.min(min, s.config.staleAfter), DEFAULT_STALE_AFTER_SECONDS),
      byteLength,
    };
  }

  // 4. Standalone DashboardConfiguration
  if (isPlainObject(data) && data.version === 1 && Array.isArray(data.cards)) {
    const configuration = parseDashboardConfiguration(data);
    const snapshots = configuration.cards.map((card) =>
      parseWidgetSnapshot({
        config: {
          id: card.id,
          title: card.title ?? card.id,
          family: mapCardTypeToFamily(card.type),
          source: card.binding.source,
          provenance: card.binding.source.startsWith('demo:') ? 'fixture' : 'live',
          staleAfter: DEFAULT_STALE_AFTER_SECONDS,
        },
        value: { family: mapCardTypeToFamily(card.type), items: [] },
        sampledAt: null,
        issue: 'unavailable',
      }),
    );
    return {
      payloadType: /** @type {const} */ ('dashboard-configuration'),
      configuration,
      snapshots,
      provenance: /** @type {'live' | 'fixture'} */ ('live'),
      sampledAtMs: null,
      sourceIsStale: true,
      staleAfter: DEFAULT_STALE_AFTER_SECONDS,
      byteLength,
    };
  }

  throw new ContractValidationError('INVALID_SCHEMA', 'Unrecognized Miradita kiosk payload format.');
}

/**
 * Maps DashboardConfiguration card types to WidgetConfig families.
 * @param {string} cardType
 * @returns {typeof WIDGET_FAMILIES[number]}
 */
export function mapCardTypeToFamily(cardType) {
  switch (cardType) {
    case 'hosts':
    case 'metrics':
      return 'metrics';
    case 'statistics':
      return 'statistics';
    case 'list':
      return 'list';
    case 'health':
      return 'health';
    case 'gauges':
      return 'gauges';
    case 'hostChart':
    case 'timeSeries':
      return 'timeSeries';
    default:
      return 'unsupported';
  }
}

/**
 * A document with nothing in it, shown while a configured endpoint has not answered.
 * A configured kiosk must never fill that gap with demo numbers.
 */
export function createEmptyKioskDocument() {
  return parseKioskPayload({ version: 1, title: 'Miradita', columns: 1, cards: [] });
}

/**
 * Generates a synthetic, clearly-labeled demo dashboard bundle matching
 * Miradita's WidgetFixtures.healthySamples & DashboardConfiguration.showcase.
 *
 * @param {number} [nowMs]
 */
export function createDemoKioskDocument(nowMs = Date.now()) {
  const t = (/** @type {number} */ minutesAgo) => nowMs - minutesAgo * 60_000;
  const fixtureSource = 'Synthetic demo — no real systems';

  const configuration = parseDashboardConfiguration({
    version: 1,
    title: 'Miradita Wall Kiosk',
    columns: 3,
    visualDensity: 'standard',
    appearance: { background: 'midnight', accent: 'teal' },
    screenPaging: true,
    cards: [
      { id: 'demo-hosts', type: 'hosts', title: 'Homelab Nodes', size: 'medium', binding: { source: 'demo:beszel' } },
      { id: 'demo-queue', type: 'statistics', title: 'Queue Statistics', size: 'small', binding: { source: 'demo:queue' } },
      { id: 'demo-capacity', type: 'gauges', title: 'Cluster Capacity', size: 'small', binding: { source: 'demo:capacity' } },
      { id: 'demo-health', type: 'health', title: 'Service Health', size: 'medium', binding: { source: 'demo:health' } },
      { id: 'demo-series', type: 'timeSeries', title: 'Throughput History', size: 'medium', binding: { source: 'demo:series' } },
      { id: 'demo-workers', type: 'list', title: 'Active Workers', size: 'small', binding: { source: 'demo:workers' } },
    ],
    sections: [
      { id: 'fleet', title: 'Fleet & Compute', cardIDs: ['demo-hosts', 'demo-queue', 'demo-capacity', 'demo-health'] },
      { id: 'operations', title: 'Operations & Trends', cardIDs: ['demo-series', 'demo-workers'] },
    ],
  });

  const snapshots = [
    parseWidgetSnapshot({
      config: { id: 'demo-hosts', title: 'Homelab Nodes', family: 'metrics', source: fixtureSource, provenance: 'fixture', staleAfter: 180 },
      sampledAt: t(0),
      value: {
        family: 'metrics',
        items: [
          {
            id: 'synthetichost001',
            name: 'DEMO Server',
            status: 'up',
            sampledAt: t(0),
            cpu: 28.4,
            memory: 46.2,
            disk: 37.1,
            temperatureC: 49.0,
            bytesPerSecond: 614_400,
            uptimeSeconds: 345_600,
            loadAverage: [0.98, 0.84, 0.72],
            history: [22, 24, 21, 26, 31, 29, 27, 28.4].map((cpu, idx) => ({
              date: t(7 - idx),
              cpu,
              memory: 45 + idx * 0.2,
            })),
          },
          {
            id: 'synthetichost002',
            name: 'DEMO Workstation',
            status: 'up',
            sampledAt: t(0),
            cpu: 41.8,
            memory: 58.6,
            disk: 54.7,
            temperatureC: 55.5,
            bytesPerSecond: 1_248_000,
            uptimeSeconds: 172_800,
            loadAverage: [1.42, 1.28, 1.15],
            history: [35, 38, 44, 49, 43, 40, 42, 41.8].map((cpu, idx) => ({
              date: t(7 - idx),
              cpu,
              memory: 57 + idx * 0.25,
            })),
          },
        ],
      },
    }),
    parseWidgetSnapshot({
      config: { id: 'demo-queue', title: 'Queue Statistics', family: 'statistics', source: fixtureSource, provenance: 'fixture', staleAfter: 180 },
      sampledAt: t(0),
      value: {
        family: 'statistics',
        items: [
          { id: 'pending', label: 'Pending', value: 12, unit: 'jobs' },
          { id: 'claimed', label: 'Claimed', value: 3, unit: 'jobs' },
          { id: 'blocked', label: 'Blocked', value: 0, unit: 'jobs' },
          { id: 'completed', label: 'Completed', value: 248, unit: 'jobs' },
        ],
      },
    }),
    parseWidgetSnapshot({
      config: { id: 'demo-capacity', title: 'Cluster Capacity', family: 'gauges', source: fixtureSource, provenance: 'fixture', staleAfter: 180 },
      sampledAt: t(0),
      value: {
        family: 'gauges',
        items: [
          { id: 'disk', title: 'NVMe Pool', value: 42, unit: '%', minimum: 0, maximum: 100 },
          { id: 'memory', title: 'Cluster RAM', value: 63, unit: '%', minimum: 0, maximum: 100 },
          { id: 'thermal', title: 'Rack Intake', value: 24.5, unit: '°C', minimum: 10, maximum: 45 },
        ],
      },
    }),
    parseWidgetSnapshot({
      config: { id: 'demo-health', title: 'Service Health', family: 'health', source: fixtureSource, provenance: 'fixture', staleAfter: 180 },
      sampledAt: t(0),
      value: {
        family: 'health',
        items: [
          { id: 'gateway', title: 'Edge Gateway', detail: 'Synthetic check OK · 14 ms', state: 'healthy' },
          { id: 'storage', title: 'ZFS Array', detail: 'Scrub clean · 0 errors', state: 'healthy' },
          { id: 'backup', title: 'Offsite Sync', detail: 'Queued for nightly window', state: 'warning' },
          { id: 'dns', title: 'Local Resolver', detail: 'Synthetic check OK · 2 ms', state: 'healthy' },
        ],
      },
    }),
    parseWidgetSnapshot({
      config: { id: 'demo-series', title: 'Throughput History', family: 'timeSeries', source: fixtureSource, provenance: 'fixture', staleAfter: 180 },
      sampledAt: t(0),
      value: {
        family: 'timeSeries',
        items: [
          {
            id: 'throughput',
            title: 'Jobs / min',
            unit: 'jobs/m',
            points: [
              { date: t(9), value: 8, segment: 0 },
              { date: t(8), value: 12, segment: 0 },
              { date: t(7), value: 10, segment: 0 },
              { date: t(6), value: 18, segment: 0 },
              { date: t(5), value: 16, segment: 0 },
              { date: t(3), value: 21, segment: 1 },
              { date: t(2), value: 19, segment: 1 },
              { date: t(1), value: 24, segment: 1 },
              { date: t(0), value: 22, segment: 1 },
            ],
          },
        ],
      },
    }),
    parseWidgetSnapshot({
      config: { id: 'demo-workers', title: 'Active Workers', family: 'list', source: fixtureSource, provenance: 'fixture', staleAfter: 180 },
      sampledAt: t(0),
      value: {
        family: 'list',
        items: [
          { id: 'worker-a', title: 'Example Worker A', detail: 'Synthetic media transcode', state: 'Processing' },
          { id: 'worker-b', title: 'Example Worker B', detail: 'Awaiting next scheduled batch', state: 'Ready' },
          { id: 'worker-c', title: 'Example Worker C', detail: 'Snapshot verification complete', state: 'Idle' },
        ],
      },
    }),
  ];

  return {
    payloadType: /** @type {const} */ ('demo'),
    configuration,
    snapshots,
    provenance: /** @type {const} */ ('fixture'),
    sampledAtMs: nowMs,
    sourceIsStale: false,
    staleAfter: 180,
    byteLength: 0,
  };
}
