// @ts-check
/**
 * Miradita Web Kiosk — Host Outage Log.
 *
 * A source reports only whether a host is down now. This DOM-free module remembers when this
 * display saw each host go down and come back, so a wall can say since when, and can still
 * mention an outage that ended while nobody was looking.
 *
 * Honesty rules:
 * - Times are the source's measurement times. An undated host is listed without one.
 * - "since" needs a recent sample that was up; otherwise the outage began "before" the first
 *   sample that was down. A recovery is dated "by" the first sample that was up again.
 * - Only an `up` sample is a recovery. Pausing a host or removing it ends its outage silently.
 */

import {
  FUTURE_CLOCK_SKEW_SECONDS,
  MAX_ID_LENGTH,
  MAX_RECORD_PAGE_HOSTS,
  MAX_TITLE_LENGTH,
  sanitizeText,
  utf8ByteLength,
} from './contracts.mjs';
import { identifiedHosts } from './host-history.mjs';

export const OUTAGE_STORAGE_KEY = 'miradita.webkiosk.outages.v1';
export const MAX_OUTAGE_BYTES = 262_144;
/** How long a finished outage stays on the wall. */
export const RECOVERY_VISIBLE_MS = 3_600_000;
export const MAX_RECOVERIES = 8;
const MIN_WATCH_GAP_MS = 300_000;
const MAX_NAMED_DOWN = 3;
const MAX_NAMED_RECOVERED = 2;

/** @typedef {{ name: string, sinceMs: number, before: boolean }} Outage */
/** @typedef {Outage & { endMs: number }} Recovery */

export class HostOutageLog {
  /**
   * @param {{ getItem(key: string): string | null, setItem(key: string, value: string): void, removeItem(key: string): void } | null | undefined} storage
   */
  constructor(storage) {
    this.storage = storage ?? null;
    this.source = '';
    /** Open outages by host key. @type {Map<string, Outage>} */
    this.open = new Map();
    /** Newest first. @type {Recovery[]} */
    this.recoveries = [];
    /** Latest measurement per host, in memory only. @type {Map<string, { status: string, dateMs: number }>} */
    this.latest = new Map();
    this.load();
  }

  /**
   * Compares a freshly received document with the previous one, then attaches the outages to it.
   * @param {any} document
   * @param {{ source: string, nowMs: number, pollIntervalMs: number }} context
   */
  record(document, context) {
    this.useSource(context.source);
    const newestMs = context.nowMs + FUTURE_CLOCK_SKEW_SECONDS * 1000;
    const watchGapMs = Math.max(MIN_WATCH_GAP_MS, context.pollIntervalMs * 3);
    let changed = false;

    // Dates ahead of a corrected clock would otherwise outrank every real sample.
    for (const [key, sample] of this.latest) if (sample.dateMs > newestMs) this.latest.delete(key);
    for (const [key, outage] of this.open) if (outage.sinceMs > newestMs) changed = this.open.delete(key);
    const kept = this.recoveries.filter(({ endMs }) => endMs <= newestMs && context.nowMs - endMs < RECOVERY_VISIBLE_MS);
    changed ||= kept.length !== this.recoveries.length;
    this.recoveries = kept;

    const present = new Set();
    for (const { key, host, snapshot } of identifiedHosts(document)) {
      present.add(key);
      const dateMs = host.sampledAtMs ?? snapshot.sampledAtMs;
      if (dateMs === null || dateMs > newestMs) continue;
      const previous = this.latest.get(key);
      if (previous && dateMs <= previous.dateMs) continue;
      this.latest.set(key, { status: host.status, dateMs });

      const outage = this.open.get(key);
      if (host.status === 'down' && !outage) {
        const watched = previous?.status === 'up' && dateMs - previous.dateMs <= watchGapMs;
        this.open.set(key, { name: host.name, sinceMs: dateMs, before: !watched });
        changed = true;
      } else if (host.status === 'up' && outage && dateMs > outage.sinceMs) {
        this.open.delete(key);
        if (context.nowMs - dateMs < RECOVERY_VISIBLE_MS) this.recoveries.unshift({ ...outage, name: host.name, endMs: dateMs });
        changed = true;
      } else if (host.status === 'paused' && outage) {
        this.open.delete(key);
        changed = true;
      }
    }
    for (const key of this.latest.keys()) if (!present.has(key)) this.latest.delete(key);
    for (const key of this.open.keys()) if (!present.has(key)) changed = this.open.delete(key);
    this.recoveries.length = Math.min(this.recoveries.length, MAX_RECOVERIES);

    this.attach(document, context);
    // Written only when an outage starts or ends, so a healthy fleet never touches flash storage.
    if (changed) this.save();
  }

  /**
   * Sets `document.outages`, and `outage` on each host that is down and on its health row.
   * @param {any} document
   * @param {{ source: string }} context
   */
  attach(document, context) {
    this.useSource(context.source);
    const keyByHost = new Map(identifiedHosts(document).map(({ key, host }) => [host, key]));
    /** @type {Map<string, { name: string, outage: Outage | null }>} */
    const down = new Map();
    for (const snapshot of document.snapshots) {
      if (snapshot.value.family !== 'metrics') continue;
      for (const host of snapshot.value.items) {
        host.outage = host.status === 'down' ? this.open.get(keyByHost.get(host) ?? '') ?? null : null;
        // A configured board may show one host on several cards.
        if (host.status === 'down') down.set(JSON.stringify([host.id, host.name]), { name: host.name, outage: host.outage });
      }
    }
    if (document.payloadType === 'eink-snapshot') {
      const health = document.snapshots.find((/** @type {any} */ snapshot) => snapshot.id === 'eink-health');
      for (const item of health?.value.items ?? []) item.outage = down.get(JSON.stringify([item.id, item.title]))?.outage ?? null;
    }
    document.outages = {
      down: [...down.values()].sort((a, b) => (b.outage?.sinceMs ?? 0) - (a.outage?.sinceMs ?? 0)),
      recoveries: [...this.recoveries],
    };
  }

  clear() {
    this.open.clear();
    this.latest.clear();
    this.recoveries = [];
    try {
      this.storage?.removeItem(OUTAGE_STORAGE_KEY);
    } catch {
      // Storage may be blocked; the in-memory log is gone either way.
    }
  }

  /** Outages belong to one source; another source's hosts may reuse the same ids. */
  useSource(/** @type {string} */ source) {
    if (source === this.source) return;
    this.clear();
    this.source = source;
  }

  save() {
    try {
      const text = JSON.stringify({
        version: 1,
        source: this.source,
        open: [...this.open].map(([key, o]) => [key, o.name, o.sinceMs, o.before]),
        recoveries: this.recoveries.map((r) => [r.name, r.sinceMs, r.before, r.endMs]),
      });
      if (utf8ByteLength(text) <= MAX_OUTAGE_BYTES) this.storage?.setItem(OUTAGE_STORAGE_KEY, text);
      // Yesterday's outages must not come back on reload as if they were current.
      else this.storage?.removeItem(OUTAGE_STORAGE_KEY);
    } catch {
      // Full or blocked storage costs only the log across a reload.
    }
  }

  /** Restores the saved log, dropping anything that is not exactly what `save` writes. */
  load() {
    try {
      const text = this.storage?.getItem(OUTAGE_STORAGE_KEY);
      if (!text || utf8ByteLength(text) > MAX_OUTAGE_BYTES) return;
      const saved = JSON.parse(text);
      if (saved?.version !== 1 || typeof saved.source !== 'string') return;
      const open = new Map();
      for (const [key, name, sinceMs, before] of saved.open.slice(0, MAX_RECORD_PAGE_HOSTS)) {
        if (typeof key !== 'string' || key.length > MAX_ID_LENGTH * 4) return;
        open.set(key, savedOutage(name, sinceMs, before));
      }
      const recoveries = saved.recoveries.slice(0, MAX_RECOVERIES).map((/** @type {unknown[]} */ [name, sinceMs, before, endMs]) => {
        if (typeof endMs !== 'number' || !Number.isFinite(endMs)) throw new TypeError('Invalid recovery.');
        return { ...savedOutage(name, sinceMs, before), endMs };
      });
      this.source = saved.source;
      this.open = open;
      this.recoveries = recoveries;
    } catch {
      // A corrupt log is discarded; watching starts over.
    }
  }
}

/** @returns {Outage} */
function savedOutage(/** @type {unknown} */ name, /** @type {unknown} */ sinceMs, /** @type {unknown} */ before) {
  if (typeof name !== 'string' || typeof sinceMs !== 'number' || !Number.isFinite(sinceMs) || typeof before !== 'boolean') {
    throw new TypeError('Invalid outage.');
  }
  return { name: sanitizeText(name, MAX_TITLE_LENGTH, { fallback: 'Host' }), sinceMs, before };
}

/** Local time of day, with the date when it was not today. */
function formatMoment(/** @type {number} */ atMs, /** @type {number} */ nowMs) {
  const at = new Date(atMs);
  const time = at.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
  if (at.toDateString() === new Date(nowMs).toDateString()) return time;
  return `${at.toLocaleDateString([], { month: 'short', day: 'numeric' })} ${time}`;
}

/**
 * `since 14:02`, or `since before 14:02` when nobody saw it start.
 * @param {Outage} outage
 * @param {number} nowMs
 */
export function formatOutageStart(outage, nowMs) {
  return `since ${outage.before ? 'before ' : ''}${formatMoment(outage.sinceMs, nowMs)}`;
}

/**
 * The strip shown above every page, or null when no host is down or recently recovered.
 * @param {{ down: Array<{ name: string, outage: Outage | null }>, recoveries: Recovery[] } | undefined} outages
 * @param {{ nowMs: number, current: boolean }} context `current` is false when the data on screen is old.
 * @returns {{ severity: 'critical' | 'healthy', heading: string, detail: string } | null}
 */
export function summarizeOutages(outages, { nowMs, current }) {
  if (!outages) return null;
  const { down } = outages;
  const recovered = outages.recoveries
    .filter(({ endMs }) => nowMs - endMs < RECOVERY_VISIBLE_MS)
    .slice(0, MAX_NAMED_RECOVERED)
    .map((r) => `${r.name} up again by ${formatMoment(r.endMs, nowMs)}, down ${formatOutageStart(r, nowMs)}`);
  if (down.length === 0 && recovered.length === 0) return null;

  const named = down.slice(0, MAX_NAMED_DOWN).map(({ name, outage }) => (outage ? `${name} ${formatOutageStart(outage, nowMs)}` : name));
  if (down.length > named.length) named.push(`${down.length - named.length} more`);
  const heading = down.length > 0
    ? `✕ ${down.length} ${down.length === 1 ? 'computer' : 'computers'} down${current ? '' : ' when last seen'}`
    : '● Recovered';
  return { severity: down.length > 0 ? 'critical' : 'healthy', heading, detail: [...named, ...recovered].join(' · ') };
}
