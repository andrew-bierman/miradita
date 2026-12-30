// @ts-check
/**
 * Miradita Web Kiosk — Source Sync Engine.
 *
 * DOM-free owner of every request the kiosk makes. A wall display runs unattended
 * for months, so the engine:
 * - runs at most one request at a time and schedules the next one only when it settles
 * - retries a brief outage within seconds, then backs off with jitter so a wall of
 *   displays does not stampede a source that is recovering
 * - honors `Retry-After`, and does not hammer a source that rejected its credentials
 * - revalidates with `If-None-Match`, so an unchanged payload costs a bodiless 304
 * - stops polling while the page is hidden and catches up as soon as it is shown
 *
 * Security invariants:
 * - Requests never carry ambient credentials and never follow redirects.
 * - The bearer token is read per request and never stored, logged or reported.
 */

import { MAX_SNAPSHOT_BYTES, validateEndpointUrl } from './contracts.mjs';

export const FETCH_TIMEOUT_MS = 15_000;
export const RETRY_BASE_MS = 2_000;
export const MIN_RETRY_CEILING_MS = 60_000;
export const MAX_RETRY_AFTER_MS = 3_600_000;
const MAX_ETAG_LENGTH = 512;

/** @typedef {'auth' | 'http' | 'timeout' | 'network' | 'payload' | 'config'} SyncFailureKind */

export class SyncError extends Error {
  /**
   * @param {SyncFailureKind} kind
   * @param {string} message
   * @param {number | null} [retryAfterMs]
   */
  constructor(kind, message, retryAfterMs = null) {
    super(message);
    this.name = 'SyncError';
    this.kind = kind;
    this.retryAfterMs = retryAfterMs;
  }
}

/**
 * Parses a `Retry-After` header (delta-seconds or HTTP-date), capped at one hour so a
 * bad header cannot silence a display for days.
 * @param {string | null | undefined} value
 * @param {number} nowMs
 * @returns {number | null}
 */
export function parseRetryAfterMs(value, nowMs) {
  const text = value?.trim();
  if (!text) return null;
  if (/^\d+$/.test(text)) return Math.min(MAX_RETRY_AFTER_MS, Number(text) * 1000);
  // Only HTTP-dates remain; Date.parse alone would also accept junk such as "-5".
  if (!/^[A-Za-z]{3,9},? /.test(text)) return null;
  const at = Date.parse(text);
  if (!Number.isFinite(at)) return null;
  return Math.min(MAX_RETRY_AFTER_MS, Math.max(0, at - nowMs));
}

/**
 * Delay before the next attempt after `failures` consecutive failures.
 *
 * Doubles from two seconds up to the poll interval (at least a minute), and draws from
 * the upper half of each step so displays that failed together retry apart.
 *
 * @param {{ failures: number, pollIntervalMs: number, kind?: SyncFailureKind, retryAfterMs?: number | null, random?: () => number }} input
 * @returns {number}
 */
export function computeRetryDelayMs({ failures, pollIntervalMs, kind = 'network', retryAfterMs = null, random = Math.random }) {
  const ceiling = Math.max(MIN_RETRY_CEILING_MS, pollIntervalMs);
  // Repeating a rejected credential or an invalid URL quickly cannot help and can trip a lockout.
  const step = kind === 'auth' || kind === 'config'
    ? ceiling
    : Math.min(ceiling, RETRY_BASE_MS * 2 ** Math.min(30, Math.max(0, failures - 1)));
  const jittered = Math.round(step / 2 + (step / 2) * random());
  return Math.max(jittered, retryAfterMs ?? 0);
}

/**
 * Reads a Fetch Response body with a strict UTF-8 byte ceiling so oversized
 * responses are aborted before parsing.
 *
 * @param {Response} response
 * @param {number} maxBytes
 * @returns {Promise<string>}
 */
export async function readBoundedResponseText(response, maxBytes = MAX_SNAPSHOT_BYTES) {
  const declared = Number(response.headers.get('content-length') ?? 0);
  if (Number.isFinite(declared) && declared > maxBytes) {
    throw new SyncError('payload', `Response exceeds ${maxBytes} byte safety limit.`);
  }
  if (!response.body || typeof response.body.getReader !== 'function') {
    const text = await response.text();
    if (new TextEncoder().encode(text).byteLength > maxBytes) {
      throw new SyncError('payload', `Response exceeds ${maxBytes} byte safety limit.`);
    }
    return text;
  }

  const reader = response.body.getReader();
  const chunks = [];
  let total = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      total += value.byteLength;
      if (total > maxBytes) {
        await reader.cancel();
        throw new SyncError('payload', `Response exceeds ${maxBytes} byte safety limit.`);
      }
      chunks.push(value);
    }
  } finally {
    reader.releaseLock();
  }

  const combined = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    combined.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return new TextDecoder('utf-8', { fatal: true }).decode(combined);
}

/**
 * @typedef {object} SyncEngineOptions
 * @property {() => { url: string, pollIntervalMs: number, pollable: boolean }} getTarget
 *   Current source. `pollable: false` (demo mode) blocks scheduled requests but not `refresh()`.
 * @property {() => string} [getBearerToken]
 * @property {() => void} [onStart]
 * @property {(text: string, meta: { url: string, nowMs: number }) => void} onPayload
 *   Must throw when the payload is unusable; the engine then treats the attempt as failed.
 * @property {(meta: { nowMs: number }) => void} onUnchanged
 * @property {(failure: { message: string, kind: SyncFailureKind, failures: number, nowMs: number, retryAtMs: number }) => void} onFailure
 * @property {typeof fetch} [fetchImpl]
 * @property {() => number} [now]
 * @property {() => number} [random]
 * @property {(fn: () => void, ms: number) => any} [setTimer]
 * @property {(id: any) => void} [clearTimer]
 * @property {number} [timeoutMs]
 */

/** @param {SyncEngineOptions} options */
export function createSyncEngine(options) {
  const { getTarget, onPayload, onUnchanged, onFailure } = options;
  const getBearerToken = options.getBearerToken ?? (() => '');
  const onStart = options.onStart ?? (() => {});
  // Wrapped because browsers reject `fetch` and timers called with a foreign `this`.
  const fetchImpl = options.fetchImpl ?? ((...args) => globalThis.fetch(...args));
  const now = options.now ?? (() => Date.now());
  const random = options.random ?? Math.random;
  const setTimer = options.setTimer ?? ((fn, ms) => globalThis.setTimeout(fn, ms));
  const clearTimer = options.clearTimer ?? ((id) => globalThis.clearTimeout(id));
  const timeoutMs = options.timeoutMs ?? FETCH_TIMEOUT_MS;

  /** @type {{ abort: AbortController, timedOut: boolean } | null} */
  let active = null;
  let timer = /** @type {any} */ (null);
  let dueAtMs = /** @type {number | null} */ (null);
  let failures = 0;
  let visible = true;
  /** The validator belongs to the payload on screen, for exactly this URL and token. */
  let validator = /** @type {{ url: string, token: string, etag: string } | null} */ (null);

  function clearSchedule() {
    if (timer !== null) clearTimer(timer);
    timer = null;
    dueAtMs = null;
  }

  function arm() {
    if (timer !== null) clearTimer(timer);
    timer = null;
    if (dueAtMs === null || !visible) return;
    timer = setTimer(() => {
      timer = null;
      dueAtMs = null;
      if (getTarget().pollable) void refresh();
    }, Math.max(0, dueAtMs - now()));
  }

  /** @param {number} delayMs */
  function schedule(delayMs) {
    dueAtMs = now() + delayMs;
    arm();
    return dueAtMs;
  }

  /**
   * @param {string} url
   * @param {AbortSignal} signal
   * @returns {Promise<{ unchanged: true } | { unchanged: false, text: string, etag: string | null, token: string }>}
   */
  async function request(url, signal) {
    const token = getBearerToken();
    /** @type {Record<string, string>} */
    const headers = { Accept: 'application/json' };
    if (token) headers.Authorization = `Bearer ${token}`;
    const known = validator && validator.url === url && validator.token === token ? validator.etag : null;
    if (known) headers['If-None-Match'] = known;

    const response = await fetchImpl(url, {
      method: 'GET',
      headers,
      cache: 'no-store',
      credentials: 'omit',
      redirect: 'error',
      signal,
    });
    if (response.status === 304 && known) return { unchanged: true };
    if (!response.ok) {
      const retryAfterMs = parseRetryAfterMs(response.headers.get('retry-after'), now());
      // Release the connection; an unread body can hold it open.
      void response.body?.cancel().catch(() => {});
      if (response.status === 401 || response.status === 403) {
        throw new SyncError('auth', `Authentication required (HTTP ${response.status}).`, retryAfterMs);
      }
      throw new SyncError('http', `Endpoint returned HTTP ${response.status}.`, retryAfterMs);
    }
    const etag = response.headers.get('etag');
    const text = await readBoundedResponseText(response, MAX_SNAPSHOT_BYTES);
    return { unchanged: false, text, etag: etag && etag.length <= MAX_ETAG_LENGTH ? etag : null, token };
  }

  /** Requests the source now, superseding any request in flight. */
  async function refresh() {
    const target = getTarget();
    if (!target.url) return;
    clearSchedule();
    active?.abort.abort();
    const attempt = { abort: new AbortController(), timedOut: false };
    active = attempt;
    const timeoutId = setTimer(() => {
      attempt.timedOut = true;
      attempt.abort.abort();
    }, timeoutMs);

    /** @type {SyncError | null} */
    let failure = null;
    try {
      onStart();
      let url;
      try {
        url = validateEndpointUrl(target.url);
      } catch (err) {
        throw new SyncError('config', err instanceof Error ? err.message : 'Invalid endpoint URL.');
      }
      const result = await request(url, attempt.abort.signal);
      if (active !== attempt) return;
      if (result.unchanged) {
        onUnchanged({ nowMs: now() });
      } else {
        // Cleared first: a payload that throws must not be revalidated into a 304 later.
        validator = null;
        try {
          onPayload(result.text, { url, nowMs: now() });
        } catch (err) {
          throw new SyncError('payload', err instanceof Error ? err.message : 'Unusable payload.');
        }
        if (result.etag) validator = { url, token: result.token, etag: result.etag };
      }
    } catch (err) {
      if (active !== attempt) return;
      if (attempt.timedOut) failure = new SyncError('timeout', 'Request timed out.');
      else if (err instanceof SyncError) failure = err;
      else failure = new SyncError('network', err instanceof Error && err.message ? err.message : 'Unable to reach endpoint.');
    } finally {
      clearTimer(timeoutId);
      if (active === attempt) active = null;
    }

    const { pollIntervalMs } = getTarget();
    if (!failure) {
      failures = 0;
      schedule(pollIntervalMs);
      return;
    }
    failures += 1;
    const retryAtMs = schedule(
      computeRetryDelayMs({ failures, pollIntervalMs, kind: failure.kind, retryAfterMs: failure.retryAfterMs, random }),
    );
    onFailure({ message: failure.message, kind: failure.kind, failures, nowMs: now(), retryAtMs });
  }

  return {
    refresh,

    /** Drops the request in flight, the schedule and everything learned about the source. */
    reset() {
      const pending = active;
      active = null;
      pending?.abort.abort();
      clearSchedule();
      failures = 0;
      validator = null;
    },

    /**
     * Pauses scheduled requests while hidden. Timers keep their due time, so a display
     * that was hidden past it requests immediately when shown.
     * @param {boolean} nextVisible
     */
    setVisible(nextVisible) {
      visible = nextVisible;
      arm();
    },

    /** The network came back: retry now instead of waiting out a backoff earned offline. */
    networkRestored() {
      if (!getTarget().pollable) return;
      failures = 0;
      void refresh();
    },
  };
}
