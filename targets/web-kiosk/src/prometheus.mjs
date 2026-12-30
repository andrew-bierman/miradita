// @ts-check
/**
 * Miradita Web Kiosk — Prometheus Source.
 *
 * Turns the answer of a Prometheus instant query (`/api/v1/query`) into kiosk hosts, so a wall
 * can show a fleet Prometheus already monitors without an exporter or proxy in between. The
 * query names each reading with a `miradita` label; docs/prometheus.md has one ready to paste.
 *
 * Honesty rules:
 * - A host is up or down only when `up` or `probe_success` says so; otherwise it is unknown.
 * - Several series for one reading keep the worst, so a full disk is never hidden by an empty one.
 * - An answer without usable hosts is an error. A mistyped job must not look like a quiet fleet.
 */

/** Values of the `miradita` label, and the host field each one fills. */
const READINGS = Object.freeze(/** @type {Record<string, string>} */ ({
  cpu: 'cpu',
  memory: 'memory',
  disk: 'disk',
  temperature: 'temperatureC',
  network: 'bytesPerSecond',
  uptime: 'uptimeSeconds',
}));
const STATUS_METRICS = new Set(['up', 'probe_success']);
/** Keeps `web-2` ahead of `web-10`. */
const byName = new Intl.Collator('en', { numeric: true });

/** @param {unknown} value @returns {value is Record<string, unknown>} */
const isObject = (value) => typeof value === 'object' && value !== null && !Array.isArray(value);

/**
 * Whether a decoded payload has the envelope of the Prometheus HTTP API.
 * @param {unknown} data
 * @returns {data is Record<string, unknown>}
 */
export function isPrometheusResponse(data) {
  return isObject(data) && ((data.status === 'success' && isObject(data.data)) || (data.status === 'error' && 'errorType' in data));
}

/** Prometheus sends samples as strings, including `NaN` and `+Inf`. */
function sampleValue(/** @type {unknown} */ raw) {
  if (typeof raw !== 'string' || raw.trim() === '') return null;
  const value = Number(raw);
  return Number.isFinite(value) ? value : null;
}

/** `nas:9100` reads better as `nas`. Probe targets such as `https://nas:8443` stay whole. */
function withoutPort(/** @type {string} */ instance) {
  return /^(\[[^\]]+\]|[^:]+):\d+$/.exec(instance)?.[1] ?? instance;
}

/**
 * @param {Record<string, unknown>} response
 * @returns {{ hosts: Array<Record<string, unknown>>, sampledAt: number | null, notice: string | null }}
 */
export function prometheusHosts(response) {
  if (response.status === 'error') {
    throw new Error(`Prometheus: ${typeof response.error === 'string' ? response.error.slice(0, 200) : 'query failed'}`);
  }
  const data = /** @type {Record<string, unknown>} */ (response.data);
  if (data.resultType !== 'vector' || !Array.isArray(data.result)) {
    throw new Error('Prometheus must answer with an instant vector. Use /api/v1/query, not query_range.');
  }

  /** @type {Map<string, Record<string, any>>} */
  const hosts = new Map();
  let sampledAt = /** @type {number | null} */ (null);
  for (const series of data.result) {
    if (!isObject(series) || !isObject(series.metric) || !Array.isArray(series.value)) continue;
    const { instance, nodename, miradita, __name__: metric } = series.metric;
    if (typeof instance !== 'string' || !instance) continue;
    const isStatus = miradita === 'status' || (miradita === undefined && STATUS_METRICS.has(String(metric)));
    const field = typeof miradita === 'string' && Object.hasOwn(READINGS, miradita) ? READINGS[miradita] : null;
    if (!isStatus && !field) continue;

    const [time, raw] = series.value;
    if (typeof time === 'number' && Number.isFinite(time)) sampledAt = Math.max(sampledAt ?? 0, time);
    let host = hosts.get(instance);
    if (!host) hosts.set(instance, host = { id: instance, name: '', status: 'unknown' });
    if (typeof nodename === 'string' && nodename) host.name ||= nodename;

    const value = sampleValue(raw);
    if (value === null) continue;
    if (isStatus) host.status = value === 0 || host.status === 'down' ? 'down' : 'up';
    else if (field) host[field] = Math.max(host[field] ?? -Infinity, value);
  }
  if (hosts.size === 0) {
    throw new Error('Prometheus returned no hosts for this query. Check its job name and labels.');
  }

  // Two exporters on one machine would both read `nas`, so those keep their ports.
  const shortNames = new Map();
  for (const id of hosts.keys()) shortNames.set(withoutPort(id), (shortNames.get(withoutPort(id)) ?? 0) + 1);
  for (const host of hosts.values()) host.name ||= shortNames.get(withoutPort(host.id)) === 1 ? withoutPort(host.id) : host.id;

  const warnings = Array.isArray(response.warnings) ? response.warnings.filter((text) => typeof text === 'string') : [];
  return {
    // Prometheus does not order an instant vector; a wall must keep each host in its place.
    hosts: [...hosts.values()].sort((a, b) => byName.compare(a.name, b.name) || byName.compare(a.id, b.id)),
    sampledAt,
    notice: warnings.length > 0 ? `Prometheus warning, hosts may be missing: ${warnings[0]}`.slice(0, 240) : null,
  };
}
