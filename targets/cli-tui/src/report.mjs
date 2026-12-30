// @ts-check
/**
 * Miradita CLI — Fleet Report.
 *
 * Reduces a parsed kiosk document to what a terminal or script needs: hosts, alerts, other
 * widgets, and one overall verdict. Missing readings stay `null`; stale data is never "ok".
 */

import { isSnapshotStale, selectCardStatistics } from '../../web-kiosk/src/contracts.mjs';
import { hostTrend, trendPoints } from '../../web-kiosk/src/host-history.mjs';

export const HOT_PERCENT = 90;

/** @typedef {{ severity: 'critical' | 'warning', subject: string, message: string }} Alert */

const HOST_ALERTS = Object.freeze({
  down: /** @type {const} */ (['critical', 'Down']),
  paused: /** @type {const} */ (['warning', 'Paused']),
  pending: /** @type {const} */ (['warning', 'Pending']),
  unknown: /** @type {const} */ (['warning', 'State unknown']),
});

const ISSUE_TEXT = Object.freeze({
  authentication: 'Source needs authentication',
  unavailable: 'Source unavailable',
  unsupported: 'Unsupported data',
});

/**
 * `dated` says whether other hosts in the document carry their own sample time.
 * @returns {Alert[]}
 */
function hostAlerts(/** @type {any} */ host, /** @type {boolean} */ snapshotStale, /** @type {any} */ snapshot, /** @type {number} */ nowMs, /** @type {boolean} */ dated) {
  const subject = host.name;
  if (host.status !== 'up') {
    const [severity, message] = HOST_ALERTS[/** @type {keyof typeof HOST_ALERTS} */ (host.status)];
    return [{ severity, subject, message }];
  }
  /** @type {Alert[]} */
  const alerts = [];
  for (const [label, value] of [['CPU', host.cpu], ['Memory', host.memory], ['Disk', host.disk]]) {
    if (value !== null && value >= HOT_PERCENT) alerts.push({ severity: 'warning', subject, message: `${label} ${Math.round(value)}%` });
  }
  // One alert covers a stale snapshot; only a host lagging behind a fresh one needs its own.
  if (!snapshotStale && host.sampledAtMs !== null && isSnapshotStale({ ...snapshot, sampledAtMs: host.sampledAtMs }, nowMs)) {
    alerts.push({ severity: 'warning', subject, message: 'No recent sample' });
  } else if (dated && host.sampledAtMs === null) {
    alerts.push({ severity: 'warning', subject, message: 'No sample time' });
  }
  return alerts;
}

/**
 * @param {any} document Result of `parseKioskPayload`.
 * @param {number} nowMs
 */
export function buildReport(document, nowMs) {
  /** @type {Alert[]} */
  const alerts = [];
  const hosts = [];
  const widgets = [];
  const cards = new Map(document.configuration.cards.map((/** @type {any} */ card) => [card.id, card]));
  // A compact snapshot's other widgets only restate its hosts.
  const hostsOnly = document.payloadType === 'eink-snapshot';
  const dated = document.snapshots.some((/** @type {any} */ s) => s.value.family === 'metrics' && s.value.items.some((/** @type {any} */ h) => h.sampledAtMs !== null));
  const boardTitle = document.configuration.title;
  let stale = false;

  for (const snapshot of document.snapshots) {
    const { family } = snapshot.value;
    if (hostsOnly && family !== 'metrics') continue;
    const snapshotStale = isSnapshotStale(snapshot, nowMs);
    const title = cards.get(snapshot.id)?.title ?? snapshot.config.title;
    if (snapshot.issue) alerts.push({ severity: 'critical', subject: title, message: ISSUE_TEXT[/** @type {keyof typeof ISSUE_TEXT} */ (snapshot.issue)] });
    if (snapshotStale) stale = true;
    if (snapshotStale && !hostsOnly && !snapshot.issue) alerts.push({ severity: 'warning', subject: title, message: 'Stale data' });

    if (family === 'metrics') {
      for (const host of snapshot.value.items) {
        const own = hostAlerts(host, snapshotStale, snapshot, nowMs, dated);
        alerts.push(...own);
        const trend = hostTrend(host);
        hosts.push({ ...host, alerts: own, cpuTrend: trend ? trendPoints(trend, 'cpu') : [] });
      }
      continue;
    }
    if (family === 'unsupported' && !snapshot.issue) alerts.push({ severity: 'warning', subject: title, message: 'Unsupported data' });
    if (family === 'health') {
      for (const item of snapshot.value.items) {
        if (item.state === 'healthy') continue;
        alerts.push({
          severity: item.state === 'critical' ? 'critical' : 'warning',
          subject: item.title,
          message: item.detail || (item.state === 'unknown' ? 'State unknown' : item.state === 'critical' ? 'Critical' : 'Warning'),
        });
      }
    }
    const card = cards.get(snapshot.id);
    const items = family === 'statistics' && card ? selectCardStatistics(card, snapshot.value.items) : snapshot.value.items ?? [];
    widgets.push({ id: snapshot.id, title, family, stale: snapshotStale, sampledAtMs: snapshot.sampledAtMs, items, reason: snapshot.value.reason ?? null });
  }
  if (hostsOnly && stale) alerts.push({ severity: 'warning', subject: boardTitle, message: 'Stale data' });

  // What was not received cannot be called healthy.
  if (hostsOnly && cards.get('eink-summary')?.notice) alerts.push({ severity: 'warning', subject: boardTitle, message: 'Only part of the fleet was sent' });
  if (hosts.length === 0 && widgets.length === 0) alerts.push({ severity: 'warning', subject: boardTitle, message: 'No data reported' });
  const received = new Set(document.snapshots.map((/** @type {any} */ snapshot) => snapshot.id));
  for (const card of cards.values()) {
    if (!received.has(card.id)) alerts.push({ severity: 'warning', subject: card.title ?? card.id, message: 'No data reported' });
  }

  const order = { critical: 0, warning: 1 };
  alerts.sort((a, b) => order[a.severity] - order[b.severity]);
  const rank = (/** @type {any} */ host) => Math.min(2, ...host.alerts.map((/** @type {Alert} */ a) => order[a.severity]));
  hosts.sort((a, b) => rank(a) - rank(b));

  return {
    title: document.configuration.title,
    synthetic: document.provenance === 'fixture',
    sampledAtMs: document.sampledAtMs,
    stale,
    status: /** @type {'ok' | 'warning' | 'critical'} */ (alerts[0]?.severity ?? 'ok'),
    hosts,
    alerts,
    widgets,
    notices: document.configuration.cards.map((/** @type {any} */ card) => card.notice).filter(Boolean),
  };
}

/** Beyond this `Date` is invalid and `toISOString` throws. */
const MAX_DATE_MS = 8.64e15;
const iso = (/** @type {number | null} */ ms) => (ms === null || Math.abs(ms) > MAX_DATE_MS ? null : new Date(ms).toISOString());

/** The stable `--json` shape. Times are ISO 8601; a reading the source did not send is `null`. */
export function reportToJson(/** @type {ReturnType<typeof buildReport>} */ report, /** @type {number} */ nowMs) {
  return {
    version: 1,
    checkedAt: iso(nowMs),
    title: report.title,
    status: report.status,
    stale: report.stale,
    synthetic: report.synthetic,
    sampledAt: iso(report.sampledAtMs),
    hosts: report.hosts.map((host) => ({
      id: host.id,
      name: host.name,
      status: host.status,
      sampledAt: iso(host.sampledAtMs),
      cpu: host.cpu,
      memory: host.memory,
      disk: host.disk,
      temperatureC: host.temperatureC,
      bytesPerSecond: host.bytesPerSecond,
      uptimeSeconds: host.uptimeSeconds,
      loadAverage: host.loadAverage,
    })),
    alerts: report.alerts,
    widgets: report.widgets.map(({ sampledAtMs, ...widget }) => ({ ...widget, sampledAt: iso(sampledAtMs) })),
    notices: report.notices,
  };
}
