/**
 * Deterministic Kiosk / Wall-Display scheduling, OLED burn-in pixel shift,
 * auto-page cycling, idle dim/wake, and D-pad/keyboard navigation engine.
 *
 * Parity with Sources/DashboardCore/KioskMode.swift and DashboardViewEditPolicy.swift.
 */

import type { DashboardCard, DashboardConfiguration } from "./contracts.ts";
import { orderedSections } from "./contracts.ts";

export const MIN_PAGE_CYCLE_INTERVAL_SEC = 5;
export const MAX_PAGE_CYCLE_INTERVAL_SEC = 3600;
export const DEFAULT_PAGE_CYCLE_INTERVAL_SEC = 30;

export const MIN_PIXEL_SHIFT_INTERVAL_SEC = 10;
export const MAX_PIXEL_SHIFT_INTERVAL_SEC = 3600;
export const DEFAULT_PIXEL_SHIFT_INTERVAL_SEC = 60;

export const MAX_ALLOWED_PIXEL_SHIFT_OFFSET_PX = 24;
export const DEFAULT_PIXEL_SHIFT_OFFSET_PX = 6;

export const MIN_DIMMED_OPACITY = 0.05;
export const MAX_DIMMED_OPACITY = 1.0;
export const DEFAULT_DIMMED_OPACITY = 0.25;

export const MIN_REFRESH_INTERVAL_SEC = 10;
export const MAX_REFRESH_INTERVAL_SEC = 3600;
export const DEFAULT_REFRESH_INTERVAL_SEC = 30;

export const DEFAULT_WAKE_OVERRIDE_SEC = 300;

export interface DimSchedule {
  isEnabled: boolean;
  startHour: number;
  startMinute: number;
  endHour: number;
  endMinute: number;
  dimmedOpacity: number;
}

export interface KioskSettings {
  isEnabled: boolean;
  pageCycleIntervalSec: number;
  pixelShiftEnabled: boolean;
  pixelShiftMaxOffsetPx: number;
  pixelShiftIntervalSec: number;
  refreshIntervalSec: number;
  wakeOverrideDurationSec: number;
  dimSchedule: DimSchedule;
}

export interface PixelOffset {
  x: number;
  y: number;
}

export interface KioskPage {
  id: string;
  title: string;
  cards: DashboardCard[];
}

export interface KioskDisplayState {
  pageIndex: number;
  cycleProgress: number;
  pixelOffset: PixelOffset;
  isDimmed: boolean;
  contentOpacity: number;
  isCyclingPaused: boolean;
}

export type KioskMode = "view" | "settings";

export interface KioskInteractionState {
  mode: KioskMode;
  pageIndex: number;
  focusedCardIndex: number | null;
  inspectedCardId: string | null;
  isCyclingPaused: boolean;
  cycleAnchorMs: number;
  wakeOverrideUntilMs: number | null;
  manualDimOverride: boolean;
  hudVisibleUntilMs: number;
}

export interface KioskKeyEvent {
  key: string;
  code?: string;
  keyCode?: number;
  altKey?: boolean;
  ctrlKey?: boolean;
  metaKey?: boolean;
}

export interface KioskKeyReduction {
  state: KioskInteractionState;
  handled: boolean;
  requestRefresh: boolean;
  requestFullscreenToggle: boolean;
}

export function clampInt(value: number, min: number, max: number, fallback: number): number {
  if (!Number.isFinite(value)) return fallback;
  return Math.min(max, Math.max(min, Math.trunc(value)));
}

export function clampNumber(value: number, min: number, max: number, fallback: number): number {
  if (!Number.isFinite(value)) return fallback;
  return Math.min(max, Math.max(min, value));
}

export function clampPageCycleInterval(seconds: number): number {
  return clampNumber(
    seconds,
    MIN_PAGE_CYCLE_INTERVAL_SEC,
    MAX_PAGE_CYCLE_INTERVAL_SEC,
    DEFAULT_PAGE_CYCLE_INTERVAL_SEC,
  );
}

export function clampPixelShiftOffset(px: number): number {
  return clampNumber(px, 0, MAX_ALLOWED_PIXEL_SHIFT_OFFSET_PX, DEFAULT_PIXEL_SHIFT_OFFSET_PX);
}

export function clampPixelShiftInterval(seconds: number): number {
  return clampNumber(
    seconds,
    MIN_PIXEL_SHIFT_INTERVAL_SEC,
    MAX_PIXEL_SHIFT_INTERVAL_SEC,
    DEFAULT_PIXEL_SHIFT_INTERVAL_SEC,
  );
}

export function clampDimmedOpacity(opacity: number): number {
  return clampNumber(opacity, MIN_DIMMED_OPACITY, MAX_DIMMED_OPACITY, DEFAULT_DIMMED_OPACITY);
}

export function normalizeDimSchedule(partial?: Partial<DimSchedule>): DimSchedule {
  return {
    isEnabled: partial?.isEnabled === true,
    startHour: clampInt(partial?.startHour ?? 23, 0, 23, 23),
    startMinute: clampInt(partial?.startMinute ?? 0, 0, 59, 0),
    endHour: clampInt(partial?.endHour ?? 6, 0, 23, 6),
    endMinute: clampInt(partial?.endMinute ?? 0, 0, 59, 0),
    dimmedOpacity: clampDimmedOpacity(partial?.dimmedOpacity ?? DEFAULT_DIMMED_OPACITY),
  };
}

export function normalizeKioskSettings(partial?: Partial<KioskSettings>): KioskSettings {
  return {
    isEnabled: partial?.isEnabled ?? true,
    pageCycleIntervalSec: clampPageCycleInterval(
      partial?.pageCycleIntervalSec ?? DEFAULT_PAGE_CYCLE_INTERVAL_SEC,
    ),
    pixelShiftEnabled: partial?.pixelShiftEnabled ?? true,
    pixelShiftMaxOffsetPx: clampPixelShiftOffset(
      partial?.pixelShiftMaxOffsetPx ?? DEFAULT_PIXEL_SHIFT_OFFSET_PX,
    ),
    pixelShiftIntervalSec: clampPixelShiftInterval(
      partial?.pixelShiftIntervalSec ?? DEFAULT_PIXEL_SHIFT_INTERVAL_SEC,
    ),
    refreshIntervalSec: clampNumber(
      partial?.refreshIntervalSec ?? DEFAULT_REFRESH_INTERVAL_SEC,
      MIN_REFRESH_INTERVAL_SEC,
      MAX_REFRESH_INTERVAL_SEC,
      DEFAULT_REFRESH_INTERVAL_SEC,
    ),
    wakeOverrideDurationSec: clampNumber(
      partial?.wakeOverrideDurationSec ?? DEFAULT_WAKE_OVERRIDE_SEC,
      30,
      3600,
      DEFAULT_WAKE_OVERRIDE_SEC,
    ),
    dimSchedule: normalizeDimSchedule(partial?.dimSchedule),
  };
}

export function defaultKioskSettings(): KioskSettings {
  return normalizeKioskSettings();
}

/**
 * Parses a "HH:MM-HH:MM" schedule string (e.g. "23:00-06:00") into a DimSchedule.
 */
export function parseDimWindowString(spec: string, dimmedOpacity = DEFAULT_DIMMED_OPACITY): DimSchedule | null {
  const match = /^\s*(\d{1,2}):(\d{2})\s*-\s*(\d{1,2}):(\d{2})\s*$/.exec(spec);
  if (!match) return null;
  const startHour = Number(match[1]);
  const startMinute = Number(match[2]);
  const endHour = Number(match[3]);
  const endMinute = Number(match[4]);
  if (startHour > 23 || endHour > 23 || startMinute > 59 || endMinute > 59) return null;
  return normalizeDimSchedule({
    isEnabled: true,
    startHour,
    startMinute,
    endHour,
    endMinute,
    dimmedOpacity,
  });
}

/**
 * Computes active page index at `nowMs` relative to `startedAtMs`.
 */
export function computeActivePageIndex(
  nowMs: number,
  startedAtMs: number,
  pageCount: number,
  intervalSec: number,
  basePageIndex = 0,
): number {
  if (pageCount <= 1) return 0;
  const clampedIntervalMs = clampPageCycleInterval(intervalSec) * 1000;
  const elapsedMs = Math.max(0, nowMs - startedAtMs);
  const steps = Math.floor(elapsedMs / clampedIntervalMs);
  const normalizedBase = ((basePageIndex % pageCount) + pageCount) % pageCount;
  return (normalizedBase + steps) % pageCount;
}

export function computeCycleProgress(
  nowMs: number,
  startedAtMs: number,
  pageCount: number,
  intervalSec: number,
): number {
  if (pageCount <= 1) return 0;
  const clampedIntervalMs = clampPageCycleInterval(intervalSec) * 1000;
  const elapsedMs = Math.max(0, nowMs - startedAtMs);
  return (elapsedMs % clampedIntervalMs) / clampedIntervalMs;
}

export function nextPageIndex(current: number, pageCount: number): number {
  if (pageCount <= 1) return 0;
  const normalized = ((current % pageCount) + pageCount) % pageCount;
  return (normalized + 1) % pageCount;
}

export function previousPageIndex(current: number, pageCount: number): number {
  if (pageCount <= 1) return 0;
  const normalized = ((current % pageCount) + pageCount) % pageCount;
  return (normalized - 1 + pageCount) % pageCount;
}

/**
 * Smooth, bounded OLED burn-in protection pixel shift along a Lissajous curve.
 * Stays strictly within [-maxOffsetPx, +maxOffsetPx] on both axes and distributes
 * dwell time across all four quadrants without clipping.
 */
export function computePixelShiftOffset(
  nowMs: number,
  startedAtMs: number,
  maxOffsetPx: number,
  intervalSec = DEFAULT_PIXEL_SHIFT_INTERVAL_SEC,
  enabled = true,
  prefersReducedMotion = false,
): PixelOffset {
  if (!enabled || prefersReducedMotion) {
    return { x: 0, y: 0 };
  }
  const clampedOffset = clampPixelShiftOffset(maxOffsetPx);
  if (clampedOffset <= 0) {
    return { x: 0, y: 0 };
  }
  const clampedIntervalSec = clampPixelShiftInterval(intervalSec);
  const elapsedSec = Math.max(0, (nowMs - startedAtMs) / 1000);
  const phase = (elapsedSec / clampedIntervalSec) * 2 * Math.PI;
  const rawX = Math.sin(phase) * clampedOffset;
  const rawY = Math.cos(phase * 0.5) * clampedOffset;
  const x = Math.round(rawX * 100) / 100;
  const y = Math.round(rawY * 100) / 100;
  return {
    x: Object.is(x, -0) ? 0 : x,
    y: Object.is(y, -0) ? 0 : y,
  };
}

/**
 * Evaluates whether local time (hour:minute) falls within the dim schedule.
 * Supports both same-day (13:00-15:00) and overnight (23:00-06:00) ranges.
 */
export function isWithinDimSchedule(hour: number, minute: number, schedule: DimSchedule): boolean {
  if (!schedule.isEnabled) return false;
  const startMinutes = schedule.startHour * 60 + schedule.startMinute;
  const endMinutes = schedule.endHour * 60 + schedule.endMinute;
  if (startMinutes === endMinutes) return false;

  const currentMinutes = clampInt(hour, 0, 23, 0) * 60 + clampInt(minute, 0, 59, 0);
  if (startMinutes < endMinutes) {
    return currentMinutes >= startMinutes && currentMinutes < endMinutes;
  }
  return currentMinutes >= startMinutes || currentMinutes < endMinutes;
}

export function evaluateKioskDisplayState(params: {
  now: Date;
  startedAtMs: number;
  pageCount: number;
  settings: KioskSettings;
  interaction: KioskInteractionState;
  prefersReducedMotion?: boolean;
}): KioskDisplayState {
  const { now, startedAtMs, pageCount, settings, interaction, prefersReducedMotion = false } = params;
  const nowMs = now.getTime();
  const safePageCount = Math.max(1, pageCount);
  const clampedPage = clampInt(interaction.pageIndex, 0, safePageCount - 1, 0);

  if (!settings.isEnabled) {
    return {
      pageIndex: clampedPage,
      cycleProgress: 0,
      pixelOffset: { x: 0, y: 0 },
      isDimmed: false,
      contentOpacity: 1,
      isCyclingPaused: true,
    };
  }

  const effectivelyPaused =
    interaction.isCyclingPaused ||
    interaction.mode === "settings" ||
    interaction.inspectedCardId !== null;

  const pageIndex = effectivelyPaused
    ? clampedPage
    : computeActivePageIndex(
        nowMs,
        interaction.cycleAnchorMs,
        safePageCount,
        settings.pageCycleIntervalSec,
        clampedPage,
      );

  const cycleProgress = effectivelyPaused
    ? 0
    : computeCycleProgress(nowMs, interaction.cycleAnchorMs, safePageCount, settings.pageCycleIntervalSec);

  const pixelOffset = computePixelShiftOffset(
    nowMs,
    startedAtMs,
    settings.pixelShiftMaxOffsetPx,
    settings.pixelShiftIntervalSec,
    settings.pixelShiftEnabled,
    prefersReducedMotion,
  );

  const wakeActive =
    interaction.wakeOverrideUntilMs !== null && nowMs < interaction.wakeOverrideUntilMs;
  const scheduledDim = isWithinDimSchedule(now.getHours(), now.getMinutes(), settings.dimSchedule);
  const isDimmed =
    interaction.mode === "view" &&
    interaction.inspectedCardId === null &&
    (interaction.manualDimOverride || (scheduledDim && !wakeActive));

  return {
    pageIndex,
    cycleProgress,
    pixelOffset,
    isDimmed,
    contentOpacity: isDimmed ? clampDimmedOpacity(settings.dimSchedule.dimmedOpacity) : 1,
    isCyclingPaused: effectivelyPaused,
  };
}

/**
 * Builds deterministic kiosk wall pages from a DashboardConfiguration.
 */
export function buildKioskPages(config: DashboardConfiguration, maxCardsPerPage?: number): KioskPage[] {
  const byId = new Map<string, DashboardCard>();
  for (const card of config.cards) {
    byId.set(card.id, card);
  }

  const sections = orderedSections(config);
  const pages: KioskPage[] = [];

  for (const section of sections) {
    const sectionCards: DashboardCard[] = [];
    for (const cardId of section.cardIDs) {
      const card = byId.get(cardId);
      if (card) sectionCards.push(card);
    }
    if (sectionCards.length === 0) continue;

    if (
      typeof maxCardsPerPage === "number" &&
      Number.isInteger(maxCardsPerPage) &&
      maxCardsPerPage > 0 &&
      sectionCards.length > maxCardsPerPage
    ) {
      const totalChunks = Math.ceil(sectionCards.length / maxCardsPerPage);
      for (let i = 0; i < totalChunks; i += 1) {
        const slice = sectionCards.slice(i * maxCardsPerPage, (i + 1) * maxCardsPerPage);
        pages.push({
          id: `${section.id}-p${i + 1}`,
          title: totalChunks > 1 ? `${section.title} (${i + 1}/${totalChunks})` : section.title,
          cards: slice,
        });
      }
    } else {
      pages.push({
        id: section.id,
        title: section.title,
        cards: sectionCards,
      });
    }
  }

  if (pages.length === 0) {
    pages.push({
      id: "empty",
      title: config.title,
      cards: [],
    });
  }

  return pages;
}

export function createInitialInteractionState(nowMs: number): KioskInteractionState {
  return {
    mode: "view",
    pageIndex: 0,
    focusedCardIndex: null,
    inspectedCardId: null,
    isCyclingPaused: false,
    cycleAnchorMs: nowMs,
    wakeOverrideUntilMs: null,
    manualDimOverride: false,
    hudVisibleUntilMs: nowMs + 6000,
  };
}

/**
 * Spatial grid focus movement for TV D-pad and keyboard arrow navigation.
 */
export function moveCardFocus(
  currentIndex: number | null,
  direction: "up" | "down" | "left" | "right",
  cardCount: number,
  columns: number,
): { nextIndex: number | null; edge: "none" | "left" | "right" } {
  if (cardCount <= 0) {
    return { nextIndex: null, edge: "none" };
  }
  const cols = Math.max(1, Math.min(4, Math.trunc(columns || 1)));
  if (currentIndex === null) {
    return { nextIndex: 0, edge: "none" };
  }

  const idx = clampInt(currentIndex, 0, cardCount - 1, 0);
  const col = idx % cols;

  switch (direction) {
    case "left":
      if (col === 0) return { nextIndex: idx, edge: "left" };
      return { nextIndex: idx - 1, edge: "none" };
    case "right":
      if (col === cols - 1 || idx === cardCount - 1) return { nextIndex: idx, edge: "right" };
      return { nextIndex: idx + 1, edge: "none" };
    case "up": {
      const target = idx - cols;
      return { nextIndex: target >= 0 ? target : idx, edge: "none" };
    }
    case "down": {
      const target = idx + cols;
      if (target < cardCount) return { nextIndex: target, edge: "none" };
      const currentRow = Math.floor(idx / cols);
      const lastRow = Math.floor((cardCount - 1) / cols);
      if (currentRow < lastRow) return { nextIndex: cardCount - 1, edge: "none" };
      return { nextIndex: idx, edge: "none" };
    }
  }
}

/**
 * Pure reducer handling TV remote D-pad and desktop keyboard navigation.
 */
export function reduceKioskKeyAction(
  current: KioskInteractionState,
  event: KioskKeyEvent,
  context: {
    nowMs: number;
    pages: readonly KioskPage[];
    columns: number;
    settings: KioskSettings;
    activePageIndex: number;
  },
): KioskKeyReduction {
  if (event.ctrlKey || event.metaKey || event.altKey) {
    return { state: current, handled: false, requestRefresh: false, requestFullscreenToggle: false };
  }

  const pageCount = Math.max(1, context.pages.length);
  const activePage = clampInt(context.activePageIndex, 0, pageCount - 1, 0);
  const cardsOnPage = context.pages[activePage]?.cards ?? [];
  const wakeUntil = context.nowMs + context.settings.wakeOverrideDurationSec * 1000;
  const hudUntil = context.nowMs + 6000;

  const base: KioskInteractionState = {
    ...current,
    pageIndex: activePage,
    wakeOverrideUntilMs: wakeUntil,
    manualDimOverride: false,
    hudVisibleUntilMs: hudUntil,
  };

  const key = event.key;
  const code = event.code ?? "";
  const keyCode = event.keyCode ?? 0;

  const isBack =
    key === "Escape" ||
    key === "Backspace" ||
    key === "BrowserBack" ||
    key === "GoBack" ||
    keyCode === 4 ||
    keyCode === 461 ||
    keyCode === 10009;

  if (isBack) {
    if (current.inspectedCardId !== null) {
      return {
        state: { ...base, inspectedCardId: null, cycleAnchorMs: context.nowMs },
        handled: true,
        requestRefresh: false,
        requestFullscreenToggle: false,
      };
    }
    if (current.mode === "settings") {
      return {
        state: { ...base, mode: "view", cycleAnchorMs: context.nowMs },
        handled: true,
        requestRefresh: false,
        requestFullscreenToggle: false,
      };
    }
    if (current.focusedCardIndex !== null) {
      return {
        state: { ...base, focusedCardIndex: null },
        handled: true,
        requestRefresh: false,
        requestFullscreenToggle: false,
      };
    }
    return { state: base, handled: false, requestRefresh: false, requestFullscreenToggle: false };
  }

  const isSettingsToggle = key === "s" || key === "S" || key === "," || key === "ContextMenu" || key === "Menu";
  if (isSettingsToggle) {
    const nextMode: KioskMode = current.mode === "settings" ? "view" : "settings";
    return {
      state: {
        ...base,
        mode: nextMode,
        inspectedCardId: null,
        cycleAnchorMs: context.nowMs,
      },
      handled: true,
      requestRefresh: false,
      requestFullscreenToggle: false,
    };
  }

  if (current.mode === "settings") {
    return { state: base, handled: false, requestRefresh: false, requestFullscreenToggle: false };
  }

  if (key === "f" || key === "F") {
    return { state: base, handled: true, requestRefresh: false, requestFullscreenToggle: true };
  }

  if (key === "r" || key === "R") {
    return { state: base, handled: true, requestRefresh: true, requestFullscreenToggle: false };
  }

  if (key === "d" || key === "D") {
    return {
      state: { ...base, manualDimOverride: !current.manualDimOverride },
      handled: true,
      requestRefresh: false,
      requestFullscreenToggle: false,
    };
  }

  if (key === "p" || key === "P" || key === "MediaPlayPause" || (key === " " && current.focusedCardIndex === null)) {
    return {
      state: {
        ...base,
        isCyclingPaused: !current.isCyclingPaused,
        cycleAnchorMs: context.nowMs,
      },
      handled: true,
      requestRefresh: false,
      requestFullscreenToggle: false,
    };
  }

  const isNextPageKey =
    key === "PageDown" ||
    key === "MediaTrackNext" ||
    key === "ChannelUp" ||
    keyCode === 427;
  if (isNextPageKey) {
    return {
      state: {
        ...base,
        pageIndex: nextPageIndex(activePage, pageCount),
        focusedCardIndex: null,
        inspectedCardId: null,
        cycleAnchorMs: context.nowMs,
      },
      handled: true,
      requestRefresh: false,
      requestFullscreenToggle: false,
    };
  }

  const isPrevPageKey =
    key === "PageUp" ||
    key === "MediaTrackPrevious" ||
    key === "ChannelDown" ||
    keyCode === 428;
  if (isPrevPageKey) {
    return {
      state: {
        ...base,
        pageIndex: previousPageIndex(activePage, pageCount),
        focusedCardIndex: null,
        inspectedCardId: null,
        cycleAnchorMs: context.nowMs,
      },
      handled: true,
      requestRefresh: false,
      requestFullscreenToggle: false,
    };
  }

  if (key === "ArrowRight" || key === "ArrowLeft" || key === "ArrowUp" || key === "ArrowDown") {
    if (current.focusedCardIndex === null && (key === "ArrowRight" || key === "ArrowLeft")) {
      if (pageCount > 1) {
        return {
          state: {
            ...base,
            pageIndex: key === "ArrowRight" ? nextPageIndex(activePage, pageCount) : previousPageIndex(activePage, pageCount),
            focusedCardIndex: null,
            cycleAnchorMs: context.nowMs,
          },
          handled: true,
          requestRefresh: false,
          requestFullscreenToggle: false,
        };
      }
      return {
        state: { ...base, focusedCardIndex: cardsOnPage.length > 0 ? 0 : null },
        handled: true,
        requestRefresh: false,
        requestFullscreenToggle: false,
      };
    }

    const dir =
      key === "ArrowRight" ? "right" : key === "ArrowLeft" ? "left" : key === "ArrowUp" ? "up" : "down";
    const move = moveCardFocus(current.focusedCardIndex, dir, cardsOnPage.length, context.columns);
    if (move.edge === "right" && pageCount > 1) {
      return {
        state: {
          ...base,
          pageIndex: nextPageIndex(activePage, pageCount),
          focusedCardIndex: 0,
          cycleAnchorMs: context.nowMs,
        },
        handled: true,
        requestRefresh: false,
        requestFullscreenToggle: false,
      };
    }
    if (move.edge === "left" && pageCount > 1) {
      const prevIdx = previousPageIndex(activePage, pageCount);
      const prevCount = context.pages[prevIdx]?.cards.length ?? 0;
      return {
        state: {
          ...base,
          pageIndex: prevIdx,
          focusedCardIndex: prevCount > 0 ? prevCount - 1 : null,
          cycleAnchorMs: context.nowMs,
        },
        handled: true,
        requestRefresh: false,
        requestFullscreenToggle: false,
      };
    }
    return {
      state: { ...base, focusedCardIndex: move.nextIndex },
      handled: true,
      requestRefresh: false,
      requestFullscreenToggle: false,
    };
  }

  const isSelect = key === "Enter" || key === "Select" || code === "NumpadEnter" || key === " ";
  if (isSelect) {
    if (current.inspectedCardId !== null) {
      return {
        state: { ...base, inspectedCardId: null, cycleAnchorMs: context.nowMs },
        handled: true,
        requestRefresh: false,
        requestFullscreenToggle: false,
      };
    }
    if (current.focusedCardIndex !== null) {
      const card = cardsOnPage[current.focusedCardIndex];
      if (card) {
        return {
          state: { ...base, inspectedCardId: card.id, cycleAnchorMs: context.nowMs },
          handled: true,
          requestRefresh: false,
          requestFullscreenToggle: false,
        };
      }
    }
    return {
      state: { ...base, focusedCardIndex: cardsOnPage.length > 0 ? 0 : null },
      handled: true,
      requestRefresh: false,
      requestFullscreenToggle: false,
    };
  }

  if (/^[1-9]$/.test(key)) {
    const target = Number(key) - 1;
    if (target < pageCount) {
      return {
        state: {
          ...base,
          pageIndex: target,
          focusedCardIndex: null,
          inspectedCardId: null,
          cycleAnchorMs: context.nowMs,
        },
        handled: true,
        requestRefresh: false,
        requestFullscreenToggle: false,
      };
    }
  }

  return { state: base, handled: false, requestRefresh: false, requestFullscreenToggle: false };
}

/**
 * Mirrors DashboardViewEditPolicy.preventsIdleSleep:
 * only keep the screen awake in active, visible View mode.
 */
export function shouldHoldWakeLock(params: {
  mode: KioskMode;
  documentVisible: boolean;
  kioskEnabled: boolean;
}): boolean {
  return params.kioskEnabled && params.mode === "view" && params.documentVisible;
}
