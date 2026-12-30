// @ts-check
/**
 * Miradita Web Kiosk — Host Trend Recorder.
 *
 * `/v1/eink-snapshot` and Beszel system records report only the current sample, so a wall
 * reading them could never show a trend. This DOM-free module keeps the samples this display
 * has already received and turns them into a bounded, gap-aware history per host.
 *
 * Honesty rules:
 * - Only samples with a source measurement time are recorded, at that time. Nothing is
 *   dated by arrival, interpolated, or carried forward from a source that stopped sampling.
 * - Missing values and missed intervals split the line, like Sources/DashboardCore/MetricSeries.swift.
 * - History a source supplies itself always wins over what was recorded here.
 */

import { FUTURE_CLOCK_SKEW_SECONDS, MAX_HISTORY_POINTS, MAX_ID_LENGTH, utf8ByteLength } from './contracts.mjs';

export const HISTORY_STORAGE_KEY = 'miradita.webkiosk.history.v1';
export const HISTORY_BUCKET_MS = 60_000;
/** Full histories for this many hosts still fit `MAX_HISTORY_BYTES`. */
export const MAX_RECORDED_HOSTS = 64;
export const MAX_HISTORY_BYTES = 262_144;
const SAVE_INTERVAL_MS = 60_000;

/** @typedef {{ dateMs: number, cpu: number | null, memory: number | null }} HostSample */
/** @typedef {{ samples: HostSample[], gapMs: number }} HostTrend */

/**
 * Longest spacing that still counts as continuous.
 *
 * One sample is kept per minute, so neighbors sit up to a bucket plus one poll apart. A source
 * that samples more slowly than that is recognized by its median spacing once three gaps are
 * known; until then its samples stay unconnected rather than bridging a possible outage.
 *
 * @param {Array<{ dateMs: number }>} samples Oldest first.
 * @param {number | null} pollIntervalMs `null` for supplied history, whose interval is unknown.
 * @returns {number}
 */
export function historyGapMs(samples, pollIntervalMs) {
  const spacings = samples.slice(1).map((sample, i) => sample.dateMs - samples[i].dateMs).sort((a, b) => a - b);
  const median = spacings.length >= 3 ? spacings[Math.floor((spacings.length - 1) / 2)] * 1.5 : null;
  if (pollIntervalMs === null) return median ?? Infinity;
  return Math.max(HISTORY_BUCKET_MS + pollIntervalMs * 1.5, median ?? 0);
}

/**
 * The trend to draw for a host: its source's own history, else what this display recorded.
 * @param {{ history: HostSample[], trend?: HostTrend | null }} host
 * @returns {HostTrend | null}
 */
export function hostTrend(host) {
  if (host.history.length < 2) return host.trend ?? null;
  const samples = [...host.history].sort((a, b) => a.dateMs - b.dateMs);
  return { samples, gapMs: historyGapMs(samples, null) };
}

/**
 * One metric of a trend as sparkline points, with a new segment after every gap or missing value.
 * @param {HostTrend} trend
 * @param {'cpu' | 'memory'} metric
 * @returns {Array<{ dateMs: number, value: number, segment: number }>}
 */
export function trendPoints(trend, metric) {
  const points = [];
  let segment = 0;
  let previousMs = /** @type {number | null} */ (null);
  for (const sample of trend.samples) {
    if (previousMs !== null && sample.dateMs - previousMs > trend.gapMs) segment += 1;
    previousMs = sample.dateMs;
    const value = sample[metric];
    if (value === null) segment += 1;
    else points.push({ dateMs: sample.dateMs, value, segment });
  }
  return points;
}

/** @param {unknown} value */
const isReading = (value) => value === null || (typeof value === 'number' && Number.isFinite(value));
const round1 = (/** @type {number | null} */ value) => (value === null ? null : Math.round(value * 10) / 10);

/**
 * Hosts of a document with their storage key; hosts sharing a key are left out rather than mixed.
 * A compact snapshot is one fleet split over several cards, so its hosts keep their history when
 * the fleet grows and they move to another card.
 */
export function identifiedHosts(/** @type {any} */ document) {
  const found = [];
  const counts = new Map();
  for (const snapshot of document.snapshots) {
    if (snapshot.value.family !== 'metrics') continue;
    const scope = document.payloadType === 'eink-snapshot' ? 'eink-hosts' : snapshot.id;
    for (const host of snapshot.value.items) {
      const key = JSON.stringify([scope, host.id]);
      counts.set(key, (counts.get(key) ?? 0) + 1);
      found.push({ key, host, snapshot });
    }
  }
  return found.filter(({ key }) => counts.get(key) === 1);
}

export class HostHistoryRecorder {
  /**
   * @param {{ getItem(key: string): string | null, setItem(key: string, value: string): void, removeItem(key: string): void } | null | undefined} storage
   */
  constructor(storage) {
    this.storage = storage ?? null;
    this.source = '';
    /** @type {Map<string, HostSample[]>} */
    this.series = new Map();
    this.savedAtMs = -Infinity;
    this.load();
  }

  /**
   * Records the samples in a freshly received document, then attaches trends to it.
   * @param {any} document
   * @param {{ source: string, nowMs: number, pollIntervalMs: number }} context
   */
  record(document, context) {
    this.useSource(context.source);
    const newestMs = context.nowMs + FUTURE_CLOCK_SKEW_SECONDS * 1000;
    const oldestMs = context.nowMs - MAX_HISTORY_POINTS * Math.max(HISTORY_BUCKET_MS, context.pollIntervalMs);
    for (const [key, samples] of this.series) {
      const kept = samples.filter((sample) => sample.dateMs >= oldestMs && sample.dateMs <= newestMs);
      if (kept.length > 0) this.series.set(key, kept);
      else this.series.delete(key);
    }

    for (const { key, host, snapshot } of identifiedHosts(document)) {
      const dateMs = host.sampledAtMs ?? snapshot.sampledAtMs;
      if (host.history.length >= 2 || dateMs === null || dateMs < oldestMs || dateMs > newestMs) continue;
      let samples = this.series.get(key);
      if (!samples) {
        if (this.series.size >= MAX_RECORDED_HOSTS) continue;
        samples = [];
        this.series.set(key, samples);
      }
      const last = samples.at(-1);
      if (last && dateMs <= last.dateMs) continue;
      // The latest sample stands for its minute, so the line always ends at the current reading.
      if (last && Math.floor(last.dateMs / HISTORY_BUCKET_MS) === Math.floor(dateMs / HISTORY_BUCKET_MS)) samples.pop();
      samples.push({ dateMs, cpu: round1(host.cpu), memory: round1(host.memory) });
      if (samples.length > MAX_HISTORY_POINTS) samples.shift();
    }

    this.attach(document, context);
    // At most once a minute: this can be tens of kilobytes on a display with flash storage.
    if (Math.abs(context.nowMs - this.savedAtMs) >= SAVE_INTERVAL_MS) this.save(context.nowMs);
  }

  /**
   * Sets `host.trend` on hosts whose source supplies no history of its own.
   * @param {any} document
   * @param {{ source: string, pollIntervalMs: number }} context
   */
  attach(document, context) {
    this.useSource(context.source);
    for (const { key, host } of identifiedHosts(document)) {
      if (host.history.length >= 2) continue;
      const samples = [...(this.series.get(key) ?? [])];
      host.trend = samples.length >= 2 ? { samples, gapMs: historyGapMs(samples, context.pollIntervalMs) } : null;
    }
  }

  clear() {
    this.series.clear();
    this.savedAtMs = -Infinity;
    try {
      this.storage?.removeItem(HISTORY_STORAGE_KEY);
    } catch {
      // Storage may be blocked; the in-memory history is gone either way.
    }
  }

  /** History belongs to one source; another source's hosts may reuse the same ids. */
  useSource(/** @type {string} */ source) {
    if (source === this.source) return;
    this.clear();
    this.source = source;
  }

  save(/** @type {number} */ nowMs) {
    this.savedAtMs = nowMs;
    try {
      const text = JSON.stringify({
        version: 1,
        source: this.source,
        hosts: [...this.series].map(([key, samples]) => [key, samples.map((s) => [s.dateMs, s.cpu, s.memory])]),
      });
      if (utf8ByteLength(text) <= MAX_HISTORY_BYTES) this.storage?.setItem(HISTORY_STORAGE_KEY, text);
    } catch {
      // Full or blocked storage costs only the history across a reload.
    }
  }

  /** Restores saved history, dropping anything that is not exactly what `save` writes. */
  load() {
    try {
      const text = this.storage?.getItem(HISTORY_STORAGE_KEY);
      if (!text || utf8ByteLength(text) > MAX_HISTORY_BYTES) return;
      const saved = JSON.parse(text);
      if (saved?.version !== 1 || typeof saved.source !== 'string' || !Array.isArray(saved.hosts)) return;
      const series = new Map();
      for (const [key, rows] of saved.hosts.slice(0, MAX_RECORDED_HOSTS)) {
        if (typeof key !== 'string' || key.length > MAX_ID_LENGTH * 4 || !Array.isArray(rows)) return;
        const samples = [];
        for (const [dateMs, cpu, memory] of rows.slice(-MAX_HISTORY_POINTS)) {
          const inOrder = Number.isFinite(dateMs) && dateMs > (samples.at(-1)?.dateMs ?? 0);
          if (!inOrder || !isReading(cpu) || !isReading(memory)) return;
          samples.push({ dateMs, cpu, memory });
        }
        if (samples.length > 0) series.set(key, samples);
      }
      this.source = saved.source;
      this.series = series;
    } catch {
      // Corrupt history is discarded; recording starts over.
    }
  }
}
