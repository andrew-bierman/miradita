// @ts-check
import { createHash } from 'node:crypto';
import { HubError } from './beszel.mjs';

/** Beszel agents report once a minute, so a shorter interval would only repeat the same samples. */
export const REFRESH_INTERVAL_MS = 15_000;
export const RETRY_BASE_MS = 5_000;
export const RETRY_MAX_MS = 60_000;
/** A rejected account needs a person. Retrying quickly could lock it out. */
export const AUTH_RETRY_MS = 300_000;
/** How long the last good reading outlives the hub. It is marked stale long before this. */
export const KEEP_LAST_GOOD_MS = 3_600_000;

export const STALE_AFTER_SECONDS = 180;
const FUTURE_SKEW_SECONDS = 60;
/** Firmware limits, from targets/esp32-eink/src: larger payloads are rejected whole. */
export const COMPACT_MAX_BYTES = 4_096;
export const COMPACT_MAX_HOSTS = 32;
const COMPACT_NAME_BYTES = 31;
/** Kiosk limit, from targets/web-kiosk/src/contracts.mjs. */
export const RECORD_PAGE_MAX_HOSTS = 500;

/**
 * @typedef {{ id: string, name: string, status: string, updatedMs: number | null, cpu: number | null, memory: number | null, disk: number | null, temperature: number | null }} Host
 * @typedef {{ hosts: Host[], synthetic: boolean, sampledAtMs: number | null }} Fleet
 * @typedef {{ body: string, etag: string }} Rendered
 */

export class FleetUnavailable extends Error {
  name = 'FleetUnavailable';

  /** @param {number} retryAfterSeconds */
  constructor(retryAfterSeconds) {
    super('No current reading from the hub.');
    this.retryAfterSeconds = retryAfterSeconds;
  }
}

/**
 * Shares one hub request between every display, and keeps the last good reading through an outage.
 * Nothing is requested while no display is asking.
 *
 * @param {{ listSystems: () => Promise<{ records: any[], synthetic: boolean }>, now?: () => number, onState?: (state: 'ok' | 'failing', message: string) => void }} options
 */
export function createFleetSource({ listSystems, now = Date.now, onState = () => {} }) {
  /** @type {{ fleet: Fleet, fetchedAt: number } | null} */
  let last = null;
  /** @type {Promise<void> | null} */
  let inFlight = null;
  let failures = 0;
  let nextAttemptAt = 0;
  let reported = '';

  const report = (/** @type {'ok' | 'failing'} */ state, /** @type {string} */ message) => {
    if (reported === state + message) return;
    reported = state + message;
    onState(state, message);
  };

  async function refresh() {
    try {
      const { records, synthetic } = await listSystems();
      last = { fleet: projectFleet(records, synthetic, now()), fetchedAt: now() };
      failures = 0;
      nextAttemptAt = now() + REFRESH_INTERVAL_MS;
      report('ok', 'Hub is answering.');
    } catch (error) {
      failures += 1;
      const rejected = error instanceof HubError && error.kind === 'auth';
      // The account may have been revoked, so it no longer entitles anyone to its last reading.
      if (rejected) last = null;
      nextAttemptAt = now() + (rejected ? AUTH_RETRY_MS : Math.min(RETRY_MAX_MS, RETRY_BASE_MS * 2 ** Math.min(failures - 1, 10)));
      report('failing', error instanceof HubError ? error.message : 'Unexpected refresh failure.');
    }
  }

  return {
    /** @returns {Promise<Fleet>} */
    async read() {
      if (now() >= nextAttemptAt) {
        inFlight ??= refresh().finally(() => { inFlight = null; });
      }
      if (inFlight) await inFlight;
      if (last && now() - last.fetchedAt <= KEEP_LAST_GOOD_MS) return last.fleet;
      last = null;
      throw new FleetUnavailable(Math.max(1, Math.ceil((nextAttemptAt - now()) / 1000)));
    },
    /** @returns {'starting' | 'ok' | 'degraded'} */
    get state() {
      if (failures > 0) return 'degraded';
      return last ? 'ok' : 'starting';
    },
  };
}

/**
 * Keeps only what displays draw. Hub records also hold addresses, ports and user ids.
 * @param {any[]} records
 * @param {boolean} synthetic
 * @param {number} nowMs
 * @returns {Fleet}
 */
export function projectFleet(records, synthetic, nowMs) {
  const hosts = records.map((record) => {
    const info = record.info ?? {};
    return {
      id: record.id,
      name: cleanText(record.name) || record.id,
      status: ['up', 'down', 'paused', 'pending'].includes(record.status) ? record.status : 'unknown',
      updatedMs: parseTime(record.updated),
      cpu: reading(info.cpu, 0),
      memory: reading(info.mp, 0),
      disk: reading(info.dp, 0),
      temperature: reading(info.dt),
    };
  });
  const times = hosts.map((host) => host.updatedMs).filter((time) => time !== null);
  // An empty fleet was measured when the hub said so. Hosts without a time have no known age.
  const sampledAtMs = times.length > 0 ? times.reduce((a, b) => Math.max(a, b)) : hosts.length === 0 ? nowMs : null;
  return { hosts, synthetic, sampledAtMs };
}

/** @param {Fleet} fleet @param {number} nowMs */
export function isStale(fleet, nowMs) {
  if (fleet.sampledAtMs === null) return true;
  const age = (nowMs - fleet.sampledAtMs) / 1000;
  return age > STALE_AFTER_SECONDS || age < -FUTURE_SKEW_SECONDS;
}

/** Down first, then hot, then warm, then busiest. Thresholds match the e-ink panel's. @param {Host} host */
function urgency(host) {
  const peak = Math.max(host.cpu ?? 0, host.memory ?? 0, host.disk ?? 0);
  const temperature = host.temperature ?? 0;
  let level = 0;
  if (host.status === 'down') level = 3;
  else if (host.status !== 'up') level = -1;
  else if (peak >= 90 || temperature >= 80) level = 2;
  else if (peak >= 75 || temperature >= 70) level = 1;
  return { level, peak };
}

/** @param {Host[]} hosts */
function mostUrgentFirst(hosts) {
  return hosts
    .map((host) => ({ host, ...urgency(host) }))
    .sort((a, b) => b.level - a.level || b.peak - a.peak)
    .map(({ host }) => host);
}

/**
 * `/v1/eink-snapshot`. The firmware refuses the whole payload over 4 KiB or when any status is not
 * up/down, and shows only the first hosts. So the most urgent come first, whatever does not fit is
 * left out, and `omitted` counts it.
 *
 * @param {Fleet} fleet
 * @param {boolean} stale
 */
export function compactSnapshot(fleet, stale) {
  const provenance = fleet.synthetic ? 'synthetic' : 'live';
  const envelope = {
    v: 1,
    provenance,
    synthetic: fleet.synthetic,
    scenario: provenance,
    ts: isoTime(fleet.sampledAtMs) ?? '',
    stale,
    staleAfter: STALE_AFTER_SECONDS,
  };
  /** @type {any[]} */
  const hosts = [];
  let bytes = Buffer.byteLength(JSON.stringify({ ...envelope, omitted: fleet.hosts.length, hosts }));
  for (const host of mostUrgentFirst(fleet.hosts.filter(({ status }) => status === 'up' || status === 'down'))) {
    if (hosts.length === COMPACT_MAX_HOSTS) break;
    const entry = {
      id: host.id,
      name: truncateUtf8(host.name, COMPACT_NAME_BYTES),
      status: host.status,
      cpu: host.cpu,
      mem: host.memory,
      disk: host.disk,
      temp: host.temperature,
      updated: isoTime(host.updatedMs) ?? '',
    };
    bytes += Buffer.byteLength(JSON.stringify(entry)) + 1;
    if (bytes > COMPACT_MAX_BYTES) break;
    hosts.push(entry);
  }
  return { ...envelope, omitted: fleet.hosts.length - hosts.length, hosts };
}

/**
 * `/v1/systems`, in the Beszel record-page shape the web kiosk reads.
 * @param {Fleet} fleet
 * @param {boolean} stale
 */
export function systemsPage(fleet, stale) {
  const total = fleet.hosts.length;
  // Hub order, unless that would cut off a host that needs attention.
  const hosts = total > RECORD_PAGE_MAX_HOSTS ? mostUrgentFirst(fleet.hosts).slice(0, RECORD_PAGE_MAX_HOSTS) : fleet.hosts;
  return {
    page: 1,
    perPage: RECORD_PAGE_MAX_HOSTS,
    totalItems: total,
    totalPages: Math.ceil(total / RECORD_PAGE_MAX_HOSTS),
    provenance: fleet.synthetic ? 'synthetic' : 'live',
    synthetic: fleet.synthetic,
    sampledAt: isoTime(fleet.sampledAtMs),
    stale,
    staleAfter: STALE_AFTER_SECONDS,
    items: hosts.map((host) => ({
      id: host.id,
      name: host.name,
      status: host.status,
      updated: isoTime(host.updatedMs),
      info: { cpu: host.cpu, mp: host.memory, dp: host.disk, dt: host.temperature },
    })),
  };
}

/**
 * Serializes a view once per reading, so many displays share one body and one validator.
 * @param {(fleet: Fleet, stale: boolean) => unknown} view
 */
export function createRenderer(view) {
  /** @type {WeakMap<Fleet, Map<boolean, Rendered>>} */
  const cache = new WeakMap();
  return (/** @type {Fleet} */ fleet, /** @type {number} */ nowMs) => {
    const stale = isStale(fleet, nowMs);
    let byStale = cache.get(fleet);
    if (!byStale) cache.set(fleet, byStale = new Map());
    let rendered = byStale.get(stale);
    if (!rendered) {
      const body = JSON.stringify(view(fleet, stale));
      rendered = { body, etag: `"${createHash('sha256').update(body).digest('base64url')}"` };
      byStale.set(stale, rendered);
    }
    return rendered;
  };
}

/** One decimal, or null when missing: an unavailable reading is never zero. @param {unknown} value */
function reading(value, minimum = -Infinity) {
  return typeof value === 'number' && Number.isFinite(value) && value >= minimum ? Math.round(value * 10) / 10 : null;
}

/** PocketBase writes `2026-12-30 10:00:00.123Z`. @param {unknown} value */
function parseTime(value) {
  if (typeof value !== 'string') return null;
  const time = Date.parse(value.replace(' ', 'T'));
  return Number.isNaN(time) ? null : time;
}

/** @param {number | null} ms */
function isoTime(ms) {
  return ms === null ? null : new Date(ms).toISOString();
}

/** The firmware does not decode \uXXXX escapes, so drop what JSON would escape that way. @param {unknown} value */
function cleanText(value) {
  return typeof value === 'string' ? value.toWellFormed().replace(/[\p{Cc}\p{Cf}\s]+/gu, ' ').trim() : '';
}

/** @param {string} text @param {number} maxBytes */
function truncateUtf8(text, maxBytes) {
  let result = '';
  let bytes = 0;
  for (const character of text) {
    bytes += Buffer.byteLength(character);
    if (bytes > maxBytes) break;
    result += character;
  }
  return result;
}
