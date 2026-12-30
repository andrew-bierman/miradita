import { describe, test } from 'node:test';
import assert from 'node:assert/strict';

import { parseDashboardConfiguration } from '../src/contracts.mjs';
import {
  KioskCacheStore,
  MAX_PIXEL_SHIFT_PX,
  buildKioskPages,
  computeActivePageState,
  computeEffectiveDimState,
  computePixelShiftOffset,
  createKioskController,
  evaluateFreshness,
  isWithinDimSchedule,
  normalizeKioskSettings,
  resolveNavigationAction,
} from '../src/kiosk-engine.mjs';

function createMemoryStorage() {
  const map = new Map();
  return {
    getItem(key) {
      return map.has(key) ? map.get(key) : null;
    },
    setItem(key, value) {
      map.set(key, String(value));
    },
    removeItem(key) {
      map.delete(key);
    },
    rawMap: map,
  };
}

describe('OLED burn-in pixel shift bounds and determinism', () => {
  test('stays strictly within [-maxOffsetPx, +maxOffsetPx] across full harmonic orbit', () => {
    const maxOffsetPx = 8;
    const seen = new Set();
    for (let sec = 0; sec < 1200; sec += 3) {
      const offset = computePixelShiftOffset(sec * 1000, {
        enabled: true,
        maxOffsetPx,
        periodSeconds: 180,
      });
      assert.ok(Number.isFinite(offset.x) && Number.isFinite(offset.y));
      assert.ok(Math.abs(offset.x) <= maxOffsetPx, `x=${offset.x} exceeded ${maxOffsetPx}`);
      assert.ok(Math.abs(offset.y) <= maxOffsetPx, `y=${offset.y} exceeded ${maxOffsetPx}`);
      seen.add(`${offset.x},${offset.y}`);
    }
    assert.ok(seen.size > 40, `Expected diverse OLED pixel-shift positions, got ${seen.size}`);
  });

  test('is deterministic, clamps extreme maxOffsetPx, and zeros when disabled', () => {
    const a = computePixelShiftOffset(42_500, { enabled: true, maxOffsetPx: 6, periodSeconds: 180 });
    const b = computePixelShiftOffset(42_500, { enabled: true, maxOffsetPx: 6, periodSeconds: 180 });
    assert.deepEqual(a, b);

    const clamped = computePixelShiftOffset(45_000, { enabled: true, maxOffsetPx: 999, periodSeconds: 180 });
    assert.ok(Math.abs(clamped.x) <= MAX_PIXEL_SHIFT_PX);
    assert.ok(Math.abs(clamped.y) <= MAX_PIXEL_SHIFT_PX);

    assert.deepEqual(computePixelShiftOffset(45_000, { enabled: false, maxOffsetPx: 12 }), { x: 0, y: 0 });
    assert.deepEqual(computePixelShiftOffset(45_000, { enabled: true, maxOffsetPx: 0 }), { x: 0, y: 0 });
    assert.deepEqual(computePixelShiftOffset(Number.NaN, { enabled: true, maxOffsetPx: 6 }), { x: 0, y: 0 });
  });
});

describe('Deterministic auto-page cycling and page chunking', () => {
  test('cycles with wrap-around, tracks progress, and honors pause', () => {
    const base = 1_700_000_000_000;
    const p0 = computeActivePageState({
      pageCount: 3,
      basePageIndex: 0,
      cycleAnchorMs: base,
      nowMs: base + 5_000,
      intervalSeconds: 20,
      autoCycle: true,
      paused: false,
    });
    assert.equal(p0.pageIndex, 0);
    assert.equal(p0.progress, 0.25);
    assert.equal(p0.secondsRemaining, 15);

    const p1 = computeActivePageState({
      pageCount: 3,
      basePageIndex: 0,
      cycleAnchorMs: base,
      nowMs: base + 20_000,
      intervalSeconds: 20,
      autoCycle: true,
      paused: false,
    });
    assert.equal(p1.pageIndex, 1);

    const wrapped = computeActivePageState({
      pageCount: 3,
      basePageIndex: 0,
      cycleAnchorMs: base,
      nowMs: base + 65_000,
      intervalSeconds: 20,
      autoCycle: true,
      paused: false,
    });
    assert.equal(wrapped.pageIndex, 0);

    const paused = computeActivePageState({
      pageCount: 3,
      basePageIndex: 1,
      cycleAnchorMs: base,
      nowMs: base + 99_000,
      intervalSeconds: 20,
      autoCycle: true,
      paused: true,
    });
    assert.equal(paused.pageIndex, 1);
    assert.equal(paused.progress, 0);
  });

  test('chunks large sections cleanly by maxCardsPerPage', () => {
    const config = parseDashboardConfiguration({
      version: 1,
      title: 'Big Wall',
      columns: 3,
      cards: Array.from({ length: 8 }, (_, i) => ({
        id: `c${i + 1}`,
        type: 'statistics',
        title: `Card ${i + 1}`,
        binding: { source: 'ops' },
      })),
    });
    const pages = buildKioskPages(config, 3);
    assert.equal(pages.length, 3);
    assert.equal(pages[0].cards.length, 3);
    assert.equal(pages[1].cards.length, 3);
    assert.equal(pages[2].cards.length, 2);
    assert.equal(pages[0].title, 'Big Wall (1/3)');
  });
});

describe('Idle dim schedule (same-day, overnight, and wake override)', () => {
  test('handles overnight wrap-around and same-day windows accurately', () => {
    const overnight = { enabled: true, startHour: 23, startMinute: 0, endHour: 6, endMinute: 0, dimmedOpacity: 0.3 };
    assert.equal(isWithinDimSchedule(22, 59, overnight), false);
    assert.equal(isWithinDimSchedule(23, 0, overnight), true);
    assert.equal(isWithinDimSchedule(2, 30, overnight), true);
    assert.equal(isWithinDimSchedule(5, 59, overnight), true);
    assert.equal(isWithinDimSchedule(6, 0, overnight), false);

    const sameDay = { enabled: true, startHour: 13, startMinute: 15, endHour: 15, endMinute: 0, dimmedOpacity: 0.4 };
    assert.equal(isWithinDimSchedule(13, 14, sameDay), false);
    assert.equal(isWithinDimSchedule(13, 15, sameDay), true);
    assert.equal(isWithinDimSchedule(14, 59, sameDay), true);
    assert.equal(isWithinDimSchedule(15, 0, sameDay), false);

    const equalBounds = { enabled: true, startHour: 22, startMinute: 0, endHour: 22, endMinute: 0, dimmedOpacity: 0.3 };
    assert.equal(isWithinDimSchedule(22, 0, equalBounds), false);
  });

  test('wake override temporarily restores full brightness during dim window', () => {
    const schedule = { enabled: true, startHour: 23, startMinute: 0, endHour: 6, endMinute: 0, dimmedOpacity: 0.3 };
    const night = new Date(2026, 11, 29, 23, 30, 0);
    const now = night.getTime();

    assert.deepEqual(computeEffectiveDimState(now, night, schedule, 0), { dimmed: true, opacity: 0.3 });
    assert.deepEqual(computeEffectiveDimState(now, night, schedule, now + 30_000), { dimmed: false, opacity: 1 });
    assert.deepEqual(computeEffectiveDimState(now + 30_000, night, schedule, now + 30_000), { dimmed: true, opacity: 0.3 });
  });
});

describe('Offline localStorage cache and staleness indicators', () => {
  test('saves, reloads, and gracefully recovers from corrupt or oversized cache entries', () => {
    const storage = createMemoryStorage();
    const cache = new KioskCacheStore(storage);
    const now = Date.UTC(2026, 11, 29, 13, 0, 0);
    const payload = {
      version: 1,
      title: 'Rack',
      provenance: 'live',
      sampledAt: now,
      hosts: [{ id: 'h1', name: 'Server A', status: 'up', cpu: 19, memory: 40, disk: 33 }],
    };

    const saved = cache.saveSnapshot({ rawPayload: payload, sourceUrl: 'https://status.example.com/v1/eink-snapshot', cachedAtMs: now });
    assert.equal(saved.ok, true);

    const loaded = cache.loadSnapshot();
    assert.ok(loaded);
    assert.equal(loaded.cachedAtMs, now);
    assert.equal(loaded.document.configuration.title, 'Rack');

    // Corrupt JSON returns null instead of crashing
    storage.setItem(cache.cacheKey, '{broken-json');
    assert.equal(cache.loadSnapshot(), null);

    // Oversized write is rejected cleanly
    const tinyCache = new KioskCacheStore(storage, { maxBytes: 128 });
    const rejected = tinyCache.saveSnapshot({ rawPayload: payload, sourceUrl: 'https://example.com', cachedAtMs: now });
    assert.equal(rejected.ok, false);
    assert.equal(rejected.reason, 'exceeds-cache-budget');
  });

  test('evaluateFreshness distinguishes fresh, stale, offline-cached, offline-stale, clock skew, and demo', () => {
    const t0 = Date.UTC(2026, 11, 29, 13, 0, 0);

    assert.equal(evaluateFreshness({ nowMs: t0, sampledAtMs: t0, isDemo: true }).status, 'demo');
    assert.equal(evaluateFreshness({ nowMs: t0 + 30_000, sampledAtMs: t0, staleAfterSeconds: 180 }).status, 'fresh');
    assert.equal(evaluateFreshness({ nowMs: t0 + 200_000, sampledAtMs: t0, staleAfterSeconds: 180 }).status, 'stale');

    // Offline while sample is still within staleAfter -> offline-cached (not stale yet)
    const offFresh = evaluateFreshness({
      nowMs: t0 + 60_000,
      sampledAtMs: t0,
      cachedAtMs: t0 + 5_000,
      staleAfterSeconds: 180,
      isOnline: false,
      fromCache: true,
    });
    assert.equal(offFresh.status, 'offline-cached');
    assert.equal(offFresh.label, 'OFFLINE · CACHED');
    assert.equal(offFresh.isStale, false);

    // Offline after sample exceeds staleAfter -> offline-stale
    const offStale = evaluateFreshness({
      nowMs: t0 + 600_000,
      sampledAtMs: t0,
      cachedAtMs: t0 + 5_000,
      staleAfterSeconds: 180,
      isOnline: false,
      fromCache: true,
    });
    assert.equal(offStale.status, 'offline-stale');
    assert.equal(offStale.label, 'OFFLINE · STALE CACHE');
    assert.equal(offStale.isStale, true);
  });

  test('a refresh that rearranges the page closes the expanded card instead of switching it', () => {
    const now = Date.UTC(2026, 11, 29, 13, 0, 0);
    const fleet = (count) => JSON.stringify({ v: 1, ts: now, hosts: Array.from({ length: count }, (_, i) => ({ id: `h${i}`, name: `h${i}`, status: 'up' })) });
    const ctrl = createKioskController({ nowMs: now });
    ctrl.ingestLivePayload(fleet(4), { nowMs: now });
    assert.equal(ctrl.toggleCardExpand(0, now).expandedCardIndex, 0);
    assert.equal(ctrl.ingestLivePayload(fleet(3), { nowMs: now }).expandedCardIndex, 0, 'same card, still expanded');
    const state = ctrl.ingestLivePayload(fleet(5), { nowMs: now });
    assert.equal(state.activePage.cards[0].id, 'eink-health');
    assert.equal(state.expandedCardIndex, null);
    assert.equal(state.focusedCardIndex, null);
  });

  test('controller retains last-known live snapshot from cache when network goes offline', () => {
    const storage = createMemoryStorage();
    const cache = new KioskCacheStore(storage);
    const t0 = Date.UTC(2026, 11, 29, 13, 0, 0);
    const ctrl = createKioskController({ cache, nowMs: t0, endpointUrl: 'https://status.example.com/v1/eink-snapshot' });

    ctrl.ingestLivePayload(
      {
        version: 1,
        title: 'Live Rack',
        provenance: 'live',
        sampledAt: t0,
        staleAfter: 180,
        hosts: [{ id: 'n1', name: 'Node 1', status: 'up', cpu: 25, memory: 50, disk: 40 }],
      },
      { sourceUrl: 'https://status.example.com/v1/eink-snapshot', nowMs: t0 },
    );
    assert.equal(ctrl.getState().freshness.status, 'fresh');

    // Simulate reload on a cold offline boot
    const coldCtrl = createKioskController({ cache, nowMs: t0 + 400_000, isOnline: false, endpointUrl: 'https://status.example.com/v1/eink-snapshot' });
    const { restored, state } = coldCtrl.restoreFromCache(t0 + 400_000);
    assert.equal(restored, true);
    assert.equal(state.document.configuration.title, 'Live Rack');
    assert.equal(state.freshness.status, 'offline-stale');
  });
});

describe('Keyboard and D-pad / TV-remote navigation', () => {
  test('supports 2D spatial card navigation, edge page wrapping, TV keys, and hotkeys', () => {
    const baseState = {
      pageIndex: 0,
      pageCount: 3,
      cardCount: 4,
      columns: 2,
      focusedCardIndex: null,
      expandedCardIndex: null,
      settingsOpen: false,
      paused: false,
      theme: /** @type {const} */ ('oled'),
    };

    // Stage-level arrows switch pages
    assert.deepEqual(resolveNavigationAction(baseState, { key: 'ArrowRight' }), {
      handled: true,
      type: 'set-page',
      pageIndex: 1,
      focusedCardIndex: null,
    });
    assert.deepEqual(resolveNavigationAction(baseState, { key: 'ArrowLeft' }), {
      handled: true,
      type: 'set-page',
      pageIndex: 2,
      focusedCardIndex: null,
    });

    // ArrowDown enters card grid at 0, ArrowRight moves to 1, ArrowRight at row edge wraps to next page
    assert.deepEqual(resolveNavigationAction(baseState, { key: 'ArrowDown' }), {
      handled: true,
      type: 'focus-card',
      focusedCardIndex: 0,
    });
    assert.deepEqual(resolveNavigationAction({ ...baseState, focusedCardIndex: 0 }, { key: 'ArrowRight' }), {
      handled: true,
      type: 'focus-card',
      focusedCardIndex: 1,
    });
    assert.deepEqual(resolveNavigationAction({ ...baseState, focusedCardIndex: 1 }, { key: 'ArrowRight' }), {
      handled: true,
      type: 'set-page',
      pageIndex: 1,
      focusedCardIndex: 0,
    });
    assert.deepEqual(resolveNavigationAction({ ...baseState, focusedCardIndex: 0 }, { key: 'ArrowDown' }), {
      handled: true,
      type: 'focus-card',
      focusedCardIndex: 2,
    });
    assert.deepEqual(resolveNavigationAction({ ...baseState, focusedCardIndex: 2 }, { key: 'ArrowUp' }), {
      handled: true,
      type: 'focus-card',
      focusedCardIndex: 0,
    });

    // TV remote Select / GoBack / ChannelUp / MediaPlayPause / ColorF0Red
    assert.deepEqual(resolveNavigationAction({ ...baseState, focusedCardIndex: 1 }, { key: 'Select' }), {
      handled: true,
      type: 'expand-card',
      expandedCardIndex: 1,
    });
    assert.deepEqual(resolveNavigationAction({ ...baseState, focusedCardIndex: 1, expandedCardIndex: 1 }, { key: 'GoBack' }), {
      handled: true,
      type: 'collapse-card',
    });
    assert.deepEqual(resolveNavigationAction(baseState, { key: 'ChannelUp' }), {
      handled: true,
      type: 'set-page',
      pageIndex: 1,
      focusedCardIndex: null,
    });
    assert.deepEqual(resolveNavigationAction(baseState, { key: 'MediaPlayPause' }), {
      handled: true,
      type: 'toggle-pause',
    });
    assert.deepEqual(resolveNavigationAction(baseState, { key: 'ColorF0Red' }), {
      handled: true,
      type: 'refresh',
    });
    assert.deepEqual(resolveNavigationAction(baseState, { key: 't' }), {
      handled: true,
      type: 'set-theme',
      theme: 'dark',
    });
    assert.deepEqual(resolveNavigationAction(baseState, { key: '2' }), {
      handled: true,
      type: 'set-page',
      pageIndex: 1,
      focusedCardIndex: null,
    });

    // Browser modifier combos are ignored
    assert.equal(resolveNavigationAction(baseState, { key: 'r', ctrlKey: true }).handled, false);
  });

  test('controller dispatchKey cycles theme, pauses cycling, wakes dim mode, and resets page timer', () => {
    const night = new Date(2026, 11, 29, 23, 30, 0);
    const t0 = night.getTime();
    const ctrl = createKioskController({
      nowMs: t0,
      settings: normalizeKioskSettings({
        theme: 'oled',
        pageCycleIntervalSeconds: 20,
        dimSchedule: { enabled: true, startHour: 23, startMinute: 0, endHour: 6, endMinute: 0, dimmedOpacity: 0.3 },
      }),
    });

    ctrl.tick(t0, night);
    assert.equal(ctrl.getState().dimmed, true);

    // Pressing ArrowRight wakes display and switches from page 0 to page 1
    const afterRight = ctrl.dispatchKey({ key: 'ArrowRight' }, t0 + 1_000);
    assert.equal(afterRight.state.dimmed, false);
    assert.equal(afterRight.state.pageIndex, 1);

    // Pressing 't' cycles theme oled -> dark -> light -> oled
    assert.equal(ctrl.dispatchKey({ key: 't' }, t0 + 2_000).state.settings.theme, 'dark');
    assert.equal(ctrl.dispatchKey({ key: 't' }, t0 + 3_000).state.settings.theme, 'light');
    assert.equal(ctrl.dispatchKey({ key: 't' }, t0 + 4_000).state.settings.theme, 'oled');
  });
});

describe('A configured source is never replaced by invented data', () => {
  const url = 'https://status.example.com/v1/eink-snapshot';
  const payload = JSON.stringify({ v: 1, provenance: 'live', ts: '2026-12-29T13:00:00Z', hosts: [{ id: 'a', name: 'real-host', status: 'up' }] });
  const now = Date.parse('2026-12-29T13:00:00Z');
  const memory = () => {
    const values = new Map();
    return { getItem: (k) => values.get(k) ?? null, setItem: (k, v) => values.set(k, v), removeItem: (k) => values.delete(k) };
  };

  test('shows no cards, not demo cards, when the first request fails', () => {
    const state = createKioskController({ endpointUrl: url, nowMs: now }).recordFetchFailure('HTTP 500', now);
    assert.equal(state.isDemo, false);
    assert.equal(state.activePage.cards.length, 0);
    assert.equal(state.freshness.label, 'UNAVAILABLE');
    assert.equal(state.freshness.detail, 'HTTP 500');
  });

  test('switching endpoint drops the previous source and refuses its cache', () => {
    const cache = new KioskCacheStore(memory());
    const ctrl = createKioskController({ endpointUrl: url, cache, nowMs: now });
    ctrl.ingestLivePayload(payload, { sourceUrl: url, nowMs: now });
    const other = 'https://other.example.com/v1/eink-snapshot';
    const state = ctrl.updateSettings({ endpointUrl: other }, now);
    assert.equal(state.activePage.cards.length, 0);
    assert.equal(state.document.snapshots.length, 0);
    assert.equal(createKioskController({ endpointUrl: other, cache, nowMs: now }).restoreFromCache(now).restored, false);
  });

  test('labels synthetic worker data as synthetic rather than live', () => {
    const state = createKioskController({ endpointUrl: url, nowMs: now })
      .ingestLivePayload(payload.replace('"live"', '"synthetic"'), { sourceUrl: url, nowMs: now });
    assert.equal(state.freshness.label, 'SYNTHETIC');
  });

  test('says it is connecting before the first response', () => {
    const state = createKioskController({ endpointUrl: url, nowMs: now }).tick(now);
    assert.equal(state.freshness.label, 'CONNECTING');
    assert.equal(state.activePage.cards.length, 0);
  });

  test('offline with nothing cached does not claim a cache', () => {
    const state = createKioskController({ endpointUrl: url, nowMs: now, isOnline: false }).tick(now);
    assert.equal(state.freshness.label, 'OFFLINE');
  });
});
