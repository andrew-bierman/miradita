// @ts-check
/**
 * Miradita Web Kiosk — Zero-Dependency DOM Renderer & Runtime Orchestrator.
 *
 * Security invariants:
 * - Strictly zero innerHTML / outerHTML / insertAdjacentHTML / document.write.
 * - All untrusted strings flow through contracts.mjs validation & DOM textContent.
 * - No credentials are ever persisted to localStorage or URLs.
 */

import {
  isSnapshotStale,
  selectCardStatistics,
  validateEndpointUrl,
  widgetSizeSpan,
} from './contracts.mjs';
import {
  KIOSK_THEMES,
  KioskCacheStore,
  createKioskController,
  formatCompactAge,
  normalizeKioskSettings,
} from './kiosk-engine.mjs';
import { HostHistoryRecorder, hostTrend, trendPoints } from './host-history.mjs';
import { HostOutageLog, formatOutageStart, summarizeOutages } from './host-incidents.mjs';
import { createSyncEngine } from './sync-engine.mjs';

const SVG_NS = 'http://www.w3.org/2000/svg';
const TREND_MIN_SPAN_PERCENT = 10;

export const HOST_SORT_MODES = Object.freeze(['default', 'cpu', 'memory', 'disk']);

/**
 * Filters and sorts host telemetry items for wall-display triage.
 * @param {Array<any>} hosts
 * @param {{ attentionOnly?: boolean, sortBy?: 'default' | 'cpu' | 'memory' | 'disk' }} [options]
 */
export function filterAndSortHosts(hosts, options = {}) {
  if (!Array.isArray(hosts) || hosts.length === 0) return [];
  const attentionOnly = options.attentionOnly === true;
  const sortBy = HOST_SORT_MODES.includes(options.sortBy ?? 'default')
    ? /** @type {'default' | 'cpu' | 'memory' | 'disk'} */ (options.sortBy ?? 'default')
    : 'default';

  const filtered = attentionOnly
    ? hosts.filter((host) => {
      if (host.status !== 'up') return true;
      for (const val of [host.cpu, host.memory, host.disk]) {
        const sev = metricSeverity(val);
        if (sev === 'warning' || sev === 'critical') return true;
      }
      return false;
    })
    : hosts;

  if (sortBy === 'default' || filtered.length <= 1) {
    return filtered;
  }

  return filtered
    .map((host, index) => ({ host, index }))
    .sort((a, b) => {
      const av = a.host[sortBy];
      const bv = b.host[sortBy];
      const aValid = typeof av === 'number' && Number.isFinite(av);
      const bValid = typeof bv === 'number' && Number.isFinite(bv);
      if (aValid && bValid && av !== bv) return bv - av;
      if (aValid !== bValid) return aValid ? -1 : 1;
      return a.index - b.index;
    })
    .map((entry) => entry.host);
}

/**
 * Formats bytes/sec throughput cleanly for a 10-foot display.
 * @param {number | null | undefined} bps
 * @returns {string}
 */
export function formatBytesPerSecond(bps) {
  if (typeof bps !== 'number' || !Number.isFinite(bps) || bps < 0) return '—';
  if (bps < 1_024) return `${Math.round(bps)} B/s`;
  if (bps < 1_048_576) return `${(bps / 1_024).toFixed(1)} KB/s`;
  if (bps < 1_073_741_824) return `${(bps / 1_048_576).toFixed(1)} MB/s`;
  return `${(bps / 1_073_741_824).toFixed(2)} GB/s`;
}

/**
 * Formats uptime in seconds as compact days/hours/minutes.
 * @param {number | null | undefined} seconds
 * @returns {string}
 */
export function formatUptime(seconds) {
  if (typeof seconds !== 'number' || !Number.isFinite(seconds) || seconds < 0) return '—';
  const total = Math.floor(seconds);
  const days = Math.floor(total / 86_400);
  const hours = Math.floor((total % 86_400) / 3_600);
  const minutes = Math.floor((total % 3_600) / 60);
  if (days > 0) return `${days}d ${hours}h`;
  if (hours > 0) return `${hours}h ${minutes}m`;
  return `${minutes}m`;
}

/**
 * Formats a finite percentage or number cleanly.
 * @param {number | null | undefined} value
 * @param {string} [unit]
 * @returns {string}
 */
export function formatMetricValue(value, unit = '%') {
  if (typeof value !== 'number' || !Number.isFinite(value)) return 'Unavailable';
  const rounded = Math.round(value * 10) / 10;
  const text = Number.isInteger(rounded) ? String(rounded) : rounded.toFixed(1);
  return unit ? `${text}${unit}` : text;
}

/**
 * Maps a numeric percentage to a high-contrast severity class.
 * @param {number | null} value
 * @returns {'healthy' | 'warning' | 'critical' | 'unknown'}
 */
export function metricSeverity(value) {
  if (typeof value !== 'number' || !Number.isFinite(value)) return 'unknown';
  if (value >= 90) return 'critical';
  if (value >= 75) return 'warning';
  return 'healthy';
}

/**
 * Parses URL search parameters into safe kiosk overrides.
 * Rejects unsafe URLs cleanly without throwing.
 *
 * @param {string} search
 */
export function parseQueryOptions(search) {
  const params = new URLSearchParams(search || '');
  /** @type {Record<string, any>} */
  const result = {};

  const rawEndpoint = params.get('endpoint') ?? params.get('eink') ?? params.get('config') ?? params.get('worker');
  if (rawEndpoint) {
    try {
      result.endpointUrl = validateEndpointUrl(rawEndpoint);
    } catch {
      result.invalidEndpointMessage = 'Ignored unsafe endpoint URL in query string.';
    }
  }

  const theme = params.get('theme');
  if (theme && KIOSK_THEMES.includes(/** @type {any} */ (theme))) {
    result.theme = theme;
  }

  const cycle = params.get('cycle');
  if (cycle !== null && /^\d+$/.test(cycle)) {
    const n = Number(cycle);
    if (n === 0) result.autoCycle = false;
    else result.pageCycleIntervalSeconds = n;
  }

  const autoCycle = params.get('autocycle');
  if (autoCycle === '0' || autoCycle === 'false') result.autoCycle = false;
  if (autoCycle === '1' || autoCycle === 'true') result.autoCycle = true;

  const poll = params.get('poll');
  if (poll !== null && /^\d+$/.test(poll)) {
    result.pollIntervalSeconds = Number(poll);
  }

  const shift = params.get('shift');
  if (shift !== null && /^\d+$/.test(shift)) {
    const px = Number(shift);
    result.pixelShiftEnabled = px > 0;
    result.pixelShiftMaxOffsetPx = px;
  }

  const dim = params.get('dim');
  if (dim) {
    const match = /^(\d{2}):(\d{2})-(\d{2}):(\d{2})$/.exec(dim);
    if (match) {
      result.dimSchedule = {
        enabled: true,
        startHour: Number(match[1]),
        startMinute: Number(match[2]),
        endHour: Number(match[3]),
        endMinute: Number(match[4]),
      };
    }
  }

  if (params.get('demo') === '1' || params.get('demo') === 'true') {
    result.forceDemo = true;
  }

  const attention = params.get('attention');
  if (attention === '1' || attention === 'true') {
    result.attentionOnly = true;
  }

  const sort = params.get('sort');
  if (sort && HOST_SORT_MODES.includes(/** @type {any} */ (sort))) {
    result.hostSort = sort;
  }

  return result;
}

/**
 * Computes segmented SVG polyline and area paths for time-series / host history charts.
 * Respects segment breaks (matching Miradita's MetricSeries.swift — never draws across missing gaps).
 *
 * @param {Array<{ dateMs: number, value: number, segment?: number }>} points
 * @param {{ width?: number, height?: number, pad?: number, minSpan?: number }} [dims]
 *   `minSpan` is the smallest value range the height may represent, so noise is not drawn as a spike.
 */
export function buildSparklineSegments(points, dims = {}) {
  const width = dims.width ?? 240;
  const height = dims.height ?? 68;
  const pad = dims.pad ?? 6;
  const valid = points.filter((p) => Number.isFinite(p.dateMs) && Number.isFinite(p.value));
  if (valid.length === 0) {
    return { polylines: [], areas: [], samples: [], min: null, max: null, avg: null, latest: null };
  }

  const ordered = [...valid].sort((a, b) => a.dateMs - b.dateMs);
  let min = ordered[0].value;
  let max = ordered[0].value;
  let sum = ordered[0].value;
  for (let i = 1; i < ordered.length; i += 1) {
    const v = ordered[i].value;
    if (v < min) min = v;
    if (v > max) max = v;
    sum += v;
  }
  const avg = sum / ordered.length;
  const latest = ordered[ordered.length - 1].value;

  const minTime = ordered[0].dateMs;
  const maxTime = ordered[ordered.length - 1].dateMs;
  const timeSpan = Math.max(1, maxTime - minTime);
  const valueSpan = Math.max(max - min, dims.minSpan ?? 0) || 1;
  // Center the data in a widened range without inventing room below zero.
  const floor = min >= 0 ? Math.max(0, (min + max - valueSpan) / 2) : (min + max - valueSpan) / 2;
  const innerW = Math.max(1, width - pad * 2);
  const innerH = Math.max(1, height - pad * 2);

  /** @type {Map<number, Array<{ x: number, y: number }>>} */
  const groups = new Map();
  /** @type {Array<{ x: number, y: number, dateMs: number, value: number, segment: number }>} */
  const samples = [];
  for (const pt of ordered) {
    const seg = pt.segment ?? 0;
    const x = ordered.length === 1
      ? width / 2
      : pad + ((pt.dateMs - minTime) / timeSpan) * innerW;
    const normalizedY = max === min && !dims.minSpan ? 0.5 : (pt.value - floor) / valueSpan;
    const y = pad + (1 - normalizedY) * innerH;
    const rx = Number(x.toFixed(1));
    const ry = Number(y.toFixed(1));
    const list = groups.get(seg) ?? [];
    list.push({ x: rx, y: ry });
    groups.set(seg, list);
    samples.push({ x: rx, y: ry, dateMs: pt.dateMs, value: pt.value, segment: seg });
  }

  const baselineY = Number((height - pad).toFixed(1));
  const polylines = [];
  const areas = [];
  for (const coords of groups.values()) {
    if (coords.length === 0) continue;
    const ptsAttr = coords.map((c) => `${c.x},${c.y}`).join(' ');
    polylines.push(ptsAttr);
    if (coords.length >= 2) {
      const first = coords[0];
      const last = coords[coords.length - 1];
      areas.push(`${first.x},${baselineY} ${ptsAttr} ${last.x},${baselineY}`);
    }
  }

  return { polylines, areas, samples, min, max, avg, latest };
}

/**
 * Binary-searches sorted sparkline samples for the point nearest `targetX`.
 * @param {Array<{ x: number, y: number, dateMs: number, value: number, segment: number }>} samples
 * @param {number} targetX
 */
export function findNearestSparklineSample(samples, targetX) {
  if (!Array.isArray(samples) || samples.length === 0 || !Number.isFinite(targetX)) return null;
  let low = 0;
  let high = samples.length;
  while (low < high) {
    const mid = (low + high) >> 1;
    if (samples[mid].x < targetX) low = mid + 1;
    else high = mid;
  }
  if (low === 0) return samples[0];
  if (low >= samples.length) return samples[samples.length - 1];
  const before = samples[low - 1];
  const after = samples[low];
  return Math.abs(targetX - before.x) <= Math.abs(after.x - targetX) ? before : after;
}

/* ---------- Safe DOM Element Builders (zero innerHTML) ---------- */

/**
 * Creates a DOM element strictly via createElement + textContent.
 * @param {string} tag
 * @param {Record<string, string | number | boolean | null | undefined>} [attrs]
 * @param {Array<Node | string | null | undefined>} [children]
 */
function el(tag, attrs = {}, children = []) {
  const node = document.createElement(tag);
  for (const [key, value] of Object.entries(attrs)) {
    if (value === null || value === undefined || value === false) continue;
    if (key === 'className') {
      node.className = String(value);
    } else if (key === 'textContent') {
      node.textContent = String(value);
    } else if (value === true) {
      node.setAttribute(key, '');
    } else {
      node.setAttribute(key, String(value));
    }
  }
  for (const child of children) {
    if (child === null || child === undefined) continue;
    node.append(typeof child === 'string' ? document.createTextNode(child) : child);
  }
  return node;
}

/**
 * Creates an SVG element safely via createElementNS.
 * @param {string} tag
 * @param {Record<string, string | number>} [attrs]
 * @param {Array<SVGElement>} [children]
 */
function svgEl(tag, attrs = {}, children = []) {
  const node = document.createElementNS(SVG_NS, tag);
  for (const [key, value] of Object.entries(attrs)) {
    node.setAttribute(key, String(value));
  }
  for (const child of children) {
    node.append(child);
  }
  return node;
}

/**
 * Checks for a class token cleanly across real DOM elements and minimal test doubles.
 * @param {any} node
 * @param {string} token
 */
function hasClass(node, token) {
  if (node?.classList && typeof node.classList.contains === 'function') {
    return node.classList.contains(token);
  }
  return String(node?.className ?? '').split(/\s+/).includes(token);
}

/**
 * Toggles a class token cleanly across real DOM elements and minimal test doubles.
 * @param {any} node
 * @param {string} token
 * @param {boolean} enabled
 */
function toggleClass(node, token, enabled) {
  if (node?.classList && typeof node.classList.toggle === 'function') {
    node.classList.toggle(token, enabled);
    return;
  }
  const tokens = String(node?.className ?? '').split(/\s+/).filter(Boolean);
  const idx = tokens.indexOf(token);
  if (enabled && idx === -1) {
    tokens.push(token);
    node.className = tokens.join(' ');
  } else if (!enabled && idx !== -1) {
    tokens.splice(idx, 1);
    node.className = tokens.join(' ');
  }
}

/**
 * Renders an inline SVG sparkline with segmented paths (never bridges gaps)
 * and interactive pointer crosshair scrubbing.
 * @param {Array<{ dateMs: number, value: number, segment?: number }>} points
 * @param {{ compact?: boolean, ariaLabel?: string, minSpan?: number, unit?: string }} [options]
 */
function renderSparklineSvg(points, options = {}) {
  const width = 240;
  const height = options.compact ? 40 : 68;
  const pad = options.compact ? 4 : 6;
  const geom = buildSparklineSegments(points, { width, height, pad, minSpan: options.minSpan });

  const svg = svgEl('svg', {
    class: options.compact ? 'sparkline-svg sparkline-svg--compact' : 'sparkline-svg',
    viewBox: `0 0 ${width} ${height}`,
    preserveAspectRatio: 'none',
    role: 'img',
    'aria-label': options.ariaLabel ?? 'Metric history chart',
  });

  if (!options.compact) {
    svg.append(
      svgEl('line', { x1: 6, y1: height / 2, x2: width - 6, y2: height / 2, class: 'sparkline-grid' }),
    );
  }
  for (const areaPts of geom.areas) {
    svg.append(svgEl('polygon', { points: areaPts, class: 'sparkline-area' }));
  }
  for (const linePts of geom.polylines) {
    svg.append(svgEl('polyline', { points: linePts, class: 'sparkline-line' }));
  }

  const crosshair = svgEl('line', {
    x1: 0,
    y1: pad,
    x2: 0,
    y2: height - pad,
    class: 'sparkline-crosshair',
  });
  const dot = svgEl('circle', {
    cx: 0,
    cy: 0,
    r: options.compact ? 2.5 : 3.2,
    class: 'sparkline-dot',
  });
  crosshair.style.display = 'none';
  dot.style.display = 'none';
  svg.append(crosshair, dot);

  const readout = el('span', { className: 'sparkline-readout', hidden: true });
  const wrap = el('div', { className: 'sparkline-wrap' }, [svg, readout]);

  if (geom.samples.length > 0) {
    const unit = options.unit ?? '%';
    svg.addEventListener('pointermove', (event) => {
      if (typeof svg.getBoundingClientRect !== 'function') return;
      const rect = svg.getBoundingClientRect();
      if (!rect || rect.width <= 0) return;
      const svgX = ((event.clientX - rect.left) / rect.width) * width;
      const nearest = findNearestSparklineSample(geom.samples, svgX);
      if (!nearest) return;
      crosshair.setAttribute('x1', String(nearest.x));
      crosshair.setAttribute('x2', String(nearest.x));
      crosshair.style.display = '';
      dot.setAttribute('cx', String(nearest.x));
      dot.setAttribute('cy', String(nearest.y));
      dot.style.display = '';
      const timeText = new Date(nearest.dateMs).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
      readout.textContent = `${formatMetricValue(nearest.value, unit)} · ${timeText}`;
      readout.hidden = false;
    });
    svg.addEventListener('pointerleave', () => {
      crosshair.style.display = 'none';
      dot.style.display = 'none';
      readout.hidden = true;
    });
  }

  return { svg, wrap, geom };
}

/**
 * Status label + symbol pairing (color is never the sole indicator).
 * @param {'up' | 'down' | 'paused' | 'pending' | 'unknown'} status
 */
function hostStatusPresentation(status) {
  switch (status) {
    case 'up':
      return { symbol: '●', label: 'Up', variant: 'healthy' };
    case 'down':
      return { symbol: '✕', label: 'Down', variant: 'critical' };
    case 'paused':
      return { symbol: '‖', label: 'Paused', variant: 'warning' };
    case 'pending':
      return { symbol: '◷', label: 'Pending', variant: 'warning' };
    default:
      return { symbol: '?', label: 'Unknown', variant: 'unknown' };
  }
}

/**
 * Health state label + symbol pairing.
 * @param {'healthy' | 'warning' | 'critical' | 'unknown'} state
 */
function healthStatePresentation(state) {
  switch (state) {
    case 'healthy':
      return { symbol: '✓', label: 'Healthy', variant: 'healthy' };
    case 'warning':
      return { symbol: '▲', label: 'Warning', variant: 'warning' };
    case 'critical':
      return { symbol: '✕', label: 'Critical', variant: 'critical' };
    default:
      return { symbol: '?', label: 'Unknown', variant: 'unknown' };
  }
}

/**
 * Renders a horizontal telemetry meter bar with clamped width and raw value label.
 * @param {string} label
 * @param {number | null} value
 * @param {string} unit
 * @param {number | null} [fractionOverride]
 */
function renderMeter(label, value, unit, fractionOverride = null) {
  const frac = fractionOverride !== null
    ? fractionOverride
    : value !== null && Number.isFinite(value)
      ? Math.min(1, Math.max(0, value / 100))
      : 0;
  const severity = unit === '%' ? metricSeverity(value) : 'healthy';
  const fill = el('div', { className: `meter-fill meter-fill--${severity}` });
  fill.style.width = `${Math.round(frac * 100)}%`;

  return el('div', { className: 'meter' }, [
    el('div', { className: 'meter-head' }, [
      el('span', { className: 'meter-label', textContent: label }),
      el('span', { className: 'meter-value', textContent: formatMetricValue(value, unit) }),
    ]),
    el('div', {
      className: 'meter-track',
      role: 'progressbar',
      'aria-label': label,
      'aria-valuemin': 0,
      'aria-valuemax': 100,
      'aria-valuenow': Math.round(frac * 100),
    }, [fill]),
  ]);
}

/**
 * Renders one host metric over time with its range, or null when there is no line to draw.
 * @param {string} name
 * @param {import('./host-history.mjs').HostTrend} trend
 * @param {'cpu' | 'memory'} metric
 * @param {string} label
 */
function renderHostTrend(name, trend, metric, label) {
  const points = trendPoints(trend, metric);
  if (points.length < 2) return null;
  const { wrap, geom } = renderSparklineSvg(points, {
    compact: true,
    ariaLabel: `${name} ${label} history`,
    minSpan: TREND_MIN_SPAN_PERCENT,
    unit: '%',
  });
  const seconds = (points[points.length - 1].dateMs - points[0].dateMs) / 1000;
  return el('div', { className: 'host-trend' }, [
    el('div', { className: 'series-summary' }, [
      el('span', { textContent: `${label} over ${formatUptime(seconds)}` }),
      el('span', { textContent: `Min ${formatMetricValue(geom.min)}` }),
      el('span', { textContent: `Avg ${formatMetricValue(geom.avg)}` }),
      el('span', { textContent: `Peak ${formatMetricValue(geom.max)}` }),
    ]),
    wrap,
  ]);
}

/**
 * Renders the body of one WidgetSnapshot according to its family.
 * @param {any} card
 * @param {any} snapshot
 * @param {boolean | { expanded?: boolean, hostFilter?: { attentionOnly: boolean, sortBy: 'default' | 'cpu' | 'memory' | 'disk' }, onHostFilterChange?: () => void }} [optionsOrExpanded]
 */
function renderWidgetBody(card, snapshot, optionsOrExpanded = false) {
  const options = typeof optionsOrExpanded === 'boolean'
    ? { expanded: optionsOrExpanded }
    : (optionsOrExpanded ?? {});
  const expanded = options.expanded === true;
  const body = el('div', { className: 'card-body' });

  if (!snapshot) {
    body.append(el('div', { className: 'empty-state', textContent: 'Awaiting telemetry snapshot for this card.' }));
    return body;
  }

  const val = snapshot.value;
  if (val.family === 'unsupported') {
    body.append(el('div', {
      className: 'empty-state',
      textContent: val.reason || 'This widget has no browser view yet.',
    }));
    return body;
  }

  if (val.family === 'metrics') {
    const rawHosts = val.items ?? [];
    if (rawHosts.length === 0) {
      body.append(el('div', { className: 'empty-state', textContent: 'No computers reported.' }));
      return body;
    }

    const hostFilter = options.hostFilter ?? { attentionOnly: false, sortBy: 'default' };
    if (rawHosts.length > 1 && options.onHostFilterChange) {
      const attentionCount = filterAndSortHosts(rawHosts, { attentionOnly: true }).length;
      const attentionBtn = el('button', {
        type: 'button',
        className: hostFilter.attentionOnly ? 'filter-pill is-active' : 'filter-pill',
        'aria-pressed': hostFilter.attentionOnly ? 'true' : 'false',
        textContent: attentionCount > 0 ? `Attention (${attentionCount})` : 'Attention',
      });
      attentionBtn.addEventListener('click', (event) => {
        event.stopPropagation?.();
        hostFilter.attentionOnly = !hostFilter.attentionOnly;
        options.onHostFilterChange?.();
      });

      const sortLabel = hostFilter.sortBy === 'default' ? 'Sort: Default' : `Sort: ${hostFilter.sortBy.toUpperCase()}`;
      const sortBtn = el('button', {
        type: 'button',
        className: hostFilter.sortBy !== 'default' ? 'filter-pill is-active' : 'filter-pill',
        textContent: sortLabel,
      });
      sortBtn.addEventListener('click', (event) => {
        event.stopPropagation?.();
        const idx = HOST_SORT_MODES.indexOf(hostFilter.sortBy);
        hostFilter.sortBy = HOST_SORT_MODES[(idx + 1) % HOST_SORT_MODES.length];
        options.onHostFilterChange?.();
      });

      body.append(el('div', { className: 'metrics-toolbar', role: 'group', 'aria-label': 'Host filter and sort' }, [
        attentionBtn,
        sortBtn,
      ]));
    }

    const hosts = filterAndSortHosts(rawHosts, hostFilter);
    if (hosts.length === 0) {
      body.append(el('div', { className: 'empty-state', textContent: 'All computers healthy — no hosts need attention.' }));
      return body;
    }

    const list = el('div', { className: 'host-list' });
    for (const host of hosts) {
      const pres = hostStatusPresentation(host.status);
      const chip = el('span', {
        className: `chip chip--${pres.variant}`,
        textContent: `${pres.symbol} ${pres.label}`,
      });
      const bars = el('div', { className: 'host-bars' }, [
        renderMeter('CPU', host.cpu, '%'),
        renderMeter('Memory', host.memory, '%'),
        renderMeter('Disk', host.disk, '%'),
      ]);

      const metaParts = [];
      if (host.outage) metaParts.push(`Down ${formatOutageStart(host.outage, Date.now())}`);
      if (host.temperatureC !== null) metaParts.push(`Temp ${formatMetricValue(host.temperatureC, '°C')}`);
      if (host.bytesPerSecond !== null) metaParts.push(`Net ${formatBytesPerSecond(host.bytesPerSecond)}`);
      if (host.uptimeSeconds !== null) metaParts.push(`Up ${formatUptime(host.uptimeSeconds)}`);
      if (host.loadAverage && host.loadAverage.length > 0) {
        metaParts.push(`Load ${host.loadAverage.map((n) => n.toFixed(2)).join(' ')}`);
      }

      const children = [
        el('div', { className: 'host-row-top' }, [
          el('span', { className: 'host-name', textContent: host.name }),
          chip,
        ]),
        bars,
      ];

      if (metaParts.length > 0) {
        children.push(el('div', { className: 'host-meta-row' }, metaParts.map((text) => el('span', { textContent: text }))));
      }

      const trend = hostTrend(host);
      if (trend) {
        children.push(renderHostTrend(host.name, trend, 'cpu', 'CPU'));
        if (expanded) children.push(renderHostTrend(host.name, trend, 'memory', 'Memory'));
      }

      list.append(el('div', { className: 'host-item' }, children));
    }
    body.append(list);
    return body;
  }

  if (val.family === 'statistics') {
    const selected = selectCardStatistics(card, val.items ?? []);
    if (selected.length === 0) {
      body.append(el('div', { className: 'empty-state', textContent: 'No statistics available.' }));
      return body;
    }
    const grid = el('div', { className: 'stats-grid' });
    for (const stat of selected) {
      const isMissing = stat.value.kind === 'missing';
      grid.append(
        el('div', { className: 'stat-tile' }, [
          el('span', { className: 'stat-label', textContent: stat.label }),
          el('div', { className: 'stat-value-row' }, [
            el('span', {
              className: isMissing ? 'stat-value stat-value--missing' : 'stat-value',
              textContent: stat.value.displayText,
            }),
            !isMissing && stat.unit ? el('span', { className: 'stat-unit', textContent: stat.unit }) : null,
          ]),
        ]),
      );
    }
    body.append(grid);
    return body;
  }

  if (val.family === 'gauges') {
    const items = val.items ?? [];
    if (items.length === 0) {
      body.append(el('div', { className: 'empty-state', textContent: 'No gauges available.' }));
      return body;
    }
    const stack = el('div', { className: 'gauges-stack' });
    for (const gauge of items) {
      const frac = gauge.fraction ?? 0;
      const fill = el('div', {
        className: `meter-fill meter-fill--${gauge.unit === '%' ? metricSeverity(gauge.value) : 'healthy'}`,
      });
      fill.style.width = `${Math.round(frac * 100)}%`;

      stack.append(
        el('div', { className: 'gauge-item' }, [
          el('div', { className: 'gauge-head' }, [
            el('span', { className: 'gauge-title', textContent: gauge.title }),
            el('span', { className: 'gauge-reading', textContent: formatMetricValue(gauge.value, gauge.unit) }),
          ]),
          el('div', {
            className: 'meter-track',
            role: 'progressbar',
            'aria-label': gauge.title,
            'aria-valuemin': gauge.minimum,
            'aria-valuemax': gauge.maximum,
            'aria-valuenow': gauge.value ?? gauge.minimum,
          }, [fill]),
          el('div', { className: 'gauge-scale' }, [
            el('span', { textContent: `${gauge.minimum}${gauge.unit}` }),
            el('span', { textContent: `${gauge.maximum}${gauge.unit}` }),
          ]),
        ]),
      );
    }
    body.append(stack);
    return body;
  }

  if (val.family === 'health') {
    const items = val.items ?? [];
    if (items.length === 0) {
      body.append(el('div', { className: 'empty-state', textContent: 'No health checks reported.' }));
      return body;
    }
    const stack = el('div', { className: 'rows-stack' });
    for (const item of items) {
      const pres = healthStatePresentation(item.state);
      const detail = [item.outage ? `Down ${formatOutageStart(item.outage, Date.now())}` : '', item.detail].filter(Boolean).join(' · ');
      stack.append(
        el('div', { className: 'row-item' }, [
          el('div', { className: 'row-text' }, [
            el('span', { className: 'row-title', textContent: item.title }),
            detail ? el('span', { className: 'row-detail', textContent: detail }) : null,
          ]),
          el('span', {
            className: `chip chip--${pres.variant}`,
            textContent: `${pres.symbol} ${pres.label}`,
          }),
        ]),
      );
    }
    body.append(stack);
    return body;
  }

  if (val.family === 'list') {
    const items = val.items ?? [];
    if (items.length === 0) {
      body.append(el('div', { className: 'empty-state', textContent: 'No items reported.' }));
      return body;
    }
    const stack = el('div', { className: 'rows-stack' });
    for (const item of items) {
      stack.append(
        el('div', { className: 'row-item' }, [
          el('div', { className: 'row-text' }, [
            el('span', { className: 'row-title', textContent: item.title }),
            item.detail ? el('span', { className: 'row-detail', textContent: item.detail }) : null,
          ]),
          el('span', { className: 'chip', textContent: item.state }),
        ]),
      );
    }
    body.append(stack);
    return body;
  }

  if (val.family === 'timeSeries') {
    const items = val.items ?? [];
    if (items.length === 0) {
      body.append(el('div', { className: 'empty-state', textContent: 'No history samples recorded.' }));
      return body;
    }
    for (const series of items) {
      const { wrap, geom } = renderSparklineSvg(series.points ?? [], {
        compact: false,
        ariaLabel: `${series.title} time series`,
        unit: series.unit ? ` ${series.unit}` : '',
      });
      const unitSuffix = series.unit ? ` ${series.unit}` : '';
      const summaryItems = [];
      if (geom.min !== null) summaryItems.push(`Min ${formatMetricValue(geom.min, '')}`);
      if (geom.avg !== null) summaryItems.push(`Avg ${formatMetricValue(geom.avg, '')}`);
      if (geom.max !== null) summaryItems.push(`Peak ${formatMetricValue(geom.max, '')}`);
      summaryItems.push(`${(series.points ?? []).length} pts`);

      body.append(
        el('div', { className: 'series-block' }, [
          el('div', { className: 'series-head' }, [
            el('span', { className: 'series-title', textContent: series.title }),
            el('span', {
              className: 'series-latest',
              textContent: geom.latest !== null ? `${formatMetricValue(geom.latest, '')}${unitSuffix}` : 'Unavailable',
            }),
          ]),
          wrap,
          el('div', { className: 'series-summary' }, summaryItems.map((t) => el('span', { textContent: t }))),
        ]),
      );
    }
    return body;
  }

  return body;
}

/**
 * Formats HH:MM time input value from numeric hour/minute.
 * @param {number} hour
 * @param {number} minute
 */
function formatTimeInput(hour, minute) {
  return `${String(hour).padStart(2, '0')}:${String(minute).padStart(2, '0')}`;
}

/** True once a payload from a source has been accepted. */
function cachedOrLive(state) {
  return state.document.configuration.cards.length > 0 || state.document.sampledAtMs !== null;
}

/**
 * Bootstraps the wall kiosk application when running in a browser document.
 */
export function bootWebKiosk() {
  const root = document.getElementById('kiosk-app');
  if (!root) return null;

  const shiftStage = /** @type {HTMLElement} */ (document.getElementById('pixel-shift-stage'));
  const boardTitleEl = /** @type {HTMLElement} */ (document.getElementById('board-title'));
  const sectionSubtitleEl = /** @type {HTMLElement} */ (document.getElementById('section-subtitle'));
  const freshnessBadgeEl = /** @type {HTMLElement} */ (document.getElementById('freshness-badge'));
  const freshnessLabelEl = /** @type {HTMLElement} */ (document.getElementById('freshness-label'));
  const clockEl = /** @type {HTMLElement} */ (document.getElementById('kiosk-clock'));
  const dateEl = /** @type {HTMLElement} */ (document.getElementById('kiosk-date'));
  const pageIndicatorEl = /** @type {HTMLElement} */ (document.getElementById('page-indicator'));
  const cycleBarEl = /** @type {HTMLElement} */ (document.getElementById('cycle-progress-bar'));
  const statusBannerEl = /** @type {HTMLElement} */ (document.getElementById('status-banner'));
  const bannerHeadingEl = /** @type {HTMLElement} */ (document.getElementById('banner-heading'));
  const bannerDetailEl = /** @type {HTMLElement} */ (document.getElementById('banner-detail'));
  const outageBannerEl = /** @type {HTMLElement} */ (document.getElementById('outage-banner'));
  const outageHeadingEl = /** @type {HTMLElement} */ (document.getElementById('outage-heading'));
  const outageDetailEl = /** @type {HTMLElement} */ (document.getElementById('outage-detail'));
  const gridEl = /** @type {HTMLElement} */ (document.getElementById('dashboard-grid'));
  const pageDotsEl = /** @type {HTMLElement} */ (document.getElementById('page-dots'));
  const footerStatusEl = /** @type {HTMLElement} */ (document.getElementById('footer-status'));

  const btnPrev = /** @type {HTMLButtonElement} */ (document.getElementById('btn-prev-page'));
  const btnNext = /** @type {HTMLButtonElement} */ (document.getElementById('btn-next-page'));
  const btnPause = /** @type {HTMLButtonElement} */ (document.getElementById('btn-pause'));
  const btnRefresh = /** @type {HTMLButtonElement} */ (document.getElementById('btn-refresh'));
  const btnTheme = /** @type {HTMLButtonElement} */ (document.getElementById('btn-theme'));
  const btnFullscreen = /** @type {HTMLButtonElement} */ (document.getElementById('btn-fullscreen'));
  const btnSettings = /** @type {HTMLButtonElement} */ (document.getElementById('btn-settings'));

  const settingsBackdrop = /** @type {HTMLElement} */ (document.getElementById('settings-backdrop'));
  const settingsForm = /** @type {HTMLFormElement} */ (document.getElementById('settings-form'));
  const settingsErrorEl = /** @type {HTMLElement} */ (document.getElementById('settings-error'));
  const btnSettingsClose = /** @type {HTMLButtonElement} */ (document.getElementById('btn-settings-close'));
  const btnDemoMode = /** @type {HTMLButtonElement} */ (document.getElementById('btn-demo-mode'));
  const btnClearCache = /** @type {HTMLButtonElement} */ (document.getElementById('btn-clear-cache'));

  const inputEndpoint = /** @type {HTMLInputElement} */ (document.getElementById('input-endpoint'));
  const inputToken = /** @type {HTMLInputElement} */ (document.getElementById('input-token'));
  const inputTheme = /** @type {HTMLSelectElement} */ (document.getElementById('input-theme'));
  const inputPoll = /** @type {HTMLInputElement} */ (document.getElementById('input-poll'));
  const inputAutoCycle = /** @type {HTMLInputElement} */ (document.getElementById('input-autocycle'));
  const inputCycle = /** @type {HTMLInputElement} */ (document.getElementById('input-cycle'));
  const inputShiftEnabled = /** @type {HTMLInputElement} */ (document.getElementById('input-shift-enabled'));
  const inputShiftPx = /** @type {HTMLInputElement} */ (document.getElementById('input-shift-px'));
  const inputDimEnabled = /** @type {HTMLInputElement} */ (document.getElementById('input-dim-enabled'));
  const inputDimOpacity = /** @type {HTMLInputElement} */ (document.getElementById('input-dim-opacity'));
  const inputDimStart = /** @type {HTMLInputElement} */ (document.getElementById('input-dim-start'));
  const inputDimEnd = /** @type {HTMLInputElement} */ (document.getElementById('input-dim-end'));

  let storage = null;
  try {
    storage = window.localStorage;
  } catch {
    storage = null;
  }

  const cache = new KioskCacheStore(storage);
  const persisted = cache.loadSettings();
  const queryOpts = parseQueryOptions(window.location.search);

  const initialSettings = normalizeKioskSettings({
    ...(persisted ?? {}),
    ...queryOpts,
    dimSchedule: {
      ...(persisted?.dimSchedule ?? {}),
      ...(queryOpts.dimSchedule ?? {}),
    },
  });

  const initialEndpoint = queryOpts.forceDemo
    ? ''
    : (queryOpts.endpointUrl ?? persisted?.endpointUrl ?? '');

  // Ephemeral in-memory session token — intentionally never written to localStorage or URLs.
  let sessionBearerToken = '';
  let wakeLockSentinel = /** @type {any} */ (null);

  const controller = createKioskController({
    settings: initialSettings,
    cache,
    history: new HostHistoryRecorder(storage),
    outages: new HostOutageLog(storage),
    nowMs: Date.now(),
    isOnline: navigator.onLine !== false,
    endpointUrl: initialEndpoint,
    demo: !initialEndpoint && !queryOpts.invalidEndpointMessage,
  });

  if (queryOpts.invalidEndpointMessage) {
    controller.recordFetchFailure(queryOpts.invalidEndpointMessage, Date.now());
  }

  async function requestWakeLock() {
    try {
      const wl = /** @type {any} */ (navigator).wakeLock;
      if (wl && typeof wl.request === 'function' && document.visibilityState === 'visible') {
        wakeLockSentinel = await wl.request('screen');
      }
    } catch {
      // Wake Lock is best-effort on browsers that support it
    }
  }

  function syncSettingsForm(state) {
    inputEndpoint.value = state.endpointUrl || '';
    inputToken.value = sessionBearerToken;
    inputTheme.value = state.settings.theme;
    inputPoll.value = String(state.settings.pollIntervalSeconds);
    inputAutoCycle.checked = state.settings.autoCycle;
    inputCycle.value = String(state.settings.pageCycleIntervalSeconds);
    inputShiftEnabled.checked = state.settings.pixelShiftEnabled;
    inputShiftPx.value = String(state.settings.pixelShiftMaxOffsetPx);
    inputDimEnabled.checked = state.settings.dimSchedule.enabled;
    inputDimOpacity.value = String(state.settings.dimSchedule.dimmedOpacity);
    inputDimStart.value = formatTimeInput(state.settings.dimSchedule.startHour, state.settings.dimSchedule.startMinute);
    inputDimEnd.value = formatTimeInput(state.settings.dimSchedule.endHour, state.settings.dimSchedule.endMinute);
    settingsErrorEl.hidden = true;
    settingsErrorEl.textContent = '';
  }

  let renderedCards = /** @type {unknown[]} */ ([]);
  let renderedAgeEntries = /** @type {Array<{ node: HTMLElement, sampledAtMs: number | null }>} */ ([]);
  let renderedDotsKey = '';
  let renderedSelectedPage = -1;
  /** @type {{ attentionOnly: boolean, sortBy: 'default' | 'cpu' | 'memory' | 'disk' }} */
  const hostFilter = {
    attentionOnly: queryOpts.attentionOnly === true,
    sortBy: queryOpts.hostSort ?? 'default',
  };

  function render(state) {
    const docEl = document.documentElement;
    docEl.setAttribute('data-theme', state.settings.theme);
    docEl.setAttribute('data-accent', state.document.configuration.resolvedAppearance.accent);
    docEl.setAttribute('data-visual-density', state.document.configuration.resolvedVisualDensity);

    const themeColorMeta = document.querySelector('meta[name="theme-color"]');
    if (themeColorMeta) {
      themeColorMeta.setAttribute(
        'content',
        state.settings.theme === 'oled' ? '#000000' : state.settings.theme === 'dark' ? '#0f172a' : '#fffdf8',
      );
    }

    // Apply pixel shift & dim state safely via CSS variables
    const shiftPad = state.settings.pixelShiftEnabled ? Math.max(8, state.settings.pixelShiftMaxOffsetPx + 6) : 12;
    root.style.setProperty('--shift-pad', `${shiftPad}px`);
    root.style.setProperty('--kiosk-opacity', String(state.opacity));
    root.setAttribute('data-dimmed', state.dimmed ? 'true' : 'false');
    shiftStage.style.setProperty('--shift-x', `${state.pixelShift.x}px`);
    shiftStage.style.setProperty('--shift-y', `${state.pixelShift.y}px`);

    // Header text
    boardTitleEl.textContent = state.document.configuration.title;
    sectionSubtitleEl.textContent = state.pageCount > 1
      ? `${state.activePage.title} · Page ${state.pageIndex + 1} of ${state.pageCount}`
      : state.activePage.title;

    // Clock
    const nowDate = new Date(state.nowMs);
    clockEl.textContent = nowDate.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
    dateEl.textContent = nowDate.toLocaleDateString([], { weekday: 'short', month: 'short', day: 'numeric' });

    // Freshness badge
    freshnessBadgeEl.className = `status-pill status-pill--${state.freshness.status}`;
    freshnessLabelEl.textContent = state.freshness.label;

    // Controls
    pageIndicatorEl.textContent = `${state.pageIndex + 1} / ${state.pageCount}`;
    btnPrev.disabled = state.pageCount <= 1;
    btnNext.disabled = state.pageCount <= 1;
    btnPause.textContent = state.paused ? 'Resume' : 'Pause';
    btnPause.setAttribute('aria-pressed', state.paused ? 'true' : 'false');
    btnTheme.textContent = state.settings.theme.toUpperCase();
    btnRefresh.disabled = state.loading;
    btnRefresh.textContent = state.loading ? 'Syncing…' : 'Refresh';

    const pct = state.pageCount > 1 && state.settings.autoCycle && !state.paused && !state.settingsOpen && state.expandedCardIndex === null
      ? Math.round(state.cycleProgress * 100)
      : 0;
    cycleBarEl.style.width = `${pct}%`;

    // Status banner (visible for demo, offline, stale, or errors)
    const showBanner = state.freshness.status !== 'fresh';
    statusBannerEl.hidden = !showBanner;
    if (showBanner) {
      const severity =
        state.freshness.status === 'demo'
          ? 'demo'
          : state.freshness.status === 'error'
            ? 'critical'
            : state.freshness.status.startsWith('offline')
              ? 'offline'
              : 'warning';
      statusBannerEl.setAttribute('data-severity', severity);
      bannerHeadingEl.textContent = state.freshness.label;
      bannerDetailEl.textContent = state.freshness.detail;
    }

    // Outage strip: on every page, because cycling hides the page that shows the host.
    const outage = state.isDemo
      ? null
      : summarizeOutages(state.document.outages, { nowMs: state.nowMs, current: state.freshness.status === 'fresh' });
    outageBannerEl.hidden = outage === null;
    if (outage) outageBannerEl.setAttribute('data-severity', outage.severity);
    // Written only on change, so the 1 Hz tick does not make a screen reader repeat it.
    if (outageHeadingEl.textContent !== (outage?.heading ?? '')) outageHeadingEl.textContent = outage?.heading ?? '';
    if (outageDetailEl.textContent !== (outage?.detail ?? '')) outageDetailEl.textContent = outage?.detail ?? '';

    // Dashboard Grid — exclude volatile per-second age text and keyboard focus from the
    // structural signature so 1 Hz ticks and arrow navigation patch in-place without tearing down SVGs.
    const columns = state.document.configuration.columns;
    gridEl.style.setProperty('--grid-columns', String(columns));
    const snapshotMap = new Map(state.document.snapshots.map((snap) => [snap.id, snap]));
    const cards = state.activePage.cards;

    const signature = [
      state.document,
      state.pageIndex,
      state.expandedCardIndex,
      columns,
      state.isDemo,
      hostFilter.attentionOnly,
      hostFilter.sortBy,
      ...cards.map((card) => {
        const snapshot = snapshotMap.get(card.id);
        return snapshot ? isSnapshotStale(snapshot, state.nowMs) : true;
      }),
    ];
    const cardsChanged =
      signature.length !== renderedCards.length || signature.some((part, i) => part !== renderedCards[i]);
    renderedCards = signature;

    if (cardsChanged) {
      const cardNodes = [];
      const nextAgeEntries = [];
      if (cards.length === 0) {
        cardNodes.push(el('div', { className: 'empty-state', textContent: state.isDemo || cachedOrLive(state) ? 'This page has no widgets configured.' : 'No data from the configured source yet.' }));
      } else {
        cards.forEach((card, index) => {
          const snapshot = snapshotMap.get(card.id) ?? null;
          const stale = snapshot ? isSnapshotStale(snapshot, state.nowMs) : true;
          const isFocused = state.focusedCardIndex === index;
          const isExpanded = state.expandedCardIndex === index;
          const span = widgetSizeSpan(card.size, columns);

          const cardClasses = ['widget-card'];
          if (isFocused) cardClasses.push('is-focused');
          if (isExpanded) cardClasses.push('is-expanded');
          if (stale && !state.isDemo) cardClasses.push('is-stale');

          const badges = [];
          if (snapshot?.config.provenance === 'fixture') {
            badges.push(el('span', { className: 'chip chip--demo', textContent: 'DEMO' }));
          }
          if (snapshot?.issue) {
            const issueText =
              snapshot.issue === 'authentication'
                ? 'Auth required'
                : snapshot.issue === 'unsupported'
                  ? 'Unsupported'
                  : 'Unavailable';
            badges.push(el('span', { className: 'chip chip--critical', textContent: issueText }));
          } else if (stale && !state.isDemo) {
            badges.push(el('span', { className: 'chip chip--stale', textContent: 'Stale' }));
          }

          const sampledAtMs = snapshot?.sampledAtMs ?? null;
          const ageText = sampledAtMs !== null
            ? `Sampled ${formatCompactAge(Math.round((state.nowMs - sampledAtMs) / 1000))}`
            : 'No sample timestamp';
          const ageNode = el('span', { textContent: ageText });
          nextAgeEntries.push({ node: ageNode, sampledAtMs });

          const cardEl = el('article', {
            className: cardClasses.join(' '),
            tabindex: 0,
            'data-card-id': card.id,
            'data-density': card.presentationDensity,
            'aria-label': card.title ?? snapshot?.config.title ?? card.id,
          }, [
            el('div', { className: 'card-header' }, [
              el('div', { className: 'card-title-wrap' }, [
                el('h2', { className: 'card-title', textContent: card.title ?? snapshot?.config.title ?? card.id }),
                el('p', { className: 'card-source', textContent: snapshot?.config.source ?? card.binding.source }),
              ]),
              el('div', { className: 'card-badges' }, badges),
            ]),
            card.notice ? el('p', { className: 'card-notice', textContent: card.notice }) : null,
            renderWidgetBody(card, snapshot, {
              expanded: isExpanded,
              hostFilter,
              onHostFilterChange: () => render(controller.getState()),
            }),
            el('div', { className: 'card-footer' }, [
              ageNode,
              el('span', { textContent: isExpanded ? 'Press Esc to collapse' : card.type }),
            ]),
          ]);

          if (!isExpanded) {
            cardEl.style.gridColumn = `span ${span.columns}`;
            if (span.rows > 1) cardEl.style.gridRow = `span ${span.rows}`;
          }

          cardEl.addEventListener('click', () => {
            controller.toggleCardExpand(index, Date.now());
          });

          cardNodes.push(cardEl);
        });
      }
      gridEl.replaceChildren(...cardNodes);
      renderedAgeEntries = nextAgeEntries;
    } else {
      // Patch live sample ages and focus classes in-place on 1 Hz ticks & D-pad moves
      for (let i = 0; i < renderedAgeEntries.length; i += 1) {
        const entry = renderedAgeEntries[i];
        if (entry.sampledAtMs !== null) {
          const nextAge = `Sampled ${formatCompactAge(Math.round((state.nowMs - entry.sampledAtMs) / 1000))}`;
          if (entry.node.textContent !== nextAge) entry.node.textContent = nextAge;
        }
      }
      for (let i = 0; i < gridEl.children.length; i += 1) {
        const child = gridEl.children[i];
        if (child instanceof HTMLElement && hasClass(child, 'widget-card')) {
          toggleClass(child, 'is-focused', state.focusedCardIndex === i);
        }
      }
    }

    // Move DOM focus when navigated via keyboard/D-pad
    if (state.focusedCardIndex !== null && !state.settingsOpen) {
      const target = gridEl.children[state.focusedCardIndex];
      if (target instanceof HTMLElement && document.activeElement !== target) {
        target.focus({ preventScroll: true });
      }
    }

    // Page dots — rebuild only when the page list changes; update aria-selected in-place
    const dotsKey = state.pages.map((page) => page.title).join('\0');
    if (dotsKey !== renderedDotsKey) {
      renderedDotsKey = dotsKey;
      renderedSelectedPage = state.pageIndex;
      const dots = state.pages.map((page, idx) => {
        const dot = el('button', {
          type: 'button',
          className: 'page-dot',
          role: 'tab',
          'aria-selected': idx === state.pageIndex ? 'true' : 'false',
          'aria-label': `Go to page ${idx + 1}: ${page.title}`,
          title: page.title,
        });
        dot.addEventListener('click', () => controller.goToPage(idx, Date.now()));
        return dot;
      });
      pageDotsEl.replaceChildren(...dots);
    } else if (state.pageIndex !== renderedSelectedPage) {
      renderedSelectedPage = state.pageIndex;
      for (let idx = 0; idx < pageDotsEl.children.length; idx += 1) {
        pageDotsEl.children[idx].setAttribute('aria-selected', idx === state.pageIndex ? 'true' : 'false');
      }
    }

    // Footer telemetry summary
    const shiftStatus = state.settings.pixelShiftEnabled
      ? `OLED shift (${state.pixelShift.x}px, ${state.pixelShift.y}px)`
      : 'OLED shift off';
    const cycleStatus = state.pageCount > 1
      ? state.paused
        ? 'Auto-cycle paused'
        : state.settings.autoCycle
          ? `Next page in ${state.cycleSecondsRemaining}s`
          : 'Auto-cycle off'
      : 'Single page';
    const retryStatus = state.retryAtMs === null || state.isDemo || state.loading
      ? ''
      : ` · Retrying in ${Math.max(0, Math.ceil((state.retryAtMs - state.nowMs) / 1000))}s`;
    footerStatusEl.textContent = `${state.freshness.detail}${retryStatus} · ${cycleStatus} · ${shiftStatus}`;

    // Settings dialog visibility
    const wasHidden = settingsBackdrop.hidden;
    settingsBackdrop.hidden = !state.settingsOpen;
    if (state.settingsOpen && wasHidden) {
      syncSettingsForm(state);
      inputEndpoint.focus();
    }
  }

  const sync = createSyncEngine({
    getTarget() {
      const { endpointUrl, isDemo, settings } = controller.getState();
      return { url: endpointUrl, pollIntervalMs: settings.pollIntervalSeconds * 1000, pollable: Boolean(endpointUrl) && !isDemo };
    },
    getBearerToken: () => sessionBearerToken,
    onStart: () => controller.setLoading(true),
    onPayload: (text, { url, nowMs }) => controller.ingestLivePayload(text, { sourceUrl: url, nowMs }),
    onUnchanged: ({ nowMs }) => controller.confirmUnchanged(nowMs),
    onFailure: ({ message, nowMs, retryAtMs }) => controller.recordFetchFailure(message, nowMs, retryAtMs),
  });

  /** Forgets the current source's requests, schedule and validators. */
  function resetSync() {
    sync.reset();
    controller.setLoading(false);
  }

  async function toggleFullscreen() {
    try {
      if (!document.fullscreenElement) {
        await document.documentElement.requestFullscreen?.();
      } else {
        await document.exitFullscreen?.();
      }
    } catch {
      // Fullscreen may be blocked by browser policy
    }
  }

  // Subscribe renderer
  controller.subscribe(render);

  // Wire controls
  btnPrev.addEventListener('click', () => controller.dispatchKey({ key: 'PageUp' }, Date.now()));
  btnNext.addEventListener('click', () => controller.dispatchKey({ key: 'PageDown' }, Date.now()));
  btnPause.addEventListener('click', () => controller.togglePause(Date.now()));
  btnRefresh.addEventListener('click', () => void sync.refresh());
  btnTheme.addEventListener('click', () => controller.dispatchKey({ key: 't' }, Date.now()));
  btnFullscreen.addEventListener('click', () => void toggleFullscreen());
  btnSettings.addEventListener('click', () => controller.setSettingsOpen(true, Date.now()));
  btnSettingsClose.addEventListener('click', () => controller.setSettingsOpen(false, Date.now()));

  settingsBackdrop.addEventListener('click', (event) => {
    if (event.target === settingsBackdrop) {
      controller.setSettingsOpen(false, Date.now());
    }
  });

  btnDemoMode.addEventListener('click', () => {
    sessionBearerToken = '';
    resetSync();
    controller.updateSettings({ endpointUrl: '' }, Date.now());
    controller.activateDemoMode(Date.now());
    controller.setSettingsOpen(false, Date.now());
  });

  btnClearCache.addEventListener('click', () => {
    cache.clearSnapshot();
    controller.clearHistory();
    settingsErrorEl.hidden = false;
    settingsErrorEl.textContent = 'Offline snapshot, recorded trends and outages cleared.';
  });

  settingsForm.addEventListener('submit', (event) => {
    event.preventDefault();
    const rawUrl = inputEndpoint.value.trim();
    let validatedUrl = '';
    if (rawUrl) {
      try {
        validatedUrl = validateEndpointUrl(rawUrl);
      } catch (err) {
        settingsErrorEl.hidden = false;
        settingsErrorEl.textContent = err instanceof Error ? err.message : 'Invalid URL.';
        return;
      }
    }
    sessionBearerToken = inputToken.value.trim();

    const [startH, startM] = (inputDimStart.value || '23:00').split(':').map(Number);
    const [endH, endM] = (inputDimEnd.value || '06:00').split(':').map(Number);

    controller.updateSettings(
      {
        endpointUrl: validatedUrl,
        theme: inputTheme.value,
        pollIntervalSeconds: Number(inputPoll.value),
        autoCycle: inputAutoCycle.checked,
        pageCycleIntervalSeconds: Number(inputCycle.value),
        pixelShiftEnabled: inputShiftEnabled.checked,
        pixelShiftMaxOffsetPx: Number(inputShiftPx.value),
        dimSchedule: {
          enabled: inputDimEnabled.checked,
          dimmedOpacity: Number(inputDimOpacity.value),
          startHour: Number.isFinite(startH) ? startH : 23,
          startMinute: Number.isFinite(startM) ? startM : 0,
          endHour: Number.isFinite(endH) ? endH : 6,
          endMinute: Number.isFinite(endM) ? endM : 0,
        },
      },
      Date.now(),
    );
    controller.setSettingsOpen(false, Date.now());
    resetSync();
    if (validatedUrl) {
      void sync.refresh();
    } else {
      controller.activateDemoMode(Date.now());
    }
  });

  // Keyboard & TV-remote / D-pad handler
  window.addEventListener('keydown', (event) => {
    const target = event.target;
    const inFormField =
      target instanceof HTMLInputElement ||
      target instanceof HTMLSelectElement ||
      target instanceof HTMLTextAreaElement;
    if (inFormField && event.key !== 'Escape' && event.key !== 'GoBack') {
      return;
    }

    // A focused button keeps its native activation (keyboard users reach it with Tab).
    if (target instanceof HTMLButtonElement && ['Enter', ' ', 'Select'].includes(event.key)) {
      return;
    }

    const { action } = controller.dispatchKey(
      { key: event.key, altKey: event.altKey, ctrlKey: event.ctrlKey, metaKey: event.metaKey },
      Date.now(),
    );
    if (!action.handled) return;
    event.preventDefault();
    if (action.type === 'toggle-demo') resetSync();
    if (action.type === 'refresh') void sync.refresh();
    if (action.type === 'toggle-fullscreen') void toggleFullscreen();
  });

  // Wake dimmed display on pointer/touch activity
  window.addEventListener('pointerdown', () => {
    if (controller.getState().dimmed) {
      controller.dispatchKey({ key: 'Escape' }, Date.now());
    }
  }, { passive: true });

  window.addEventListener('online', () => {
    controller.setOnline(true, Date.now());
    sync.networkRestored();
  });
  window.addEventListener('offline', () => {
    controller.setOnline(false, Date.now());
  });
  document.addEventListener('visibilitychange', () => {
    sync.setVisible(document.visibilityState === 'visible');
    if (document.visibilityState === 'visible') {
      void requestWakeLock();
      controller.tick(Date.now());
    }
  });

  sync.setVisible(document.visibilityState === 'visible');

  // Boot sequence: restore offline cache first if configured, then poll live
  if (initialEndpoint) {
    controller.restoreFromCache(Date.now());
    render(controller.getState());
    void sync.refresh();
  } else {
    render(controller.getState());
  }

  void requestWakeLock();

  // 1-second tick updates clock, cycle progress, OLED shift, dim state, and staleness
  window.setInterval(() => {
    controller.tick(Date.now());
  }, 1_000);

  return { controller, sync };
}

if (typeof window !== 'undefined' && typeof document !== 'undefined') {
  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', () => bootWebKiosk(), { once: true });
  } else {
    bootWebKiosk();
  }
}
