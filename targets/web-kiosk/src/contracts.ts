/**
 * Miradita provider-neutral JSON contracts for the browser wall kiosk target.
 *
 * Maintains parity with:
 * - Sources/DashboardCore/DashboardConfiguration.swift
 * - Sources/DashboardCore/WidgetContract.swift
 * - Sources/DashboardCore/Models.swift
 * - services/miradita-worker/src/worker.mjs (/v1/eink-snapshot)
 */

export const DASHBOARD_CONFIG_MAX_BYTES = 262_144;
export const EINK_SNAPSHOT_MAX_BYTES = 131_072;
export const WIDGET_SNAPSHOTS_MAX_BYTES = 524_288;
export const MAX_CARDS = 32;
export const MAX_SECTIONS = 32;
export const MAX_FIELD_KEYS = 32;
export const MAX_EINK_HOSTS = 64;
export const DEFAULT_STALE_AFTER_SECONDS = 180;
export const FUTURE_CLOCK_SKEW_SECONDS = 60;

export type CardDensity = "compact" | "standard" | "detailed";
export type VisualDensity = "compact" | "standard" | "comfortable";
export type WidgetSize = "small" | "medium" | "large";
export type AppearanceBackground = "system" | "midnight" | "slate";
export type AppearanceAccent = "system" | "blue" | "teal" | "purple";
export type SourceProvenance = "live" | "fixture" | "synthetic";
export type WidgetFamily =
  | "metrics"
  | "statistics"
  | "list"
  | "health"
  | "gauges"
  | "timeSeries"
  | "unsupported";
export type HealthState = "healthy" | "warning" | "critical" | "unknown";
export type HostState = "up" | "down" | "paused" | "pending" | "unknown";
export type WidgetIssue = "unavailable" | "authentication" | "unsupported";

export interface DashboardAppearance {
  background: AppearanceBackground;
  accent: AppearanceAccent;
}

export interface HostChartSelection {
  seriesID: string;
}

export interface DashboardCardBinding {
  source: string;
  hostId?: string;
  fieldKeys?: string[];
  fieldLabels?: Record<string, string>;
}

export interface DashboardCard {
  id: string;
  type: string;
  title?: string;
  binding: DashboardCardBinding;
  chart?: HostChartSelection;
  size?: WidgetSize;
  compact?: boolean;
  density?: CardDensity;
  capability?: string;
  notice?: string;
}

export interface DashboardSection {
  id: string;
  title: string;
  cardIDs: string[];
}

export interface DashboardConfiguration {
  version: number;
  title: string;
  columns: number;
  visualDensity?: VisualDensity;
  appearance?: DashboardAppearance;
  screenPaging?: boolean;
  cards: DashboardCard[];
  sections?: DashboardSection[];
}

export interface WidgetGridSpan {
  columns: number;
  rows: number;
}

export interface WidgetConfig {
  id: string;
  title: string;
  family: WidgetFamily;
  source: string;
  provenance: SourceProvenance;
  staleAfter: number;
}

export type StatisticValue =
  | { kind: "number"; value: number }
  | { kind: "text"; value: string }
  | { kind: "boolean"; value: boolean }
  | { kind: "missing" };

export interface Statistic {
  id: string;
  label: string;
  value: StatisticValue;
  unit: string;
}

export interface StatusItem {
  id: string;
  title: string;
  detail: string;
  state: string;
}

export interface HealthItem {
  id: string;
  title: string;
  detail: string;
  state: HealthState;
}

export interface GaugeItem {
  id: string;
  title: string;
  value: number | null;
  unit: string;
  minimum: number;
  maximum: number;
}

export interface TimeSeriesPoint {
  date: string;
  value: number;
  segment: number;
}

export interface TimeSeriesItem {
  id: string;
  title: string;
  unit: string;
  points: TimeSeriesPoint[];
}

export interface MetricPoint {
  date: string;
  cpu: number | null;
  memory: number | null;
}

export interface HostSnapshot {
  id: string;
  name: string;
  status: HostState;
  sampledAt: string | null;
  cpu: number | null;
  memory: number | null;
  disk: number | null;
  temp: number | null;
  bytesPerSecond: number | null;
  uptimeSeconds: number | null;
  loadAverage: number[] | null;
  history: MetricPoint[];
}

export type WidgetValue =
  | { family: "metrics"; hosts: HostSnapshot[] }
  | { family: "statistics"; items: Statistic[] }
  | { family: "list"; items: StatusItem[] }
  | { family: "health"; items: HealthItem[] }
  | { family: "gauges"; items: GaugeItem[] }
  | { family: "timeSeries"; items: TimeSeriesItem[] }
  | { family: "unsupported"; message: string };

export interface WidgetFailedResponse {
  issue: WidgetIssue;
  reason: string | null;
  receivedAt: string;
  source: string;
}

export interface WidgetSnapshot {
  config: WidgetConfig;
  value: WidgetValue;
  sampledAt: string | null;
  issue: WidgetIssue | null;
  sourceIsStale: boolean;
  fieldNotices: Record<string, string>;
  failedResponse: WidgetFailedResponse | null;
}

export interface EinkHostSnapshot {
  id: string;
  name: string;
  status: HostState;
  cpu: number | null;
  mem: number | null;
  disk: number | null;
  temp: number | null;
  updated: string | null;
}

export interface EinkSnapshotPayload {
  v: 1;
  provenance: string;
  synthetic: boolean;
  scenario: string | null;
  ts: string;
  stale: boolean;
  hosts: EinkHostSnapshot[];
}

export class ContractError extends Error {
  readonly code: "invalid" | "tooLarge";

  constructor(code: "invalid" | "tooLarge", message: string) {
    super(message);
    this.name = "ContractError";
    this.code = code;
  }
}

const VALID_DENSITIES: ReadonlySet<string> = new Set(["compact", "standard", "detailed"]);
const VALID_VISUAL_DENSITIES: ReadonlySet<string> = new Set(["compact", "standard", "comfortable"]);
const VALID_SIZES: ReadonlySet<string> = new Set(["small", "medium", "large"]);
const VALID_BACKGROUNDS: ReadonlySet<string> = new Set(["system", "midnight", "slate"]);
const VALID_ACCENTS: ReadonlySet<string> = new Set(["system", "blue", "teal", "purple"]);
const VALID_FAMILIES: ReadonlySet<string> = new Set([
  "metrics",
  "statistics",
  "list",
  "health",
  "gauges",
  "timeSeries",
  "unsupported",
]);
const VALID_HEALTH_STATES: ReadonlySet<string> = new Set(["healthy", "warning", "critical", "unknown"]);
const VALID_HOST_STATES: ReadonlySet<string> = new Set(["up", "down", "paused", "pending", "unknown"]);
const VALID_ISSUES: ReadonlySet<string> = new Set(["unavailable", "authentication", "unsupported"]);
const VALID_PROVENANCES: ReadonlySet<string> = new Set(["live", "fixture", "synthetic"]);

const utf8Encoder = new TextEncoder();

export function utf8ByteLength(text: string): number {
  return utf8Encoder.encode(text).byteLength;
}

function isPlainRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function finiteNumberOrNull(value: unknown): number | null {
  return typeof value === "number" && Number.isFinite(value) ? value : null;
}

export function normalizeHostState(raw: unknown): HostState {
  if (typeof raw === "string") {
    const normalized = raw.trim().toLowerCase();
    if (VALID_HOST_STATES.has(normalized)) {
      return normalized as HostState;
    }
  }
  return "unknown";
}

export function normalizeHealthState(raw: unknown): HealthState {
  if (typeof raw === "string") {
    const normalized = raw.trim().toLowerCase();
    if (VALID_HEALTH_STATES.has(normalized)) {
      return normalized as HealthState;
    }
  }
  return "unknown";
}

export function normalizeProvenance(raw: unknown): SourceProvenance {
  if (typeof raw === "string") {
    const normalized = raw.trim().toLowerCase();
    if (VALID_PROVENANCES.has(normalized)) {
      return normalized as SourceProvenance;
    }
  }
  return "live";
}

export function parseTimestampMs(raw: string | null | undefined): number | null {
  if (typeof raw !== "string") return null;
  const trimmed = raw.trim();
  if (!trimmed) return null;
  const normalized = trimmed.includes(" ") && !trimmed.includes("T") ? trimmed.replace(" ", "T") : trimmed;
  const ms = Date.parse(normalized);
  return Number.isFinite(ms) ? ms : null;
}

export function resolveCardDensity(card: Pick<DashboardCard, "density" | "compact">): CardDensity {
  if (card.density && VALID_DENSITIES.has(card.density)) {
    return card.density;
  }
  return card.compact === true ? "compact" : "standard";
}

export function resolveAppearance(config: DashboardConfiguration): DashboardAppearance {
  return {
    background: config.appearance?.background ?? "system",
    accent: config.appearance?.accent ?? "system",
  };
}

export function resolveVisualDensity(config: DashboardConfiguration): VisualDensity {
  return config.visualDensity ?? "standard";
}

export function orderedSections(config: DashboardConfiguration): DashboardSection[] {
  if (config.sections && config.sections.length > 0) {
    return config.sections;
  }
  return [
    {
      id: "dashboard",
      title: config.title,
      cardIDs: config.cards.map((card) => card.id),
    },
  ];
}

export function widgetGridSpan(size: WidgetSize | undefined, columns: number): WidgetGridSpan {
  const safeColumns = Math.max(1, Math.min(4, Math.trunc(columns || 1)));
  const wide = Math.min(2, safeColumns);
  switch (size) {
    case "medium":
      return { columns: wide, rows: 1 };
    case "large":
      return { columns: wide, rows: wide };
    case "small":
    default:
      return { columns: 1, rows: 1 };
  }
}

/**
 * Validates and normalizes a DashboardConfiguration from JSON text or parsed object.
 * Enforces Miradita payload bounds (256 KiB, version 1, 1..4 columns, <=32 unique cards/sections).
 */
export function parseDashboardConfiguration(input: string | unknown): DashboardConfiguration {
  let raw: unknown;
  if (typeof input === "string") {
    if (utf8ByteLength(input) > DASHBOARD_CONFIG_MAX_BYTES) {
      throw new ContractError("tooLarge", "Configuration exceeds the 256 KiB size limit.");
    }
    try {
      raw = JSON.parse(input);
    } catch {
      throw new ContractError("invalid", "Configuration is not valid JSON.");
    }
  } else {
    raw = input;
    const serialized = JSON.stringify(raw);
    if (typeof serialized !== "string" || utf8ByteLength(serialized) > DASHBOARD_CONFIG_MAX_BYTES) {
      throw new ContractError("tooLarge", "Configuration exceeds the 256 KiB size limit.");
    }
  }

  if (!isPlainRecord(raw)) {
    throw new ContractError("invalid", "Configuration must be a JSON object.");
  }

  if (raw.version !== 1) {
    throw new ContractError("invalid", "Configuration version must be 1.");
  }

  if (typeof raw.title !== "string" || raw.title.trim().length === 0 || raw.title.length > 120) {
    throw new ContractError("invalid", "Configuration title must be 1-120 non-blank characters.");
  }

  if (typeof raw.columns !== "number" || !Number.isInteger(raw.columns) || raw.columns < 1 || raw.columns > 4) {
    throw new ContractError("invalid", "Configuration columns must be an integer between 1 and 4.");
  }

  let visualDensity: VisualDensity | undefined;
  if (raw.visualDensity !== undefined && raw.visualDensity !== null) {
    if (typeof raw.visualDensity !== "string" || !VALID_VISUAL_DENSITIES.has(raw.visualDensity)) {
      throw new ContractError("invalid", "Invalid visualDensity value.");
    }
    visualDensity = raw.visualDensity as VisualDensity;
  }

  let appearance: DashboardAppearance | undefined;
  if (raw.appearance !== undefined && raw.appearance !== null) {
    if (!isPlainRecord(raw.appearance)) {
      throw new ContractError("invalid", "Invalid appearance object.");
    }
    const bg = raw.appearance.background ?? "system";
    const accent = raw.appearance.accent ?? "system";
    if (typeof bg !== "string" || !VALID_BACKGROUNDS.has(bg)) {
      throw new ContractError("invalid", "Invalid appearance background.");
    }
    if (typeof accent !== "string" || !VALID_ACCENTS.has(accent)) {
      throw new ContractError("invalid", "Invalid appearance accent.");
    }
    appearance = {
      background: bg as AppearanceBackground,
      accent: accent as AppearanceAccent,
    };
  }

  let screenPaging: boolean | undefined;
  if (raw.screenPaging !== undefined && raw.screenPaging !== null) {
    if (typeof raw.screenPaging !== "boolean") {
      throw new ContractError("invalid", "screenPaging must be a boolean.");
    }
    screenPaging = raw.screenPaging;
  }

  if (!Array.isArray(raw.cards) || raw.cards.length > MAX_CARDS) {
    throw new ContractError("invalid", `Configuration must contain an array of at most ${MAX_CARDS} cards.`);
  }

  const cardIdSet = new Set<string>();
  const cards: DashboardCard[] = [];

  for (const entry of raw.cards) {
    if (!isPlainRecord(entry)) {
      throw new ContractError("invalid", "Each card must be a JSON object.");
    }
    if (typeof entry.id !== "string" || entry.id.length === 0 || entry.id.length > 80 || cardIdSet.has(entry.id)) {
      throw new ContractError("invalid", "Card IDs must be unique and 1-80 characters.");
    }
    cardIdSet.add(entry.id);

    if (typeof entry.type !== "string" || entry.type.length === 0 || entry.type.length > 80) {
      throw new ContractError("invalid", "Card type must be 1-80 characters.");
    }

    if (entry.title !== undefined && entry.title !== null) {
      if (typeof entry.title !== "string" || entry.title.length > 120) {
        throw new ContractError("invalid", "Card title must be at most 120 characters.");
      }
    }

    if (entry.notice !== undefined && entry.notice !== null) {
      if (typeof entry.notice !== "string" || entry.notice.length > 500) {
        throw new ContractError("invalid", "Card notice must be at most 500 characters.");
      }
    }

    if (entry.capability !== undefined && entry.capability !== null) {
      if (typeof entry.capability !== "string" || entry.capability.trim().length === 0 || entry.capability.length > 80) {
        throw new ContractError("invalid", "Card capability must be non-blank and at most 80 characters.");
      }
    }

    if (entry.density !== undefined && entry.density !== null) {
      if (typeof entry.density !== "string" || !VALID_DENSITIES.has(entry.density)) {
        throw new ContractError("invalid", "Invalid card density.");
      }
    }

    if (entry.compact !== undefined && entry.compact !== null && typeof entry.compact !== "boolean") {
      throw new ContractError("invalid", "Card compact flag must be a boolean.");
    }

    if (entry.size !== undefined && entry.size !== null) {
      if (typeof entry.size !== "string" || !VALID_SIZES.has(entry.size)) {
        throw new ContractError("invalid", "Invalid card size.");
      }
    }

    let chart: HostChartSelection | undefined;
    if (entry.chart !== undefined && entry.chart !== null) {
      if (
        !isPlainRecord(entry.chart) ||
        typeof entry.chart.seriesID !== "string" ||
        entry.chart.seriesID.trim().length === 0 ||
        entry.chart.seriesID.length > 512
      ) {
        throw new ContractError("invalid", "Invalid card chart selection.");
      }
      chart = { seriesID: entry.chart.seriesID };
    }

    if (!isPlainRecord(entry.binding)) {
      throw new ContractError("invalid", "Card binding must be an object.");
    }
    if (typeof entry.binding.source !== "string" || entry.binding.source.length === 0 || entry.binding.source.length > 120) {
      throw new ContractError("invalid", "Card binding.source must be 1-120 characters.");
    }
    if (entry.binding.hostId !== undefined && entry.binding.hostId !== null) {
      if (typeof entry.binding.hostId !== "string" || entry.binding.hostId.length > 120) {
        throw new ContractError("invalid", "Card binding.hostId must be at most 120 characters.");
      }
    }
    if (entry.type === "hostChart") {
      if (!chart || typeof entry.binding.hostId !== "string" || entry.binding.hostId.trim().length === 0) {
        throw new ContractError("invalid", "hostChart cards require chart.seriesID and non-blank binding.hostId.");
      }
    }

    let fieldKeys: string[] | undefined;
    if (entry.binding.fieldKeys !== undefined && entry.binding.fieldKeys !== null) {
      if (!Array.isArray(entry.binding.fieldKeys) || entry.binding.fieldKeys.length > MAX_FIELD_KEYS) {
        throw new ContractError("invalid", "Card binding.fieldKeys must have at most 32 entries.");
      }
      const seenKeys = new Set<string>();
      fieldKeys = [];
      for (const k of entry.binding.fieldKeys) {
        if (typeof k !== "string" || k.length === 0 || k.length > 120 || seenKeys.has(k)) {
          throw new ContractError("invalid", "Card binding.fieldKeys entries must be unique 1-120 character strings.");
        }
        seenKeys.add(k);
        fieldKeys.push(k);
      }
    }

    let fieldLabels: Record<string, string> | undefined;
    if (entry.binding.fieldLabels !== undefined && entry.binding.fieldLabels !== null) {
      if (!isPlainRecord(entry.binding.fieldLabels)) {
        throw new ContractError("invalid", "Card binding.fieldLabels must be an object.");
      }
      const entries = Object.entries(entry.binding.fieldLabels);
      if (entries.length > MAX_FIELD_KEYS) {
        throw new ContractError("invalid", "Card binding.fieldLabels must have at most 32 entries.");
      }
      fieldLabels = {};
      for (const [k, v] of entries) {
        if (k.length === 0 || k.length > 120 || typeof v !== "string" || v.length > 120) {
          throw new ContractError("invalid", "Invalid fieldLabels entry.");
        }
        if (fieldKeys && !fieldKeys.includes(k)) {
          throw new ContractError("invalid", `fieldLabels key "${k}" is not present in fieldKeys.`);
        }
        fieldLabels[k] = v;
      }
    }

    const binding: DashboardCardBinding = { source: entry.binding.source };
    if (typeof entry.binding.hostId === "string") binding.hostId = entry.binding.hostId;
    if (fieldKeys) binding.fieldKeys = fieldKeys;
    if (fieldLabels) binding.fieldLabels = fieldLabels;

    const card: DashboardCard = {
      id: entry.id,
      type: entry.type,
      binding,
      density: resolveCardDensity({
        density: entry.density as CardDensity | undefined,
        compact: entry.compact as boolean | undefined,
      }),
    };
    if (typeof entry.title === "string") card.title = entry.title;
    if (typeof entry.notice === "string") card.notice = entry.notice;
    if (typeof entry.capability === "string") card.capability = entry.capability;
    if (typeof entry.size === "string") card.size = entry.size as WidgetSize;
    if (chart) card.chart = chart;
    cards.push(card);
  }

  let sections: DashboardSection[] | undefined;
  if (raw.sections !== undefined && raw.sections !== null) {
    if (!Array.isArray(raw.sections) || raw.sections.length > MAX_SECTIONS) {
      throw new ContractError("invalid", `Configuration supports at most ${MAX_SECTIONS} sections.`);
    }
    const sectionIds = new Set<string>();
    const referencedCardIds: string[] = [];
    sections = [];
    for (const sec of raw.sections) {
      if (!isPlainRecord(sec)) {
        throw new ContractError("invalid", "Each section must be an object.");
      }
      if (
        typeof sec.id !== "string" ||
        sec.id.trim().length === 0 ||
        sec.id.length > 80 ||
        sectionIds.has(sec.id)
      ) {
        throw new ContractError("invalid", "Section IDs must be unique, non-blank, and <=80 characters.");
      }
      sectionIds.add(sec.id);

      if (typeof sec.title !== "string" || sec.title.trim().length === 0 || sec.title.length > 120) {
        throw new ContractError("invalid", "Section titles must be non-blank and <=120 characters.");
      }

      if (!Array.isArray(sec.cardIDs) || sec.cardIDs.length > MAX_CARDS) {
        throw new ContractError("invalid", "Section cardIDs must be an array of at most 32 IDs.");
      }
      const cardIDs: string[] = [];
      for (const cid of sec.cardIDs) {
        if (typeof cid !== "string") {
          throw new ContractError("invalid", "Section cardIDs must be strings.");
        }
        cardIDs.push(cid);
        referencedCardIds.push(cid);
      }
      sections.push({ id: sec.id, title: sec.title, cardIDs });
    }

    const refSet = new Set(referencedCardIds);
    if (referencedCardIds.length !== cards.length || refSet.size !== cardIdSet.size) {
      throw new ContractError("invalid", "Sections must reference every configured card exactly once.");
    }
    for (const id of refSet) {
      if (!cardIdSet.has(id)) {
        throw new ContractError("invalid", `Section references unknown card "${id}".`);
      }
    }
  }

  const config: DashboardConfiguration = {
    version: 1,
    title: raw.title,
    columns: raw.columns,
    cards,
  };
  if (visualDensity) config.visualDensity = visualDensity;
  if (appearance) config.appearance = appearance;
  if (screenPaging !== undefined) config.screenPaging = screenPaging;
  if (sections) config.sections = sections;

  return config;
}

/**
 * Selects and labels statistics according to a card binding without ever turning
 * missing fields into zero.
 */
export function selectCardStatistics(card: DashboardCard, statistics: readonly Statistic[]): Statistic[] {
  const keys = card.binding.fieldKeys ?? statistics.map((s) => s.id);
  const byId = new Map<string, Statistic>();
  for (const stat of statistics) {
    if (!byId.has(stat.id)) {
      byId.set(stat.id, stat);
    }
  }
  return keys.map((key) => {
    const stat = byId.get(key);
    return {
      id: key,
      label: card.binding.fieldLabels?.[key] ?? stat?.label ?? key,
      value: stat?.value ?? { kind: "missing" },
      unit: stat?.unit ?? "",
    };
  });
}

export function parseStatisticValue(raw: unknown): StatisticValue {
  if (raw === null || raw === undefined) {
    return { kind: "missing" };
  }
  if (typeof raw === "boolean") {
    return { kind: "boolean", value: raw };
  }
  if (typeof raw === "number") {
    return Number.isFinite(raw) ? { kind: "number", value: raw } : { kind: "missing" };
  }
  if (typeof raw === "string") {
    return { kind: "text", value: raw };
  }
  if (isPlainRecord(raw) && typeof raw.kind === "string") {
    if (raw.kind === "missing") return { kind: "missing" };
    if (raw.kind === "boolean" && typeof raw.value === "boolean") return { kind: "boolean", value: raw.value };
    if (raw.kind === "number" && typeof raw.value === "number" && Number.isFinite(raw.value)) {
      return { kind: "number", value: raw.value };
    }
    if (raw.kind === "text" && typeof raw.value === "string") return { kind: "text", value: raw.value };
  }
  return { kind: "missing" };
}

export function formatStatisticValue(value: StatisticValue): string {
  switch (value.kind) {
    case "number": {
      const rounded = Math.round(value.value * 10) / 10;
      return Object.is(rounded, -0) ? "0" : rounded.toLocaleString("en-US", { maximumFractionDigits: 1 });
    }
    case "text":
      return value.value;
    case "boolean":
      return value.value ? "Yes" : "No";
    case "missing":
      return "Unavailable";
  }
}

/**
 * Computes visual fill fraction in [0, 1] for a gauge.
 * Returns null if the measured value is unavailable or range bounds are invalid.
 */
export function computeGaugeFraction(item: Pick<GaugeItem, "value" | "minimum" | "maximum">): number | null {
  if (item.value === null || !Number.isFinite(item.value)) return null;
  if (!Number.isFinite(item.minimum) || !Number.isFinite(item.maximum)) return null;
  const span = item.maximum - item.minimum;
  if (!Number.isFinite(span) || span <= 0) return null;
  if (item.value <= item.minimum) return 0;
  if (item.value >= item.maximum) return 1;
  return (item.value - item.minimum) / span;
}

function parseMetricPoint(raw: unknown): MetricPoint | null {
  if (!isPlainRecord(raw) || typeof raw.date !== "string" || parseTimestampMs(raw.date) === null) {
    return null;
  }
  return {
    date: raw.date,
    cpu: finiteNumberOrNull(raw.cpu),
    memory: finiteNumberOrNull(raw.memory),
  };
}

function parseHostSnapshot(raw: unknown): HostSnapshot | null {
  if (!isPlainRecord(raw) || typeof raw.id !== "string" || !raw.id || typeof raw.name !== "string") {
    return null;
  }
  const sampledAt =
    typeof raw.sampledAt === "string" && parseTimestampMs(raw.sampledAt) !== null
      ? raw.sampledAt
      : typeof raw.updated === "string" && parseTimestampMs(raw.updated) !== null
        ? raw.updated
        : null;
  const historyRaw = Array.isArray(raw.history) ? raw.history : [];
  const history: MetricPoint[] = [];
  for (const point of historyRaw) {
    const parsed = parseMetricPoint(point);
    if (parsed) history.push(parsed);
  }
  const loadAverage = Array.isArray(raw.loadAverage)
    ? raw.loadAverage.filter((n): n is number => typeof n === "number" && Number.isFinite(n))
    : null;

  return {
    id: raw.id,
    name: raw.name,
    status: normalizeHostState(raw.status),
    sampledAt,
    cpu: finiteNumberOrNull(raw.cpu),
    memory: finiteNumberOrNull(raw.memory ?? raw.mem),
    disk: finiteNumberOrNull(raw.disk),
    temp: finiteNumberOrNull(raw.temp),
    bytesPerSecond: finiteNumberOrNull(raw.bytesPerSecond),
    uptimeSeconds: finiteNumberOrNull(raw.uptimeSeconds),
    loadAverage: loadAverage && loadAverage.length > 0 ? loadAverage : null,
    history,
  };
}

function parseWidgetValue(rawValue: unknown, expectedFamily: WidgetFamily): WidgetValue {
  if (!isPlainRecord(rawValue)) {
    return { family: "unsupported", message: "Widget value payload is missing or invalid." };
  }
  const familyRaw = typeof rawValue.family === "string" ? rawValue.family : expectedFamily;
  if (!VALID_FAMILIES.has(familyRaw)) {
    return { family: "unsupported", message: `Unsupported widget family "${familyRaw}".` };
  }
  const family = familyRaw as WidgetFamily;

  switch (family) {
    case "metrics": {
      const list = Array.isArray(rawValue.hosts)
        ? rawValue.hosts
        : Array.isArray(rawValue.items)
          ? rawValue.items
          : [];
      const hosts: HostSnapshot[] = [];
      for (const h of list) {
        const parsed = parseHostSnapshot(h);
        if (parsed) hosts.push(parsed);
      }
      return { family: "metrics", hosts };
    }
    case "statistics": {
      const list = Array.isArray(rawValue.items) ? rawValue.items : [];
      const items: Statistic[] = [];
      for (const item of list) {
        if (!isPlainRecord(item) || typeof item.id !== "string" || typeof item.label !== "string") continue;
        items.push({
          id: item.id,
          label: item.label,
          value: parseStatisticValue(item.value),
          unit: typeof item.unit === "string" ? item.unit : "",
        });
      }
      return { family: "statistics", items };
    }
    case "list": {
      const list = Array.isArray(rawValue.items) ? rawValue.items : [];
      const items: StatusItem[] = [];
      for (const item of list) {
        if (!isPlainRecord(item) || typeof item.id !== "string" || typeof item.title !== "string") continue;
        items.push({
          id: item.id,
          title: item.title,
          detail: typeof item.detail === "string" ? item.detail : "",
          state: typeof item.state === "string" ? item.state : "Unknown",
        });
      }
      return { family: "list", items };
    }
    case "health": {
      const list = Array.isArray(rawValue.items) ? rawValue.items : [];
      const items: HealthItem[] = [];
      for (const item of list) {
        if (!isPlainRecord(item) || typeof item.id !== "string" || typeof item.title !== "string") continue;
        items.push({
          id: item.id,
          title: item.title,
          detail: typeof item.detail === "string" ? item.detail : "",
          state: normalizeHealthState(item.state),
        });
      }
      return { family: "health", items };
    }
    case "gauges": {
      const list = Array.isArray(rawValue.items) ? rawValue.items : [];
      const items: GaugeItem[] = [];
      for (const item of list) {
        if (!isPlainRecord(item) || typeof item.id !== "string" || typeof item.title !== "string") continue;
        const minimum = finiteNumberOrNull(item.minimum) ?? 0;
        const maximum = finiteNumberOrNull(item.maximum) ?? 100;
        items.push({
          id: item.id,
          title: item.title,
          value: finiteNumberOrNull(item.value),
          unit: typeof item.unit === "string" ? item.unit : "",
          minimum,
          maximum,
        });
      }
      return { family: "gauges", items };
    }
    case "timeSeries": {
      const list = Array.isArray(rawValue.items) ? rawValue.items : [];
      const items: TimeSeriesItem[] = [];
      for (const item of list) {
        if (!isPlainRecord(item) || typeof item.id !== "string" || typeof item.title !== "string") continue;
        const pointsRaw = Array.isArray(item.points) ? item.points : [];
        const points: TimeSeriesPoint[] = [];
        for (const p of pointsRaw) {
          if (
            isPlainRecord(p) &&
            typeof p.date === "string" &&
            parseTimestampMs(p.date) !== null &&
            typeof p.value === "number" &&
            Number.isFinite(p.value)
          ) {
            points.push({
              date: p.date,
              value: p.value,
              segment: typeof p.segment === "number" && Number.isInteger(p.segment) ? p.segment : 0,
            });
          }
        }
        items.push({
          id: item.id,
          title: item.title,
          unit: typeof item.unit === "string" ? item.unit : "",
          points,
        });
      }
      return { family: "timeSeries", items };
    }
    case "unsupported":
    default:
      return {
        family: "unsupported",
        message: typeof rawValue.message === "string" ? rawValue.message : "This widget has no renderer yet.",
      };
  }
}

export function parseWidgetSnapshot(raw: unknown): WidgetSnapshot {
  if (!isPlainRecord(raw) || !isPlainRecord(raw.config)) {
    throw new ContractError("invalid", "WidgetSnapshot requires a config object.");
  }
  const cfg = raw.config;
  if (typeof cfg.id !== "string" || !cfg.id || typeof cfg.title !== "string") {
    throw new ContractError("invalid", "WidgetConfig requires non-empty id and title.");
  }
  const family: WidgetFamily =
    typeof cfg.family === "string" && VALID_FAMILIES.has(cfg.family)
      ? (cfg.family as WidgetFamily)
      : "unsupported";
  const staleRaw = finiteNumberOrNull(cfg.staleAfter);
  const staleAfter = staleRaw !== null ? Math.max(0, staleRaw) : DEFAULT_STALE_AFTER_SECONDS;
  const config: WidgetConfig = {
    id: cfg.id,
    title: cfg.title,
    family,
    source: typeof cfg.source === "string" ? cfg.source : "",
    provenance: normalizeProvenance(cfg.provenance),
    staleAfter,
  };

  let value = parseWidgetValue(raw.value, family);
  let issue: WidgetIssue | null =
    typeof raw.issue === "string" && VALID_ISSUES.has(raw.issue) ? (raw.issue as WidgetIssue) : null;

  // Parity with WidgetSnapshot.init: family mismatch downgrades to unsupported.
  if (value.family !== config.family) {
    value = { family: "unsupported", message: `Unsupported value for ${config.title}` };
    issue = "unsupported";
  }

  const sampledAt =
    typeof raw.sampledAt === "string" && parseTimestampMs(raw.sampledAt) !== null ? raw.sampledAt : null;
  const sourceIsStale = raw.sourceIsStale === true;

  const fieldNotices: Record<string, string> = {};
  if (isPlainRecord(raw.fieldNotices)) {
    for (const [k, v] of Object.entries(raw.fieldNotices)) {
      if (typeof v === "string") fieldNotices[k] = v;
    }
  }

  let failedResponse: WidgetFailedResponse | null = null;
  if (isPlainRecord(raw.failedResponse)) {
    const fr = raw.failedResponse;
    if (
      typeof fr.issue === "string" &&
      VALID_ISSUES.has(fr.issue) &&
      typeof fr.receivedAt === "string" &&
      parseTimestampMs(fr.receivedAt) !== null
    ) {
      failedResponse = {
        issue: fr.issue as WidgetIssue,
        reason: typeof fr.reason === "string" ? fr.reason : null,
        receivedAt: fr.receivedAt,
        source: typeof fr.source === "string" ? fr.source : config.source,
      };
    }
  }

  return {
    config,
    value,
    sampledAt,
    issue,
    sourceIsStale,
    fieldNotices,
    failedResponse,
  };
}

export function parseWidgetSnapshots(input: string | unknown): WidgetSnapshot[] {
  let raw: unknown;
  if (typeof input === "string") {
    if (utf8ByteLength(input) > WIDGET_SNAPSHOTS_MAX_BYTES) {
      throw new ContractError("tooLarge", "Widget snapshots payload exceeds 512 KiB limit.");
    }
    try {
      raw = JSON.parse(input);
    } catch {
      throw new ContractError("invalid", "Widget snapshots payload is not valid JSON.");
    }
  } else {
    raw = input;
  }

  const list = Array.isArray(raw) ? raw : isPlainRecord(raw) && Array.isArray(raw.snapshots) ? raw.snapshots : null;
  if (!list) {
    throw new ContractError("invalid", "Expected a JSON array or { snapshots: [...] } envelope.");
  }
  if (list.length > MAX_CARDS * 2) {
    throw new ContractError("tooLarge", "Too many widget snapshots in payload.");
  }
  return list.map((item) => parseWidgetSnapshot(item));
}

/**
 * Parity with WidgetSnapshot.isStale(at:):
 * true when sourceIsStale, sampledAt is missing/invalid, future skew > 60s, or age >= staleAfter.
 */
export function isSnapshotStale(snapshot: WidgetSnapshot, nowMs: number): boolean {
  if (snapshot.sourceIsStale || snapshot.sampledAt === null) {
    return true;
  }
  const sampledMs = parseTimestampMs(snapshot.sampledAt);
  if (sampledMs === null) {
    return true;
  }
  const ageSeconds = (nowMs - sampledMs) / 1000;
  return ageSeconds < -FUTURE_CLOCK_SKEW_SECONDS || ageSeconds >= snapshot.config.staleAfter;
}

/**
 * Parity with WidgetSnapshot.failing(_:receivedAt:):
 * preserves last-known values and original source measurement timestamp while recording the refresh issue.
 */
export function retainSnapshotOnFailure(
  previous: WidgetSnapshot,
  issue: WidgetIssue,
  receivedAtIso: string,
  reason: string | null = null,
): WidgetSnapshot {
  return {
    ...previous,
    issue,
    failedResponse:
      previous.sampledAt === null
        ? previous.failedResponse
        : {
            issue,
            reason,
            receivedAt: receivedAtIso,
            source: previous.config.source,
          },
  };
}

/**
 * Parses and validates the compact `/v1/eink-snapshot` contract produced by miradita-worker.
 */
export function parseEinkSnapshot(input: string | unknown): EinkSnapshotPayload {
  let raw: unknown;
  if (typeof input === "string") {
    if (utf8ByteLength(input) > EINK_SNAPSHOT_MAX_BYTES) {
      throw new ContractError("tooLarge", "eink-snapshot payload exceeds 128 KiB limit.");
    }
    try {
      raw = JSON.parse(input);
    } catch {
      throw new ContractError("invalid", "eink-snapshot payload is not valid JSON.");
    }
  } else {
    raw = input;
  }

  if (!isPlainRecord(raw)) {
    throw new ContractError("invalid", "eink-snapshot must be a JSON object.");
  }
  if (raw.v !== 1) {
    throw new ContractError("invalid", "Unsupported eink-snapshot version; expected v: 1.");
  }
  if (typeof raw.ts !== "string" || parseTimestampMs(raw.ts) === null) {
    throw new ContractError("invalid", "eink-snapshot requires a valid ISO-8601 ts timestamp.");
  }
  if (typeof raw.stale !== "boolean") {
    throw new ContractError("invalid", "eink-snapshot requires a boolean stale field.");
  }
  if (!Array.isArray(raw.hosts) || raw.hosts.length > MAX_EINK_HOSTS) {
    throw new ContractError("invalid", `eink-snapshot hosts must be an array of at most ${MAX_EINK_HOSTS} hosts.`);
  }

  const hosts: EinkHostSnapshot[] = [];
  for (const h of raw.hosts) {
    if (!isPlainRecord(h) || typeof h.id !== "string" || !h.id || typeof h.name !== "string") {
      throw new ContractError("invalid", "Each eink-snapshot host requires string id and name.");
    }
    const updated =
      typeof h.updated === "string" && parseTimestampMs(h.updated) !== null ? h.updated : null;
    hosts.push({
      id: h.id,
      name: h.name,
      status: normalizeHostState(h.status),
      cpu: finiteNumberOrNull(h.cpu),
      mem: finiteNumberOrNull(h.mem),
      disk: finiteNumberOrNull(h.disk),
      temp: finiteNumberOrNull(h.temp),
      updated,
    });
  }

  return {
    v: 1,
    provenance: typeof raw.provenance === "string" && raw.provenance.trim() ? raw.provenance : "live",
    synthetic: raw.synthetic === true,
    scenario: typeof raw.scenario === "string" ? raw.scenario : null,
    ts: raw.ts,
    stale: raw.stale,
    hosts,
  };
}

/**
 * Projects a compact `/v1/eink-snapshot` payload into a provider-neutral Miradita WidgetSnapshot.
 */
export function einkSnapshotToWidgetSnapshot(
  payload: EinkSnapshotPayload,
  options: { id?: string; title?: string; source?: string; staleAfter?: number } = {},
): WidgetSnapshot {
  const hosts: HostSnapshot[] = payload.hosts.map((h) => ({
    id: h.id,
    name: h.name,
    status: h.status,
    sampledAt: h.updated ?? payload.ts,
    cpu: h.cpu,
    memory: h.mem,
    disk: h.disk,
    temp: h.temp,
    bytesPerSecond: null,
    uptimeSeconds: null,
    loadAverage: null,
    history: [],
  }));

  return {
    config: {
      id: options.id ?? "eink-hosts",
      title: options.title ?? "Systems",
      family: "metrics",
      source: options.source ?? (payload.synthetic ? "Synthetic /v1/eink-snapshot" : "/v1/eink-snapshot"),
      provenance: payload.synthetic || payload.provenance === "synthetic" ? "synthetic" : "live",
      staleAfter: options.staleAfter ?? DEFAULT_STALE_AFTER_SECONDS,
    },
    value: {
      family: "metrics",
      hosts,
    },
    sampledAt: payload.ts,
    issue: null,
    sourceIsStale: payload.stale,
    fieldNotices: {},
    failedResponse: null,
  };
}

export function defaultConfigurationForEink(title = "Wall Kiosk"): DashboardConfiguration {
  return {
    version: 1,
    title,
    columns: 2,
    visualDensity: "comfortable",
    appearance: { background: "midnight", accent: "teal" },
    screenPaging: false,
    cards: [
      {
        id: "eink-hosts",
        type: "hosts",
        title: "Systems",
        binding: { source: "miradita:eink-snapshot" },
        size: "large",
        density: "detailed",
      },
    ],
  };
}
