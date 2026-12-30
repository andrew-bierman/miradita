// @ts-check
/**
 * Miradita Web Kiosk — Deterministic Kiosk State Engine.
 *
 * Pure, DOM-free module powering:
 * - Deterministic auto-page cycling with wrap-around & manual override pause
 * - Bounded Lissajous OLED burn-in pixel shift offsets
 * - Scheduled same-day and overnight idle dimming with wake-on-input
 * - Bounded localStorage offline cache with corruption resilience & staleness evaluation
 * - 2D spatial keyboard & TV-remote / D-pad navigation
 * - Demo mode fallback with explicit fixture provenance
 */

import {
  DEFAULT_STALE_AFTER_SECONDS,
  FUTURE_CLOCK_SKEW_SECONDS,
  createDemoKioskDocument,
  createEmptyKioskDocument,
  parseKioskPayload,
  utf8ByteLength,
} from './contracts.mjs';

export const KIOSK_THEMES = Object.freeze(/** @type {const} */ (['oled', 'dark', 'light']));

export const MIN_CYCLE_INTERVAL_SECONDS = 5;
export const MAX_CYCLE_INTERVAL_SECONDS = 3_600;
export const DEFAULT_CYCLE_INTERVAL_SECONDS = 20;

export const MIN_POLL_INTERVAL_SECONDS = 5;
export const MAX_POLL_INTERVAL_SECONDS = 3_600;
export const DEFAULT_POLL_INTERVAL_SECONDS = 30;

export const MAX_PIXEL_SHIFT_PX = 24;
export const DEFAULT_PIXEL_SHIFT_PX = 6;
export const MIN_PIXEL_SHIFT_PERIOD_SECONDS = 10;
export const MAX_PIXEL_SHIFT_PERIOD_SECONDS = 3_600;
export const DEFAULT_PIXEL_SHIFT_PERIOD_SECONDS = 180;

export const MIN_DIMMED_OPACITY = 0.15;
export const MAX_DIMMED_OPACITY = 1.0;
export const DEFAULT_DIMMED_OPACITY = 0.35;
export const DEFAULT_WAKE_OVERRIDE_SECONDS = 60;

export const MAX_CACHE_BYTES = 393_216; // 384 KiB safe browser localStorage cap
export const CACHE_STORAGE_KEY = 'miradita.webkiosk.cache.v1';
export const SETTINGS_STORAGE_KEY = 'miradita.webkiosk.settings.v1';

/**
 * Clamps a finite number into [min, max], returning fallback for non-finite inputs.
 * @param {unknown} value
 * @param {number} min
 * @param {number} max
 * @param {number} fallback
 * @returns {number}
 */
export function clampNumber(value, min, max, fallback) {
  if (typeof value !== 'number' || !Number.isFinite(value)) return fallback;
  return Math.min(max, Math.max(min, value));
}

/**
 * Normalizes and clamps kiosk runtime settings.
 * @param {Record<string, any>} [raw]
 */
export function normalizeKioskSettings(raw = {}) {
  const theme = KIOSK_THEMES.includes(raw.theme) ? raw.theme : 'oled';
  const autoCycle = raw.autoCycle !== false;
  const pageCycleIntervalSeconds = Math.round(
    clampNumber(raw.pageCycleIntervalSeconds, MIN_CYCLE_INTERVAL_SECONDS, MAX_CYCLE_INTERVAL_SECONDS, DEFAULT_CYCLE_INTERVAL_SECONDS),
  );
  const pollIntervalSeconds = Math.round(
    clampNumber(raw.pollIntervalSeconds, MIN_POLL_INTERVAL_SECONDS, MAX_POLL_INTERVAL_SECONDS, DEFAULT_POLL_INTERVAL_SECONDS),
  );
  const pixelShiftEnabled = raw.pixelShiftEnabled !== false;
  const pixelShiftMaxOffsetPx = Math.round(
    clampNumber(raw.pixelShiftMaxOffsetPx, 0, MAX_PIXEL_SHIFT_PX, DEFAULT_PIXEL_SHIFT_PX),
  );
  const pixelShiftPeriodSeconds = Math.round(
    clampNumber(raw.pixelShiftPeriodSeconds, MIN_PIXEL_SHIFT_PERIOD_SECONDS, MAX_PIXEL_SHIFT_PERIOD_SECONDS, DEFAULT_PIXEL_SHIFT_PERIOD_SECONDS),
  );
  const maxCardsPerPage = Math.round(clampNumber(raw.maxCardsPerPage, 1, 32, 6));
  const wakeOverrideSeconds = Math.round(clampNumber(raw.wakeOverrideSeconds, 5, 3_600, DEFAULT_WAKE_OVERRIDE_SECONDS));

  const rawDim = raw.dimSchedule && typeof raw.dimSchedule === 'object' ? raw.dimSchedule : {};
  const dimSchedule = {
    enabled: rawDim.enabled === true,
    startHour: Math.round(clampNumber(rawDim.startHour, 0, 23, 23)),
    startMinute: Math.round(clampNumber(rawDim.startMinute, 0, 59, 0)),
    endHour: Math.round(clampNumber(rawDim.endHour, 0, 23, 6)),
    endMinute: Math.round(clampNumber(rawDim.endMinute, 0, 59, 0)),
    dimmedOpacity: Number(clampNumber(rawDim.dimmedOpacity, MIN_DIMMED_OPACITY, MAX_DIMMED_OPACITY, DEFAULT_DIMMED_OPACITY).toFixed(2)),
  };

  return {
    theme,
    autoCycle,
    pageCycleIntervalSeconds,
    pollIntervalSeconds,
    pixelShiftEnabled,
    pixelShiftMaxOffsetPx,
    pixelShiftPeriodSeconds,
    maxCardsPerPage,
    wakeOverrideSeconds,
    dimSchedule,
  };
}

/**
 * Computes a deterministic OLED burn-in pixel shift offset `{ x, y }` using
 * a smooth Lissajous harmonic path bounded strictly to `[-maxOffsetPx, +maxOffsetPx]`.
 *
 * Uses coprime/irrational frequency ratio (1 : 0.73) so pixels visit the full
 * safe shift box evenly over time without repeating on a tight line.
 *
 * @param {number} timestampMs
 * @param {{ enabled?: boolean, maxOffsetPx?: number, periodSeconds?: number }} [options]
 * @returns {{ x: number, y: number }}
 */
export function computePixelShiftOffset(timestampMs, options = {}) {
  const enabled = options.enabled !== false;
  const maxOffsetPx = Math.round(clampNumber(options.maxOffsetPx, 0, MAX_PIXEL_SHIFT_PX, DEFAULT_PIXEL_SHIFT_PX));
  if (!enabled || maxOffsetPx === 0 || !Number.isFinite(timestampMs)) {
    return { x: 0, y: 0 };
  }
  const periodSeconds = clampNumber(
    options.periodSeconds,
    MIN_PIXEL_SHIFT_PERIOD_SECONDS,
    MAX_PIXEL_SHIFT_PERIOD_SECONDS,
    DEFAULT_PIXEL_SHIFT_PERIOD_SECONDS,
  );
  const seconds = timestampMs / 1000;
  const phase = (2 * Math.PI * seconds) / periodSeconds;
  const rawX = Math.sin(phase) * maxOffsetPx;
  const rawY = Math.cos(phase * 0.73) * maxOffsetPx;

  // Quantize to 0.5px increments to avoid subpixel text shimmer while staying smooth
  const quantize = (/** @type {number} */ v) => {
    const snapped = Math.round(v * 2) / 2;
    const clamped = Math.min(maxOffsetPx, Math.max(-maxOffsetPx, snapped));
    return Object.is(clamped, -0) ? 0 : clamped;
  };
  return { x: quantize(rawX), y: quantize(rawY) };
}

/**
 * Checks whether a local wall-clock time falls inside a configured dim schedule.
 * Supports both same-day windows (e.g., 13:00 -> 15:00) and overnight windows
 * (e.g., 23:00 -> 06:00). Equal start and end times disable dimming cleanly.
 *
 * @param {number} localHour
 * @param {number} localMinute
 * @param {{ enabled: boolean, startHour: number, startMinute: number, endHour: number, endMinute: number }} schedule
 * @returns {boolean}
 */
export function isWithinDimSchedule(localHour, localMinute, schedule) {
  if (!schedule || !schedule.enabled) return false;
  const nowMinutes = clampNumber(localHour, 0, 23, 0) * 60 + clampNumber(localMinute, 0, 59, 0);
  const startMinutes = clampNumber(schedule.startHour, 0, 23, 23) * 60 + clampNumber(schedule.startMinute, 0, 59, 0);
  const endMinutes = clampNumber(schedule.endHour, 0, 23, 6) * 60 + clampNumber(schedule.endMinute, 0, 59, 0);
  if (startMinutes === endMinutes) return false;
  if (startMinutes < endMinutes) {
    return nowMinutes >= startMinutes && nowMinutes < endMinutes;
  }
  // Overnight wrap-around (e.g. 23:00 to 06:00)
  return nowMinutes >= startMinutes || nowMinutes < endMinutes;
}

/**
 * Computes effective display opacity accounting for dim schedule and user wake override.
 *
 * @param {number} nowMs
 * @param {Date} localDate
 * @param {{ enabled: boolean, startHour: number, startMinute: number, endHour: number, endMinute: number, dimmedOpacity: number }} schedule
 * @param {number} wakeUntilMs
 * @returns {{ dimmed: boolean, opacity: number }}
 */
export function computeEffectiveDimState(nowMs, localDate, schedule, wakeUntilMs = 0) {
  if (!schedule?.enabled) return { dimmed: false, opacity: 1 };
  if (Number.isFinite(wakeUntilMs) && nowMs < wakeUntilMs) {
    return { dimmed: false, opacity: 1 };
  }
  const dimmed = isWithinDimSchedule(localDate.getHours(), localDate.getMinutes(), schedule);
  const opacity = dimmed
    ? clampNumber(schedule.dimmedOpacity, MIN_DIMMED_OPACITY, MAX_DIMMED_OPACITY, DEFAULT_DIMMED_OPACITY)
    : 1;
  return { dimmed, opacity };
}

/**
 * Builds ordered kiosk pages from a validated DashboardConfiguration.
 * Uses orderedSections as natural page boundaries, and chunks oversized sections
 * by maxCardsPerPage so every page fits cleanly on a 10-foot wall screen.
 *
 * @param {{ orderedSections: Array<{ id: string, title: string, cardIDs: string[] }>, cards: Array<any>, title: string }} configuration
 * @param {number} [maxCardsPerPage]
 */
export function buildKioskPages(configuration, maxCardsPerPage = 6) {
  const limit = Math.max(1, Math.round(maxCardsPerPage || 6));
  const cardById = new Map(configuration.cards.map((card) => [card.id, card]));
  const pages = [];

  for (const section of configuration.orderedSections) {
    const sectionCards = section.cardIDs
      .map((id) => cardById.get(id))
      .filter((card) => card !== undefined);
    if (sectionCards.length === 0) continue;

    if (sectionCards.length <= limit) {
      pages.push({
        id: section.id,
        sectionId: section.id,
        title: section.title,
        cards: sectionCards,
      });
    } else {
      const chunkCount = Math.ceil(sectionCards.length / limit);
      for (let i = 0; i < chunkCount; i += 1) {
        pages.push({
          id: `${section.id}#${i + 1}`,
          sectionId: section.id,
          title: `${section.title} (${i + 1}/${chunkCount})`,
          cards: sectionCards.slice(i * limit, (i + 1) * limit),
        });
      }
    }
  }

  if (pages.length === 0) {
    pages.push({
      id: 'empty',
      sectionId: 'dashboard',
      title: configuration.title || 'Miradita',
      cards: [],
    });
  }

  return pages;
}

/**
 * Deterministic page index calculation for auto-cycling with wrap-around.
 *
 * @param {{
 *   pageCount: number,
 *   basePageIndex: number,
 *   cycleAnchorMs: number,
 *   nowMs: number,
 *   intervalSeconds: number,
 *   autoCycle: boolean,
 *   paused: boolean
 * }} params
 * @returns {{ pageIndex: number, progress: number, secondsRemaining: number }}
 */
export function computeActivePageState(params) {
  const pageCount = Math.max(1, Math.trunc(params.pageCount || 1));
  const normalizedBase = ((Math.trunc(params.basePageIndex || 0) % pageCount) + pageCount) % pageCount;

  if (pageCount <= 1 || !params.autoCycle || params.paused) {
    return { pageIndex: normalizedBase, progress: 0, secondsRemaining: 0 };
  }

  const intervalMs = clampNumber(
    params.intervalSeconds,
    MIN_CYCLE_INTERVAL_SECONDS,
    MAX_CYCLE_INTERVAL_SECONDS,
    DEFAULT_CYCLE_INTERVAL_SECONDS,
  ) * 1000;

  const elapsedMs = Math.max(0, (params.nowMs || 0) - (params.cycleAnchorMs || 0));
  const steps = Math.floor(elapsedMs / intervalMs);
  const pageIndex = (normalizedBase + steps) % pageCount;
  const withinStepMs = elapsedMs % intervalMs;
  const progress = withinStepMs / intervalMs;
  const secondsRemaining = Math.max(0, Math.ceil((intervalMs - withinStepMs) / 1000));

  return { pageIndex, progress, secondsRemaining };
}

/**
 * Evaluates holistic freshness / staleness / offline status for the kiosk chrome.
 * Strictly separates source measurement time (`sampledAtMs`) from local cache write
 * time (`cachedAtMs`), mirroring Miradita's Swift `WidgetSnapshot.isStale(at:)`.
 *
 * @param {{
 *   nowMs: number,
 *   sampledAtMs: number | null,
 *   cachedAtMs?: number | null,
 *   staleAfterSeconds?: number,
 *   isOnline?: boolean,
 *   fromCache?: boolean,
 *   sourceIsStale?: boolean,
 *   isDemo?: boolean,
 *   synthetic?: boolean,
 *   awaiting?: boolean,
 *   lastError?: string | null
 * }} input
 */
export function evaluateFreshness(input) {
  const nowMs = input.nowMs;
  const staleAfter = clampNumber(input.staleAfterSeconds, 0, 86_400, DEFAULT_STALE_AFTER_SECONDS);
  const isOnline = input.isOnline !== false;
  const fromCache = input.fromCache === true;
  const ageSeconds = input.sampledAtMs !== null && Number.isFinite(input.sampledAtMs)
    ? Math.round((nowMs - input.sampledAtMs) / 1000)
    : null;
  const cacheAgeSeconds = input.cachedAtMs !== null && input.cachedAtMs !== undefined && Number.isFinite(input.cachedAtMs)
    ? Math.max(0, Math.round((nowMs - input.cachedAtMs) / 1000))
    : null;

  const sampleIsStale =
    input.sourceIsStale === true ||
    ageSeconds === null ||
    ageSeconds < -FUTURE_CLOCK_SKEW_SECONDS ||
    ageSeconds >= staleAfter;

  if (input.isDemo) {
    return {
      status: /** @type {const} */ ('demo'),
      isStale: false,
      ageSeconds: ageSeconds ?? 0,
      cacheAgeSeconds,
      label: 'DEMO MODE',
      detail: 'Synthetic showcase data — no live systems connected',
    };
  }

  if (!isOnline && !fromCache && ageSeconds === null) {
    return {
      status: /** @type {const} */ ('error'),
      isStale: true,
      ageSeconds: null,
      cacheAgeSeconds,
      label: 'OFFLINE',
      detail: 'Network offline · no cached snapshot',
    };
  }

  if (!isOnline || fromCache) {
    const status = sampleIsStale ? /** @type {const} */ ('offline-stale') : /** @type {const} */ ('offline-cached');
    const detailParts = [];
    if (!isOnline) detailParts.push('Network offline');
    else if (input.lastError) detailParts.push(input.lastError);
    else detailParts.push('Showing cached snapshot');
    if (ageSeconds !== null) detailParts.push(`sampled ${formatCompactAge(ageSeconds)}`);
    if (cacheAgeSeconds !== null) detailParts.push(`cached ${formatCompactAge(cacheAgeSeconds)}`);
    return {
      status,
      isStale: sampleIsStale,
      ageSeconds,
      cacheAgeSeconds,
      label: sampleIsStale ? 'OFFLINE · STALE CACHE' : 'OFFLINE · CACHED',
      detail: detailParts.join(' · '),
    };
  }

  if (input.awaiting && !input.lastError) {
    return {
      status: /** @type {const} */ ('stale'),
      isStale: true,
      ageSeconds: null,
      cacheAgeSeconds,
      label: 'CONNECTING',
      detail: 'Waiting for the first response',
    };
  }

  if (input.lastError && ageSeconds === null) {
    return {
      status: /** @type {const} */ ('error'),
      isStale: true,
      ageSeconds: null,
      cacheAgeSeconds,
      label: 'UNAVAILABLE',
      detail: input.lastError,
    };
  }

  if (sampleIsStale) {
    const detail = ageSeconds === null
      ? 'No measurement timestamp reported'
      : ageSeconds < -FUTURE_CLOCK_SKEW_SECONDS
        ? 'Source clock is ahead by more than 60s'
        : `Last sample ${formatCompactAge(ageSeconds)} (limit ${staleAfter}s)`;
    return {
      status: /** @type {const} */ ('stale'),
      isStale: true,
      ageSeconds,
      cacheAgeSeconds,
      label: input.lastError ? 'STALE · RETRYING' : 'STALE',
      detail: input.lastError ? `${input.lastError} · ${detail}` : detail,
    };
  }

  return {
    status: /** @type {const} */ ('fresh'),
    isStale: false,
    ageSeconds,
    cacheAgeSeconds,
    label: input.synthetic ? 'SYNTHETIC' : 'LIVE',
    detail: ageSeconds !== null ? `Updated ${formatCompactAge(ageSeconds)}` : 'Live connection',
  };
}

/**
 * Formats an age in seconds as concise wall-display text (`just now`, `42s ago`, `6m ago`, `2h ago`).
 * @param {number} ageSeconds
 * @returns {string}
 */
export function formatCompactAge(ageSeconds) {
  if (!Number.isFinite(ageSeconds)) return 'unknown';
  if (ageSeconds < -FUTURE_CLOCK_SKEW_SECONDS) return 'clock skew';
  const clamped = Math.max(0, Math.round(ageSeconds));
  if (clamped < 5) return 'just now';
  if (clamped < 60) return `${clamped}s ago`;
  if (clamped < 3600) return `${Math.floor(clamped / 60)}m ago`;
  if (clamped < 86400) return `${Math.floor(clamped / 3600)}h ago`;
  return `${Math.floor(clamped / 86400)}d ago`;
}

/**
 * Bounded, resilient Storage-backed offline cache (works with browser localStorage
 * or any Storage-compatible in-memory stub in Node tests).
 */
export class KioskCacheStore {
  /**
   * @param {{ getItem(key: string): string | null, setItem(key: string, value: string): void, removeItem(key: string): void } | null | undefined} storage
   * @param {{ cacheKey?: string, settingsKey?: string, maxBytes?: number }} [options]
   */
  constructor(storage, options = {}) {
    this.storage = storage ?? null;
    this.cacheKey = options.cacheKey ?? CACHE_STORAGE_KEY;
    this.settingsKey = options.settingsKey ?? SETTINGS_STORAGE_KEY;
    this.maxBytes = options.maxBytes ?? MAX_CACHE_BYTES;
  }

  /**
   * Saves a raw wire payload + source metadata under strict byte budget.
   * Never stores credentials or authorization headers.
   *
   * @param {{ rawPayload: unknown, sourceUrl: string, cachedAtMs: number }} entry
   * @returns {{ ok: boolean, reason?: string, byteLength?: number }}
   */
  saveSnapshot(entry) {
    if (!this.storage) return { ok: false, reason: 'storage-unavailable' };
    try {
      const envelope = JSON.stringify({
        version: 1,
        cachedAtMs: entry.cachedAtMs,
        sourceUrl: entry.sourceUrl,
        rawPayload: entry.rawPayload,
      });
      const byteLength = utf8ByteLength(envelope);
      if (byteLength > this.maxBytes) {
        return { ok: false, reason: 'exceeds-cache-budget', byteLength };
      }
      this.storage.setItem(this.cacheKey, envelope);
      return { ok: true, byteLength };
    } catch (err) {
      return { ok: false, reason: err instanceof Error ? err.message : 'storage-write-failed' };
    }
  }

  /**
   * Loads and re-validates the cached snapshot envelope through parseKioskPayload().
   * Automatically ignores corrupted or schema-invalid cache data without throwing.
   *
   * @returns {{ document: ReturnType<typeof parseKioskPayload>, cachedAtMs: number, sourceUrl: string } | null}
   */
  loadSnapshot() {
    if (!this.storage) return null;
    try {
      const raw = this.storage.getItem(this.cacheKey);
      if (!raw || utf8ByteLength(raw) > this.maxBytes) return null;
      const parsed = JSON.parse(raw);
      if (!parsed || parsed.version !== 1 || typeof parsed.cachedAtMs !== 'number' || !Number.isFinite(parsed.cachedAtMs)) {
        return null;
      }
      const document = parseKioskPayload(parsed.rawPayload);
      return {
        document,
        cachedAtMs: parsed.cachedAtMs,
        sourceUrl: typeof parsed.sourceUrl === 'string' ? parsed.sourceUrl : '',
      };
    } catch {
      return null;
    }
  }

  clearSnapshot() {
    try {
      this.storage?.removeItem(this.cacheKey);
    } catch {
      // Ignore storage errors on cleanup
    }
  }

  /**
   * Persists non-secret kiosk display settings (never passwords or tokens).
   * @param {Record<string, unknown>} settings
   * @returns {boolean}
   */
  saveSettings(settings) {
    if (!this.storage) return false;
    try {
      const sanitized = {
        ...normalizeKioskSettings(settings),
        endpointUrl: typeof settings.endpointUrl === 'string' ? settings.endpointUrl : '',
      };
      const serialized = JSON.stringify({ version: 1, settings: sanitized });
      if (utf8ByteLength(serialized) > 16_384) return false;
      this.storage.setItem(this.settingsKey, serialized);
      return true;
    } catch {
      return false;
    }
  }

  /**
   * Loads persisted non-secret settings if valid.
   * @returns {(ReturnType<typeof normalizeKioskSettings> & { endpointUrl: string }) | null}
   */
  loadSettings() {
    if (!this.storage) return null;
    try {
      const raw = this.storage.getItem(this.settingsKey);
      if (!raw || utf8ByteLength(raw) > 16_384) return null;
      const parsed = JSON.parse(raw);
      if (!parsed || parsed.version !== 1 || !parsed.settings || typeof parsed.settings !== 'object') return null;
      return {
        ...normalizeKioskSettings(parsed.settings),
        endpointUrl: typeof parsed.settings.endpointUrl === 'string' ? parsed.settings.endpointUrl : '',
      };
    } catch {
      return null;
    }
  }
}

/**
 * Pure keyboard & TV-remote / D-pad navigation reducer.
 *
 * Supports:
 * - Standard arrows (`ArrowLeft`, `ArrowRight`, `ArrowUp`, `ArrowDown`)
 * - Fire TV / Android TV / CEC remote keys (`Select`, `GoBack`, `ChannelUp`, `ChannelDown`,
 *   `MediaPlayPause`, `MediaPlay`, `MediaPause`, `PageUp`, `PageDown`, `ColorF0Red`)
 * - Kiosk hotkeys (`p` pause, `r` refresh, `t` theme, `f` fullscreen, `s` settings, `d` demo, `1`..`9` jump page)
 *
 * @param {{
 *   pageIndex: number,
 *   pageCount: number,
 *   cardCount: number,
 *   columns: number,
 *   focusedCardIndex: number | null,
 *   expandedCardIndex: number | null,
 *   settingsOpen: boolean,
 *   paused: boolean,
 *   theme: 'oled' | 'dark' | 'light'
 * }} state
 * @param {{ key: string, altKey?: boolean, ctrlKey?: boolean, metaKey?: boolean }} event
 */
export function resolveNavigationAction(state, event) {
  if (!event || typeof event.key !== 'string' || event.ctrlKey || event.metaKey || event.altKey) {
    return { handled: false, type: /** @type {const} */ ('noop') };
  }

  const key = event.key;
  const pageCount = Math.max(1, state.pageCount);
  const cardCount = Math.max(0, state.cardCount);
  const cols = Math.max(1, Math.min(4, state.columns || 1));

  // Settings drawer takes Back/Escape priority
  if (state.settingsOpen) {
    if (key === 'Escape' || key === 'GoBack' || key === 'BrowserBack') {
      return { handled: true, type: /** @type {const} */ ('close-settings') };
    }
    return { handled: false, type: /** @type {const} */ ('noop') };
  }

  // Page switching keys (TV ChannelUp/Down, PageUp/Down)
  if (key === 'PageDown' || key === 'ChannelUp' || key === ']') {
    const nextPage = (state.pageIndex + 1) % pageCount;
    return { handled: true, type: /** @type {const} */ ('set-page'), pageIndex: nextPage, focusedCardIndex: null };
  }
  if (key === 'PageUp' || key === 'ChannelDown' || key === '[') {
    const prevPage = (state.pageIndex - 1 + pageCount) % pageCount;
    return { handled: true, type: /** @type {const} */ ('set-page'), pageIndex: prevPage, focusedCardIndex: null };
  }

  // Numeric direct page jump (1..9)
  if (/^[1-9]$/.test(key)) {
    const target = Number(key) - 1;
    if (target < pageCount) {
      return { handled: true, type: /** @type {const} */ ('set-page'), pageIndex: target, focusedCardIndex: null };
    }
    return { handled: true, type: /** @type {const} */ ('wake') };
  }

  // Playback / cycle controls
  if (key === 'p' || key === 'P' || key === 'MediaPlayPause') {
    return { handled: true, type: /** @type {const} */ ('toggle-pause') };
  }
  if (key === 'MediaPause') {
    return { handled: true, type: /** @type {const} */ ('set-pause'), paused: true };
  }
  if (key === 'MediaPlay') {
    return { handled: true, type: /** @type {const} */ ('set-pause'), paused: false };
  }

  // Kiosk actions
  if (key === 'r' || key === 'R' || key === 'ColorF0Red') {
    return { handled: true, type: /** @type {const} */ ('refresh') };
  }
  if (key === 't' || key === 'T') {
    const nextTheme = KIOSK_THEMES[(KIOSK_THEMES.indexOf(state.theme) + 1) % KIOSK_THEMES.length];
    return { handled: true, type: /** @type {const} */ ('set-theme'), theme: nextTheme };
  }
  if (key === 'f' || key === 'F') {
    return { handled: true, type: /** @type {const} */ ('toggle-fullscreen') };
  }
  if (key === 's' || key === 'S') {
    return { handled: true, type: /** @type {const} */ ('open-settings') };
  }
  if (key === 'd' || key === 'D') {
    return { handled: true, type: /** @type {const} */ ('toggle-demo') };
  }

  // Back / Escape closes expanded card or clears card focus
  if (key === 'Escape' || key === 'GoBack' || key === 'BrowserBack' || key === 'Backspace') {
    if (state.expandedCardIndex !== null) {
      return { handled: true, type: /** @type {const} */ ('collapse-card') };
    }
    if (state.focusedCardIndex !== null) {
      return { handled: true, type: /** @type {const} */ ('focus-card'), focusedCardIndex: null };
    }
    return { handled: true, type: /** @type {const} */ ('wake') };
  }

  // Select / Enter / Space expands focused card (or toggles pause when no card is focused)
  if (key === 'Enter' || key === 'Select' || key === ' ') {
    if (state.focusedCardIndex !== null && state.focusedCardIndex < cardCount) {
      const nextExpanded = state.expandedCardIndex === state.focusedCardIndex ? null : state.focusedCardIndex;
      return { handled: true, type: /** @type {const} */ ('expand-card'), expandedCardIndex: nextExpanded };
    }
    if (key === ' ') {
      return { handled: true, type: /** @type {const} */ ('toggle-pause') };
    }
    if (cardCount > 0) {
      return { handled: true, type: /** @type {const} */ ('focus-card'), focusedCardIndex: 0 };
    }
    return { handled: true, type: /** @type {const} */ ('wake') };
  }

  // 2D spatial D-pad / Arrow navigation
  if (key === 'ArrowRight') {
    if (state.focusedCardIndex === null) {
      if (pageCount > 1) {
        return { handled: true, type: /** @type {const} */ ('set-page'), pageIndex: (state.pageIndex + 1) % pageCount, focusedCardIndex: null };
      }
      if (cardCount > 0) {
        return { handled: true, type: /** @type {const} */ ('focus-card'), focusedCardIndex: 0 };
      }
      return { handled: true, type: /** @type {const} */ ('wake') };
    }
    const atRowEnd = (state.focusedCardIndex % cols) === cols - 1 || state.focusedCardIndex === cardCount - 1;
    if (atRowEnd && pageCount > 1) {
      return { handled: true, type: /** @type {const} */ ('set-page'), pageIndex: (state.pageIndex + 1) % pageCount, focusedCardIndex: 0 };
    }
    const nextIdx = Math.min(cardCount - 1, state.focusedCardIndex + 1);
    return { handled: true, type: /** @type {const} */ ('focus-card'), focusedCardIndex: nextIdx };
  }

  if (key === 'ArrowLeft') {
    if (state.focusedCardIndex === null) {
      if (pageCount > 1) {
        return { handled: true, type: /** @type {const} */ ('set-page'), pageIndex: (state.pageIndex - 1 + pageCount) % pageCount, focusedCardIndex: null };
      }
      if (cardCount > 0) {
        return { handled: true, type: /** @type {const} */ ('focus-card'), focusedCardIndex: cardCount - 1 };
      }
      return { handled: true, type: /** @type {const} */ ('wake') };
    }
    const atRowStart = (state.focusedCardIndex % cols) === 0;
    if (atRowStart && pageCount > 1) {
      return { handled: true, type: /** @type {const} */ ('set-page'), pageIndex: (state.pageIndex - 1 + pageCount) % pageCount, focusedCardIndex: 0 };
    }
    const prevIdx = Math.max(0, state.focusedCardIndex - 1);
    return { handled: true, type: /** @type {const} */ ('focus-card'), focusedCardIndex: prevIdx };
  }

  if (key === 'ArrowDown') {
    if (cardCount === 0) return { handled: true, type: /** @type {const} */ ('wake') };
    if (state.focusedCardIndex === null) {
      return { handled: true, type: /** @type {const} */ ('focus-card'), focusedCardIndex: 0 };
    }
    const nextIdx = Math.min(cardCount - 1, state.focusedCardIndex + cols);
    return { handled: true, type: /** @type {const} */ ('focus-card'), focusedCardIndex: nextIdx };
  }

  if (key === 'ArrowUp') {
    if (cardCount === 0) return { handled: true, type: /** @type {const} */ ('wake') };
    if (state.focusedCardIndex === null) {
      return { handled: true, type: /** @type {const} */ ('focus-card'), focusedCardIndex: cardCount - 1 };
    }
    if (state.focusedCardIndex < cols) {
      // Moving up from top row clears card focus back to stage level
      return { handled: true, type: /** @type {const} */ ('focus-card'), focusedCardIndex: null };
    }
    return { handled: true, type: /** @type {const} */ ('focus-card'), focusedCardIndex: state.focusedCardIndex - cols };
  }

  return { handled: false, type: /** @type {const} */ ('noop') };
}

/**
 * Creates a reactive, testable KioskController orchestrating pages, pixel shift,
 * dim schedules, offline cache fallback, demo mode, and navigation.
 *
 * @param {{
 *   settings?: Record<string, unknown>,
 *   cache?: KioskCacheStore | null,
 *   history?: import('./host-history.mjs').HostHistoryRecorder | null,
 *   outages?: import('./host-incidents.mjs').HostOutageLog | null,
 *   nowMs?: number,
 *   isOnline?: boolean,
 *   endpointUrl?: string,
 *   demo?: boolean
 * }} [options]
 */
export function createKioskController(options = {}) {
  const initialNow = options.nowMs ?? Date.now();
  const cache = options.cache ?? null;
  const history = options.history ?? null;
  const outages = options.outages ?? null;
  let settings = normalizeKioskSettings(options.settings ?? {});
  let endpointUrl = options.endpointUrl ?? '';
  // Demo data only when no source is configured.
  let isDemo = options.demo ?? !endpointUrl;
  let document = isDemo ? createDemoKioskDocument(initialNow) : createEmptyKioskDocument();
  let pages = buildKioskPages(document.configuration, settings.maxCardsPerPage);

  let fromCache = false;
  let cachedAtMs = /** @type {number | null} */ (null);
  let isOnline = options.isOnline !== false;
  let lastError = /** @type {string | null} */ (null);
  let retryAtMs = /** @type {number | null} */ (null);
  let loading = false;

  let basePageIndex = 0;
  let cycleAnchorMs = initialNow;
  let paused = false;
  let focusedCardIndex = /** @type {number | null} */ (null);
  let expandedCardIndex = /** @type {number | null} */ (null);
  let settingsOpen = false;
  let wakeUntilMs = 0;

  let currentNowMs = initialNow;
  let currentLocalDate = new Date(initialNow);

  /** @type {Set<(state: ReturnType<typeof buildState>) => void>} */
  const listeners = new Set();

  function buildState() {
    const pageState = computeActivePageState({
      pageCount: pages.length,
      basePageIndex,
      cycleAnchorMs,
      nowMs: currentNowMs,
      intervalSeconds: settings.pageCycleIntervalSeconds,
      autoCycle: settings.autoCycle && !settingsOpen && expandedCardIndex === null,
      paused,
    });
    const activePage = pages[pageState.pageIndex] ?? pages[0];
    const pixelShift = computePixelShiftOffset(currentNowMs, {
      enabled: settings.pixelShiftEnabled,
      maxOffsetPx: settings.pixelShiftMaxOffsetPx,
      periodSeconds: settings.pixelShiftPeriodSeconds,
    });
    const dim = computeEffectiveDimState(currentNowMs, currentLocalDate, settings.dimSchedule, wakeUntilMs);
    const freshness = evaluateFreshness({
      nowMs: currentNowMs,
      sampledAtMs: document.sampledAtMs,
      cachedAtMs,
      staleAfterSeconds: document.staleAfter ?? DEFAULT_STALE_AFTER_SECONDS,
      isOnline,
      fromCache,
      sourceIsStale: document.sourceIsStale,
      isDemo,
      synthetic: document.provenance === 'fixture',
      awaiting: !isDemo && document.configuration.cards.length === 0,
      lastError,
    });

    const clampedFocus =
      focusedCardIndex !== null && activePage && focusedCardIndex < activePage.cards.length
        ? focusedCardIndex
        : null;
    const clampedExpanded =
      expandedCardIndex !== null && activePage && expandedCardIndex < activePage.cards.length
        ? expandedCardIndex
        : null;

    return {
      settings,
      endpointUrl,
      document,
      pages,
      pageIndex: pageState.pageIndex,
      pageCount: pages.length,
      activePage,
      cycleProgress: pageState.progress,
      cycleSecondsRemaining: pageState.secondsRemaining,
      paused,
      focusedCardIndex: clampedFocus,
      expandedCardIndex: clampedExpanded,
      settingsOpen,
      pixelShift,
      dimmed: dim.dimmed,
      opacity: dim.opacity,
      freshness,
      isDemo,
      fromCache,
      cachedAtMs,
      isOnline,
      lastError,
      retryAtMs,
      loading,
      nowMs: currentNowMs,
    };
  }

  function emit() {
    const snapshot = buildState();
    for (const listener of listeners) {
      listener(snapshot);
    }
    return snapshot;
  }

  /**
   * Locks the currently displayed cycled page as the new basePageIndex & anchor.
   * @param {number} nowMs
   */
  function anchorCurrentPage(nowMs) {
    const active = computeActivePageState({
      pageCount: pages.length,
      basePageIndex,
      cycleAnchorMs,
      nowMs,
      intervalSeconds: settings.pageCycleIntervalSeconds,
      autoCycle: settings.autoCycle && !settingsOpen && expandedCardIndex === null,
      paused,
    });
    basePageIndex = active.pageIndex;
    cycleAnchorMs = nowMs;
  }

  return {
    getState: buildState,

    /** @param {(state: ReturnType<typeof buildState>) => void} listener */
    subscribe(listener) {
      listeners.add(listener);
      return () => {
        listeners.delete(listener);
      };
    },

    /**
     * Advances kiosk time for cycling, OLED pixel shift, dim schedule, and freshness badges.
     * @param {number} nowMs
     * @param {Date} [localDate]
     */
    tick(nowMs, localDate = new Date(nowMs)) {
      currentNowMs = nowMs;
      currentLocalDate = localDate;
      return emit();
    },

    /** @param {boolean} nextLoading */
    setLoading(nextLoading) {
      loading = nextLoading;
      return emit();
    },

    /**
     * @param {boolean} online
     * @param {number} [nowMs]
     */
    setOnline(online, nowMs = currentNowMs) {
      isOnline = online;
      currentNowMs = nowMs;
      return emit();
    },

    /**
     * Loads a validated live payload and writes it into the offline cache.
     * @param {unknown} rawPayload
     * @param {{ sourceUrl?: string, nowMs?: number }} [meta]
     */
    ingestLivePayload(rawPayload, meta = {}) {
      const nowMs = meta.nowMs ?? currentNowMs;
      const parsed = parseKioskPayload(rawPayload);
      const previousCards = buildState().activePage.cards;
      currentNowMs = nowMs;
      document = parsed;
      pages = buildKioskPages(parsed.configuration, settings.maxCardsPerPage);
      if (basePageIndex >= pages.length) {
        basePageIndex = 0;
        cycleAnchorMs = nowMs;
      }
      // Focus and expansion are positions, and a new payload can put another card there.
      const selectedIndex = expandedCardIndex ?? focusedCardIndex;
      if (selectedIndex !== null && buildState().activePage.cards[selectedIndex]?.id !== previousCards[selectedIndex]?.id) {
        focusedCardIndex = null;
        expandedCardIndex = null;
        cycleAnchorMs = nowMs;
      }
      isDemo = parsed.payloadType === 'demo';
      fromCache = false;
      lastError = null;
      retryAtMs = null;
      loading = false;
      if (meta.sourceUrl) endpointUrl = meta.sourceUrl;
      if (!isDemo) {
        const context = { source: endpointUrl, nowMs, pollIntervalMs: settings.pollIntervalSeconds * 1000 };
        history?.record(parsed, context);
        outages?.record(parsed, context);
      }
      if (cache && !isDemo) {
        const saved = cache.saveSnapshot({ rawPayload, sourceUrl: endpointUrl, cachedAtMs: nowMs });
        if (saved.ok) cachedAtMs = nowMs;
      }
      return emit();
    },

    /**
     * The source answered that the payload on screen is still current. Measurement time is
     * untouched: an unchanged sample keeps aging, and goes stale if the source stops sampling.
     * @param {number} [nowMs]
     */
    confirmUnchanged(nowMs = currentNowMs) {
      currentNowMs = nowMs;
      fromCache = false;
      lastError = null;
      retryAtMs = null;
      loading = false;
      return emit();
    },

    /**
     * Restores the last known snapshot from offline cache if available.
     * @param {number} [nowMs]
     */
    restoreFromCache(nowMs = currentNowMs) {
      currentNowMs = nowMs;
      const loaded = cache?.loadSnapshot() ?? null;
      // A snapshot cached from another source is not this source's last known state.
      if (!loaded || (endpointUrl && loaded.sourceUrl !== endpointUrl)) return { restored: false, state: buildState() };
      document = loaded.document;
      pages = buildKioskPages(loaded.document.configuration, settings.maxCardsPerPage);
      if (basePageIndex >= pages.length) {
        basePageIndex = 0;
        cycleAnchorMs = nowMs;
      }
      isDemo = false;
      fromCache = true;
      cachedAtMs = loaded.cachedAtMs;
      if (loaded.sourceUrl && !endpointUrl) endpointUrl = loaded.sourceUrl;
      history?.attach(document, { source: endpointUrl, pollIntervalMs: settings.pollIntervalSeconds * 1000 });
      outages?.attach(document, { source: endpointUrl });
      return { restored: true, state: emit() };
    },

    /** Forgets recorded host trends and outages, including those on screen. */
    clearHistory() {
      history?.clear();
      outages?.clear();
      // A new document identity makes the renderer rebuild its cards.
      document = { ...document };
      history?.attach(document, { source: endpointUrl, pollIntervalMs: settings.pollIntervalSeconds * 1000 });
      outages?.attach(document, { source: endpointUrl });
      return emit();
    },

    /**
     * Records a network/parse failure while preserving last-known measurements or restoring cache.
     * @param {string} message
     * @param {number} [nowMs]
     * @param {number | null} [nextRetryAtMs] When the source will be asked again, if scheduled.
     */
    recordFetchFailure(message, nowMs = currentNowMs, nextRetryAtMs = null) {
      currentNowMs = nowMs;
      retryAtMs = nextRetryAtMs;
      lastError = message || 'Source unreachable';
      loading = false;
      if (!isDemo && cachedAtMs !== null) {
        fromCache = true;
      }
      return emit();
    },

    /**
     * Activates synthetic demo showcase mode explicitly labeled with fixture provenance.
     * @param {number} [nowMs]
     */
    activateDemoMode(nowMs = currentNowMs) {
      currentNowMs = nowMs;
      document = createDemoKioskDocument(nowMs);
      pages = buildKioskPages(document.configuration, settings.maxCardsPerPage);
      basePageIndex = 0;
      cycleAnchorMs = nowMs;
      focusedCardIndex = null;
      expandedCardIndex = null;
      isDemo = true;
      fromCache = false;
      lastError = null;
      retryAtMs = null;
      loading = false;
      return emit();
    },

    /**
     * Updates settings (clamped) and re-chunks pages if maxCardsPerPage changed.
     * @param {Record<string, unknown>} partial
     * @param {number} [nowMs]
     */
    updateSettings(partial, nowMs = currentNowMs) {
      currentNowMs = nowMs;
      anchorCurrentPage(nowMs);
      const mergedDim = partial.dimSchedule && typeof partial.dimSchedule === 'object'
        ? { ...settings.dimSchedule, ...partial.dimSchedule }
        : settings.dimSchedule;
      settings = normalizeKioskSettings({ ...settings, ...partial, dimSchedule: mergedDim });
      if (typeof partial.endpointUrl === 'string' && partial.endpointUrl !== endpointUrl) {
        endpointUrl = partial.endpointUrl;
        fromCache = false;
        cachedAtMs = null;
        lastError = null;
        retryAtMs = null;
        if (endpointUrl) {
          // Never show the previous source's numbers under the new one.
          document = createEmptyKioskDocument();
          isDemo = false;
        }
      }
      pages = buildKioskPages(document.configuration, settings.maxCardsPerPage);
      if (basePageIndex >= pages.length) basePageIndex = 0;
      cache?.saveSettings({ ...settings, endpointUrl });
      return emit();
    },

    /**
     * Jumps directly to a page index and resets the auto-cycle timer cleanly.
     * @param {number} targetIndex
     * @param {number} [nowMs]
     */
    goToPage(targetIndex, nowMs = currentNowMs) {
      currentNowMs = nowMs;
      const count = Math.max(1, pages.length);
      basePageIndex = ((Math.trunc(targetIndex) % count) + count) % count;
      cycleAnchorMs = nowMs;
      focusedCardIndex = null;
      expandedCardIndex = null;
      wakeUntilMs = nowMs + settings.wakeOverrideSeconds * 1000;
      return emit();
    },

    /**
     * @param {number} [nowMs]
     */
    togglePause(nowMs = currentNowMs) {
      currentNowMs = nowMs;
      anchorCurrentPage(nowMs);
      paused = !paused;
      wakeUntilMs = nowMs + settings.wakeOverrideSeconds * 1000;
      return emit();
    },

    /**
     * @param {'oled' | 'dark' | 'light'} theme
     * @param {number} [nowMs]
     */
    setTheme(theme, nowMs = currentNowMs) {
      if (!KIOSK_THEMES.includes(theme)) return buildState();
      return this.updateSettings({ theme }, nowMs);
    },

    /**
     * Toggles focus/expansion of a specific card (used by pointer/touch clicks).
     * @param {number} cardIndex
     * @param {number} [nowMs]
     */
    toggleCardExpand(cardIndex, nowMs = currentNowMs) {
      currentNowMs = nowMs;
      anchorCurrentPage(nowMs);
      const active = pages[basePageIndex] ?? pages[0];
      if (!active || cardIndex < 0 || cardIndex >= active.cards.length) {
        return buildState();
      }
      focusedCardIndex = cardIndex;
      expandedCardIndex = expandedCardIndex === cardIndex ? null : cardIndex;
      wakeUntilMs = nowMs + settings.wakeOverrideSeconds * 1000;
      return emit();
    },

    /**
     * @param {boolean} open
     * @param {number} [nowMs]
     */
    setSettingsOpen(open, nowMs = currentNowMs) {
      currentNowMs = nowMs;
      anchorCurrentPage(nowMs);
      settingsOpen = open;
      wakeUntilMs = nowMs + settings.wakeOverrideSeconds * 1000;
      return emit();
    },

    /**
     * Handles a keyboard / D-pad / TV-remote event and returns the resolved action + next state.
     * @param {{ key: string, altKey?: boolean, ctrlKey?: boolean, metaKey?: boolean }} event
     * @param {number} [nowMs]
     */
    dispatchKey(event, nowMs = currentNowMs) {
      currentNowMs = nowMs;
      const current = buildState();
      const action = resolveNavigationAction(
        {
          pageIndex: current.pageIndex,
          pageCount: current.pageCount,
          cardCount: current.activePage.cards.length,
          columns: document.configuration.columns,
          focusedCardIndex: current.focusedCardIndex,
          expandedCardIndex: current.expandedCardIndex,
          settingsOpen,
          paused,
          theme: settings.theme,
        },
        event,
      );

      if (!action.handled) {
        return { action, state: current };
      }

      wakeUntilMs = nowMs + settings.wakeOverrideSeconds * 1000;

      switch (action.type) {
        case 'set-page':
          basePageIndex = action.pageIndex;
          cycleAnchorMs = nowMs;
          focusedCardIndex = action.focusedCardIndex;
          expandedCardIndex = null;
          break;
        case 'focus-card':
          anchorCurrentPage(nowMs);
          focusedCardIndex = action.focusedCardIndex;
          expandedCardIndex = null;
          break;
        case 'expand-card':
          anchorCurrentPage(nowMs);
          expandedCardIndex = action.expandedCardIndex;
          break;
        case 'collapse-card':
          anchorCurrentPage(nowMs);
          expandedCardIndex = null;
          break;
        case 'toggle-pause':
          anchorCurrentPage(nowMs);
          paused = !paused;
          break;
        case 'set-pause':
          anchorCurrentPage(nowMs);
          paused = action.paused;
          break;
        case 'set-theme':
          settings = normalizeKioskSettings({ ...settings, theme: action.theme });
          cache?.saveSettings({ ...settings, endpointUrl });
          break;
        case 'open-settings':
          anchorCurrentPage(nowMs);
          settingsOpen = true;
          break;
        case 'close-settings':
          anchorCurrentPage(nowMs);
          settingsOpen = false;
          break;
        case 'toggle-demo':
          if (!isDemo) {
            return { action, state: this.activateDemoMode(nowMs) };
          }
          break;
        default:
          break;
      }

      return { action, state: emit() };
    },
  };
}
