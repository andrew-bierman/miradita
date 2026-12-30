/**
 * Bounded, no-redirect HTTP client for Miradita web kiosk sources.
 *
 * Supports:
 * - Compact `/v1/eink-snapshot` feeds (miradita-worker & compatible hubs)
 * - Full `DashboardConfiguration` + `WidgetSnapshot[]` endpoints (or combined bundle JSON)
 * - Last-known sample retention and offline cache fallback on failure
 */

import type { DashboardConfiguration, WidgetIssue, WidgetSnapshot } from "./contracts.ts";
import {
  ContractError,
  DASHBOARD_CONFIG_MAX_BYTES,
  defaultConfigurationForEink,
  EINK_SNAPSHOT_MAX_BYTES,
  einkSnapshotToWidgetSnapshot,
  parseDashboardConfiguration,
  parseEinkSnapshot,
  parseWidgetSnapshots,
  retainSnapshotOnFailure,
  utf8ByteLength,
  WIDGET_SNAPSHOTS_MAX_BYTES,
} from "./contracts.ts";
import type { OfflineCacheStore, OriginCredentialVault } from "./offline-cache.ts";
import { validateEndpointUrl } from "./offline-cache.ts";

export type FetchLike = (input: string | URL | Request, init?: RequestInit) => Promise<Response>;

export interface FetchBundleResult {
  configuration: DashboardConfiguration;
  snapshots: WidgetSnapshot[];
  fromOfflineCache: boolean;
  cachedAt: string | null;
  issue: WidgetIssue | null;
  errorMessage: string | null;
}

export class BoundedHttpError extends Error {
  readonly kind: "unsafeUrl" | "redirect" | "auth" | "http" | "tooLarge" | "network" | "invalid";
  readonly status?: number;

  constructor(
    kind: "unsafeUrl" | "redirect" | "auth" | "http" | "tooLarge" | "network" | "invalid",
    message: string,
    status?: number,
  ) {
    super(message);
    this.name = "BoundedHttpError";
    this.kind = kind;
    this.status = status;
  }
}

/**
 * Fetches UTF-8 text from an endpoint while enforcing:
 * - URL validation (no embedded credentials, no fragments, HTTPS or local/LAN HTTP)
 * - No HTTP redirects (prevents leaking origin-scoped Authorization headers)
 * - Origin-scoped Authorization header from OriginCredentialVault
 * - Strict streaming byte limit (cancels stream immediately on overflow)
 */
export async function fetchBoundedText(params: {
  url: string;
  maxBytes: number;
  vault?: OriginCredentialVault;
  fetchImpl?: FetchLike;
  timeoutMs?: number;
}): Promise<string> {
  const validated = validateEndpointUrl(params.url);
  if (!validated) {
    throw new BoundedHttpError(
      "unsafeUrl",
      "Endpoint URL must use HTTPS (or local/LAN HTTP) without embedded credentials or fragments.",
    );
  }

  const fetchFn = params.fetchImpl ?? globalThis.fetch;
  const headers: Record<string, string> = {
    Accept: "application/json",
  };
  const auth = params.vault?.authorizationHeaderFor(validated.href);
  if (auth) {
    headers.Authorization = auth;
  }

  const controller = new AbortController();
  const timeoutMs = params.timeoutMs ?? 15_000;
  const timer = setTimeout(() => controller.abort(), timeoutMs);

  let response: Response;
  try {
    response = await fetchFn(validated.href, {
      method: "GET",
      headers,
      redirect: "manual",
      cache: "no-store",
      credentials: "omit",
      signal: controller.signal,
    });
  } catch (err) {
    clearTimeout(timer);
    if (err instanceof BoundedHttpError) throw err;
    throw new BoundedHttpError("network", "Could not reach Miradita endpoint.");
  }

  try {
    if (response.type === "opaqueredirect" || response.redirected || (response.status >= 300 && response.status < 400)) {
      throw new BoundedHttpError("redirect", "Redirects are rejected to protect origin-scoped credentials.", response.status);
    }
    if (response.status === 401 || response.status === 403) {
      throw new BoundedHttpError("auth", `Authentication required (HTTP ${response.status}).`, response.status);
    }
    if (response.status < 200 || response.status >= 300) {
      throw new BoundedHttpError("http", `Endpoint returned HTTP ${response.status}.`, response.status);
    }

    const contentLengthHeader = response.headers.get("content-length");
    if (contentLengthHeader) {
      const declared = Number(contentLengthHeader);
      if (Number.isFinite(declared) && declared > params.maxBytes) {
        await response.body?.cancel();
        throw new BoundedHttpError("tooLarge", `Response exceeds ${params.maxBytes} byte limit.`);
      }
    }

    if (response.body) {
      const reader = response.body.getReader();
      const chunks: Uint8Array[] = [];
      let total = 0;
      try {
        while (true) {
          const { done, value } = await reader.read();
          if (done) break;
          if (!value) continue;
          total += value.byteLength;
          if (total > params.maxBytes) {
            await reader.cancel();
            throw new BoundedHttpError("tooLarge", `Response exceeds ${params.maxBytes} byte limit.`);
          }
          chunks.push(value);
        }
      } finally {
        reader.releaseLock();
      }
      const merged = new Uint8Array(total);
      let offset = 0;
      for (const chunk of chunks) {
        merged.set(chunk, offset);
        offset += chunk.byteLength;
      }
      return new TextDecoder("utf-8", { fatal: false }).decode(merged);
    }

    const text = await response.text();
    if (utf8ByteLength(text) > params.maxBytes) {
      throw new BoundedHttpError("tooLarge", `Response exceeds ${params.maxBytes} byte limit.`);
    }
    return text;
  } finally {
    clearTimeout(timer);
  }
}

function errorToWidgetIssue(error: unknown): WidgetIssue {
  if (error instanceof BoundedHttpError && error.kind === "auth") {
    return "authentication";
  }
  return "unavailable";
}

function errorToMessage(error: unknown): string {
  if (error instanceof BoundedHttpError || error instanceof ContractError) {
    return error.message;
  }
  return "Unable to refresh dashboard data.";
}

/**
 * Fetches `/v1/eink-snapshot`, converts to Miradita's provider-neutral WidgetSnapshot,
 * persists to OfflineCacheStore, and degrades cleanly to last-known or cached samples on outage.
 */
export async function refreshEinkFeed(params: {
  einkUrl: string;
  previousConfig: DashboardConfiguration | null;
  previousSnapshots: WidgetSnapshot[];
  cache: OfflineCacheStore;
  vault?: OriginCredentialVault;
  fetchImpl?: FetchLike;
  nowIso?: string;
}): Promise<FetchBundleResult> {
  const nowIso = params.nowIso ?? new Date().toISOString();
  try {
    const raw = await fetchBoundedText({
      url: params.einkUrl,
      maxBytes: EINK_SNAPSHOT_MAX_BYTES,
      vault: params.vault,
      fetchImpl: params.fetchImpl,
    });
    const payload = parseEinkSnapshot(raw);
    const snapshot = einkSnapshotToWidgetSnapshot(payload);
    const configuration = params.previousConfig ?? defaultConfigurationForEink("Miradita Wall Kiosk");
    const snapshots = [snapshot];

    params.cache.saveSnapshotBundle({
      sourceUrl: params.einkUrl,
      configuration,
      snapshots,
      cachedAtIso: nowIso,
    });

    return {
      configuration,
      snapshots,
      fromOfflineCache: false,
      cachedAt: nowIso,
      issue: null,
      errorMessage: null,
    };
  } catch (err) {
    const issue = errorToWidgetIssue(err);
    const message = errorToMessage(err);
    return fallbackAfterFailure({
      issue,
      message,
      nowIso,
      previousConfig: params.previousConfig,
      previousSnapshots: params.previousSnapshots,
      cache: params.cache,
      defaultConfig: defaultConfigurationForEink("Miradita Wall Kiosk"),
    });
  }
}

/**
 * Fetches full `DashboardConfiguration` and `WidgetSnapshot[]` endpoints (or a combined bundle
 * if `configUrl` and `snapshotsUrl` are identical or `configUrl` is omitted and the snapshots
 * response includes `{ configuration, snapshots }`).
 */
export async function refreshDashboardBundle(params: {
  configUrl: string;
  snapshotsUrl: string;
  previousConfig: DashboardConfiguration | null;
  previousSnapshots: WidgetSnapshot[];
  cache: OfflineCacheStore;
  vault?: OriginCredentialVault;
  fetchImpl?: FetchLike;
  nowIso?: string;
}): Promise<FetchBundleResult> {
  const nowIso = params.nowIso ?? new Date().toISOString();
  try {
    let configuration: DashboardConfiguration;
    let snapshots: WidgetSnapshot[];

    if (!params.configUrl.trim() || params.configUrl.trim() === params.snapshotsUrl.trim()) {
      const target = params.snapshotsUrl.trim() || params.configUrl.trim();
      const raw = await fetchBoundedText({
        url: target,
        maxBytes: WIDGET_SNAPSHOTS_MAX_BYTES + DASHBOARD_CONFIG_MAX_BYTES,
        vault: params.vault,
        fetchImpl: params.fetchImpl,
      });
      let parsed: unknown;
      try {
        parsed = JSON.parse(raw);
      } catch {
        throw new ContractError("invalid", "Bundle response is not valid JSON.");
      }
      if (typeof parsed !== "object" || parsed === null || Array.isArray(parsed)) {
        throw new ContractError("invalid", "Combined bundle must be a JSON object with configuration and snapshots.");
      }
      const record = parsed as Record<string, unknown>;
      configuration = parseDashboardConfiguration(record.configuration);
      snapshots = parseWidgetSnapshots(record.snapshots);
    } else {
      const [rawConfig, rawSnapshots] = await Promise.all([
        fetchBoundedText({
          url: params.configUrl,
          maxBytes: DASHBOARD_CONFIG_MAX_BYTES,
          vault: params.vault,
          fetchImpl: params.fetchImpl,
        }),
        fetchBoundedText({
          url: params.snapshotsUrl,
          maxBytes: WIDGET_SNAPSHOTS_MAX_BYTES,
          vault: params.vault,
          fetchImpl: params.fetchImpl,
        }),
      ]);
      configuration = parseDashboardConfiguration(rawConfig);
      snapshots = parseWidgetSnapshots(rawSnapshots);
    }

    params.cache.saveSnapshotBundle({
      sourceUrl: params.snapshotsUrl || params.configUrl,
      configuration,
      snapshots,
      cachedAtIso: nowIso,
    });

    return {
      configuration,
      snapshots,
      fromOfflineCache: false,
      cachedAt: nowIso,
      issue: null,
      errorMessage: null,
    };
  } catch (err) {
    const issue = errorToWidgetIssue(err);
    const message = errorToMessage(err);
    return fallbackAfterFailure({
      issue,
      message,
      nowIso,
      previousConfig: params.previousConfig,
      previousSnapshots: params.previousSnapshots,
      cache: params.cache,
      defaultConfig: defaultConfigurationForEink("Miradita Wall Kiosk"),
    });
  }
}

function fallbackAfterFailure(params: {
  issue: WidgetIssue;
  message: string;
  nowIso: string;
  previousConfig: DashboardConfiguration | null;
  previousSnapshots: WidgetSnapshot[];
  cache: OfflineCacheStore;
  defaultConfig: DashboardConfiguration;
}): FetchBundleResult {
  if (params.previousConfig && params.previousSnapshots.length > 0) {
    return {
      configuration: params.previousConfig,
      snapshots: params.previousSnapshots.map((snap) =>
        retainSnapshotOnFailure(snap, params.issue, params.nowIso, params.message),
      ),
      fromOfflineCache: false,
      cachedAt: null,
      issue: params.issue,
      errorMessage: params.message,
    };
  }

  const cached = params.cache.loadSnapshotBundle();
  if (cached.envelope) {
    return {
      configuration: cached.envelope.configuration,
      snapshots: cached.envelope.snapshots.map((snap) =>
        retainSnapshotOnFailure(snap, params.issue, params.nowIso, params.message),
      ),
      fromOfflineCache: true,
      cachedAt: cached.envelope.cachedAt,
      issue: params.issue,
      errorMessage: params.message,
    };
  }

  return {
    configuration: params.defaultConfig,
    snapshots: [
      {
        config: {
          id: params.defaultConfig.cards[0]?.id ?? "eink-hosts",
          title: params.defaultConfig.cards[0]?.title ?? "Systems",
          family: "metrics",
          source: "Disconnected",
          provenance: "live",
          staleAfter: 180,
        },
        value: { family: "metrics", hosts: [] },
        sampledAt: null,
        issue: params.issue,
        sourceIsStale: true,
        fieldNotices: {},
        failedResponse: {
          issue: params.issue,
          reason: params.message,
          receivedAt: params.nowIso,
          source: "Endpoint",
        },
      },
    ],
    fromOfflineCache: false,
    cachedAt: null,
    issue: params.issue,
    errorMessage: params.message,
  };
}
