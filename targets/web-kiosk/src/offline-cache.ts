/**
 * Bounded offline cache and origin-scoped in-memory credential boundary.
 *
 * Security boundary (per Miradita architecture.md & post-v1-evaluation.md):
 * - Auth credentials NEVER persist to localStorage, exported configs, or SW caches.
 * - Credentials live in memory only, strictly keyed by normalized origin (scheme://host[:port]).
 * - Offline cache stores only validated DashboardConfiguration, WidgetSnapshot[], and non-secret display prefs.
 * - Source measurement timestamps (sampledAt) remain separate from local cachedAt timestamps.
 */

import type { DashboardConfiguration, WidgetSnapshot } from "./contracts.ts";
import {
  parseDashboardConfiguration,
  parseTimestampMs,
  parseWidgetSnapshots,
  utf8ByteLength,
} from "./contracts.ts";
import type { KioskSettings } from "./kiosk-engine.ts";
import { normalizeKioskSettings } from "./kiosk-engine.ts";

export const CACHE_STORAGE_KEY = "miradita.webkiosk.cache.v1";
export const PREFS_STORAGE_KEY = "miradita.webkiosk.prefs.v1";
export const MAX_OFFLINE_CACHE_BYTES = 524_288;

export interface KeyValueStorage {
  getItem(key: string): string | null;
  setItem(key: string, value: string): void;
  removeItem(key: string): void;
}

export type SourceFeedMode = "demo" | "eink" | "bundle";

export interface KioskPreferences {
  feedMode: SourceFeedMode;
  einkUrl: string;
  configUrl: string;
  snapshotsUrl: string;
  kiosk: KioskSettings;
}

export interface OfflineCacheEnvelope {
  version: 1;
  cachedAt: string;
  sourceUrl: string;
  configuration: DashboardConfiguration;
  snapshots: WidgetSnapshot[];
}

export interface CacheReadResult {
  envelope: OfflineCacheEnvelope | null;
  corrupted: boolean;
  reason: string | null;
}

export interface ValidatedUrl {
  href: string;
  origin: string;
  isPlaintextHttp: boolean;
}

const PRIVATE_IPV4_RE =
  /^(127\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})|10\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})|192\.168\.(\d{1,3})\.(\d{1,3})|172\.(1[6-9]|2\d|3[0-1])\.(\d{1,3})\.(\d{1,3}))$/;

function isLocalOrLanHost(hostname: string): boolean {
  const lower = hostname.toLowerCase();
  return (
    lower === "localhost" ||
    lower === "::1" ||
    lower === "[::1]" ||
    lower.endsWith(".local") ||
    lower.endsWith(".lan") ||
    PRIVATE_IPV4_RE.test(lower)
  );
}

/**
 * Validates a Miradita endpoint URL:
 * - Allows HTTPS anywhere, and HTTP for local/LAN hosts (with plaintext warning flag).
 * - Rejects embedded user:pass credentials, fragments, and non-HTTP(S) schemes.
 */
export function validateEndpointUrl(raw: string, options: { requireHttps?: boolean } = {}): ValidatedUrl | null {
  const trimmed = raw.trim();
  if (!trimmed || trimmed.length > 2048) return null;
  let url: URL;
  try {
    url = new URL(trimmed);
  } catch {
    return null;
  }
  if (url.protocol !== "https:" && url.protocol !== "http:") return null;
  if (url.username || url.password || url.hash) return null;
  if (!url.hostname) return null;

  const isPlaintextHttp = url.protocol === "http:";
  if (isPlaintextHttp) {
    if (options.requireHttps || !isLocalOrLanHost(url.hostname)) {
      return null;
    }
  }

  return {
    href: url.href,
    origin: url.origin,
    isPlaintextHttp,
  };
}

export function normalizeOrigin(urlOrOrigin: string): string | null {
  const validated = validateEndpointUrl(urlOrOrigin);
  return validated ? validated.origin : null;
}

export interface OriginCredential {
  scheme: "Bearer" | "Basic";
  headerValue: string;
}

/**
 * In-memory, origin-scoped credential vault.
 * Never persists to browser storage, never shares credentials across origins,
 * and redacts all secrets from toString() / JSON serialization.
 */
export class OriginCredentialVault {
  private readonly credentials = new Map<string, OriginCredential>();

  setBearer(originOrUrl: string, token: string): boolean {
    const origin = normalizeOrigin(originOrUrl);
    const cleaned = token.trim();
    if (!origin || !cleaned || cleaned.length > 4096 || /[\r\n]/.test(cleaned)) {
      return false;
    }
    this.credentials.set(origin, {
      scheme: "Bearer",
      headerValue: `Bearer ${cleaned}`,
    });
    return true;
  }

  setBasic(originOrUrl: string, username: string, password: string): boolean {
    const origin = normalizeOrigin(originOrUrl);
    if (!origin || !username || !password || /[\r\n:]/.test(username) || /[\r\n]/.test(password)) {
      return false;
    }
    const raw = `${username}:${password}`;
    if (utf8ByteLength(raw) > 4096) return false;
    const encoded = encodeBase64Utf8(raw);
    this.credentials.set(origin, {
      scheme: "Basic",
      headerValue: `Basic ${encoded}`,
    });
    return true;
  }

  authorizationHeaderFor(targetUrl: string): string | null {
    const origin = normalizeOrigin(targetUrl);
    if (!origin) return null;
    return this.credentials.get(origin)?.headerValue ?? null;
  }

  hasCredential(originOrUrl: string): boolean {
    const origin = normalizeOrigin(originOrUrl);
    return origin !== null && this.credentials.has(origin);
  }

  forget(originOrUrl: string): boolean {
    const origin = normalizeOrigin(originOrUrl);
    if (!origin) return false;
    return this.credentials.delete(origin);
  }

  forgetAll(): void {
    this.credentials.clear();
  }

  configuredOrigins(): string[] {
    return [...this.credentials.keys()].sort();
  }

  toString(): string {
    return `OriginCredentialVault(origins=${this.credentials.size}, secrets=[REDACTED])`;
  }

  toJSON(): Record<string, unknown> {
    return { origins: this.configuredOrigins(), secrets: "[REDACTED]" };
  }
}

function encodeBase64Utf8(text: string): string {
  const bytes = new TextEncoder().encode(text);
  let binary = "";
  for (const byte of bytes) {
    binary += String.fromCharCode(byte);
  }
  return btoa(binary);
}

/**
 * In-memory KeyValueStorage implementation for deterministic testing or restricted environments.
 */
export class MemoryStorage implements KeyValueStorage {
  private readonly store = new Map<string, string>();

  getItem(key: string): string | null {
    return this.store.get(key) ?? null;
  }

  setItem(key: string, value: string): void {
    this.store.set(key, value);
  }

  removeItem(key: string): void {
    this.store.delete(key);
  }

  keys(): string[] {
    return [...this.store.keys()];
  }
}

export class OfflineCacheStore {
  private readonly storage: KeyValueStorage;

  constructor(storage: KeyValueStorage) {
    this.storage = storage;
  }

  saveSnapshotBundle(params: {
    sourceUrl: string;
    configuration: DashboardConfiguration;
    snapshots: WidgetSnapshot[];
    cachedAtIso: string;
  }): { ok: boolean; reason: string | null } {
    if (parseTimestampMs(params.cachedAtIso) === null) {
      return { ok: false, reason: "Invalid cachedAt timestamp." };
    }
    const sanitizedSource = sanitizeSourceForStorage(params.sourceUrl);
    const envelope: OfflineCacheEnvelope = {
      version: 1,
      cachedAt: params.cachedAtIso,
      sourceUrl: sanitizedSource,
      configuration: params.configuration,
      snapshots: params.snapshots,
    };
    const serialized = JSON.stringify(envelope);
    if (utf8ByteLength(serialized) > MAX_OFFLINE_CACHE_BYTES) {
      return { ok: false, reason: "Offline cache envelope exceeds the 512 KiB budget." };
    }
    try {
      this.storage.setItem(CACHE_STORAGE_KEY, serialized);
      return { ok: true, reason: null };
    } catch {
      return { ok: false, reason: "Browser storage quota exceeded or unavailable." };
    }
  }

  loadSnapshotBundle(): CacheReadResult {
    let raw: string | null;
    try {
      raw = this.storage.getItem(CACHE_STORAGE_KEY);
    } catch {
      return { envelope: null, corrupted: false, reason: "Browser storage unavailable." };
    }
    if (raw === null) {
      return { envelope: null, corrupted: false, reason: null };
    }
    if (utf8ByteLength(raw) > MAX_OFFLINE_CACHE_BYTES) {
      return { envelope: null, corrupted: true, reason: "Cached bundle exceeds 512 KiB budget." };
    }
    let parsed: unknown;
    try {
      parsed = JSON.parse(raw);
    } catch {
      return { envelope: null, corrupted: true, reason: "Cached bundle is malformed JSON." };
    }
    if (typeof parsed !== "object" || parsed === null || Array.isArray(parsed)) {
      return { envelope: null, corrupted: true, reason: "Cached bundle must be an object." };
    }
    const obj = parsed as Record<string, unknown>;
    if (obj.version !== 1 || typeof obj.cachedAt !== "string" || parseTimestampMs(obj.cachedAt) === null) {
      return { envelope: null, corrupted: true, reason: "Cached bundle version or cachedAt is invalid." };
    }
    try {
      const configuration = parseDashboardConfiguration(obj.configuration);
      const snapshots = parseWidgetSnapshots(obj.snapshots);
      const sourceUrl = typeof obj.sourceUrl === "string" ? obj.sourceUrl : "";
      return {
        envelope: {
          version: 1,
          cachedAt: obj.cachedAt,
          sourceUrl,
          configuration,
          snapshots,
        },
        corrupted: false,
        reason: null,
      };
    } catch (err) {
      const reason = err instanceof Error ? err.message : "Cached bundle failed contract validation.";
      return { envelope: null, corrupted: true, reason };
    }
  }

  clearSnapshotBundle(): void {
    try {
      this.storage.removeItem(CACHE_STORAGE_KEY);
    } catch {
      // Ignore storage access errors in private contexts.
    }
  }

  savePreferences(prefs: KioskPreferences): boolean {
    const clean: KioskPreferences = {
      feedMode: prefs.feedMode === "eink" || prefs.feedMode === "bundle" ? prefs.feedMode : "demo",
      einkUrl: sanitizeSourceForStorage(prefs.einkUrl),
      configUrl: sanitizeSourceForStorage(prefs.configUrl),
      snapshotsUrl: sanitizeSourceForStorage(prefs.snapshotsUrl),
      kiosk: normalizeKioskSettings(prefs.kiosk),
    };
    const serialized = JSON.stringify({ version: 1, ...clean });
    if (utf8ByteLength(serialized) > 32_768) return false;
    try {
      this.storage.setItem(PREFS_STORAGE_KEY, serialized);
      return true;
    } catch {
      return false;
    }
  }

  loadPreferences(): KioskPreferences | null {
    let raw: string | null;
    try {
      raw = this.storage.getItem(PREFS_STORAGE_KEY);
    } catch {
      return null;
    }
    if (!raw || utf8ByteLength(raw) > 32_768) return null;
    try {
      const obj = JSON.parse(raw) as Record<string, unknown>;
      if (obj.version !== 1) return null;
      const feedMode: SourceFeedMode =
        obj.feedMode === "eink" || obj.feedMode === "bundle" ? obj.feedMode : "demo";
      return {
        feedMode,
        einkUrl: typeof obj.einkUrl === "string" ? sanitizeSourceForStorage(obj.einkUrl) : "",
        configUrl: typeof obj.configUrl === "string" ? sanitizeSourceForStorage(obj.configUrl) : "",
        snapshotsUrl: typeof obj.snapshotsUrl === "string" ? sanitizeSourceForStorage(obj.snapshotsUrl) : "",
        kiosk: normalizeKioskSettings(
          typeof obj.kiosk === "object" && obj.kiosk !== null ? (obj.kiosk as Partial<KioskSettings>) : undefined,
        ),
      };
    } catch {
      return null;
    }
  }
}

function sanitizeSourceForStorage(raw: string): string {
  const trimmed = raw.trim();
  if (!trimmed) return "";
  try {
    const u = new URL(trimmed);
    u.username = "";
    u.password = "";
    u.search = "";
    u.hash = "";
    return u.href;
  } catch {
    return "";
  }
}
