// @ts-check
/**
 * Miradita CLI — Terminal Rendering.
 *
 * Pure functions from a report to lines no wider than the terminal. Every state has its own
 * symbol and word, so nothing depends on color.
 */

import { formatCompactAge } from '../../web-kiosk/src/kiosk-engine.mjs';

const CODES = Object.freeze({ bold: 1, dim: 2, red: 31, green: 32, yellow: 33, cyan: 36 });
const SPARKS = '▁▂▃▄▅▆▇█';
const TREND_WIDTH = 16;
const segmenter = new Intl.Segmenter(undefined, { granularity: 'grapheme' });
const WIDE = /^(?:\p{Emoji_Presentation}|\p{Extended_Pictographic}\uFE0F|[\u1100-\u115F\u2E80-\uA4CF\uAC00-\uD7A3\uF900-\uFAFF\uFE30-\uFE6F\uFF00-\uFF60\uFFE0-\uFFE6]|[\u{20000}-\u{3FFFD}])/u;
const ZERO = /^[\p{Mark}\p{Default_Ignorable_Code_Point}]+$/u;

/** @typedef {keyof typeof CODES} Style */
/** @typedef {{ text: string, style?: Style }} Cell */

const graphemeWidth = (/** @type {string} */ g) => (ZERO.test(g) ? 0 : WIDE.test(g) ? 2 : 1);

/** Terminal columns a plain string occupies. */
export function displayWidth(/** @type {string} */ text) {
  let width = 0;
  for (const { segment } of segmenter.segment(text)) width += graphemeWidth(segment);
  return width;
}

/** Shortens text to `width` columns, ending in `…` when something was cut. */
export function truncate(/** @type {string} */ text, /** @type {number} */ width) {
  if (width <= 0) return '';
  if (displayWidth(text) <= width) return text;
  let result = '';
  let used = 0;
  for (const { segment } of segmenter.segment(text)) {
    const next = graphemeWidth(segment);
    if (used + next > width - 1) break;
    result += segment;
    used += next;
  }
  return `${result}…`;
}

/** @param {boolean} color */
const painter = (color) => (/** @type {string} */ text, /** @type {Style | undefined} */ style) =>
  (color && style && text ? `\x1b[${CODES[style]}m${text}\x1b[0m` : text);

/**
 * A 0–100% sparkline of the most recent samples, with a space wherever the history has a gap.
 * @param {Array<{ value: number, segment: number }>} points
 * @param {number} [width]
 */
export function sparkline(points, width = TREND_WIDTH) {
  let text = '';
  let segment = points[0]?.segment;
  for (const point of points) {
    if (point.segment !== segment) text += ' ';
    segment = point.segment;
    const level = Math.floor((Math.min(100, Math.max(0, point.value)) / 100) * SPARKS.length);
    text += SPARKS[Math.min(SPARKS.length - 1, level)];
  }
  return text.slice(-width).trimStart();
}

export function formatRate(/** @type {number | null} */ bytes) {
  if (bytes === null || bytes < 0) return '—';
  let value = bytes;
  let unit = 0;
  const units = ['B', 'K', 'M', 'G', 'T'];
  while (value >= 1_024 && unit < units.length - 1) {
    value /= 1_024;
    unit += 1;
  }
  return `${unit === 0 ? Math.round(value) : value.toFixed(1)}${units[unit]}/s`;
}

export function formatUptime(/** @type {number | null} */ seconds) {
  if (seconds === null || seconds < 0) return '—';
  const minutes = Math.floor(seconds / 60);
  if (minutes < 60) return `${minutes}m`;
  if (minutes < 1_440) return `${Math.floor(minutes / 60)}h ${minutes % 60}m`;
  return `${Math.floor(minutes / 1_440)}d ${Math.floor((minutes % 1_440) / 60)}h`;
}

/** @returns {Cell} */
function percentCell(/** @type {number | null} */ value) {
  if (value === null) return { text: '—', style: 'dim' };
  return { text: `${value.toFixed(1)}%`, style: value >= 90 ? 'red' : value >= 75 ? 'yellow' : undefined };
}

const HOST_STATES = Object.freeze({
  up: /** @type {Cell} */ ({ text: '● Up', style: 'green' }),
  down: /** @type {Cell} */ ({ text: '✕ Down', style: 'red' }),
  paused: /** @type {Cell} */ ({ text: '‖ Paused', style: 'yellow' }),
  pending: /** @type {Cell} */ ({ text: '◷ Pending', style: 'yellow' }),
  unknown: /** @type {Cell} */ ({ text: '? Unknown', style: 'dim' }),
});

/** In display order. When the terminal is narrow, the highest `drop` goes first. */
const HOST_COLUMNS = /** @type {Array<{ title: string, drop: number, right?: boolean, cell: (host: any) => Cell }>} */ ([
  { title: 'STATE', drop: 0, cell: (host) => HOST_STATES[/** @type {keyof typeof HOST_STATES} */ (host.status)] },
  { title: 'COMPUTER', drop: 0, cell: (host) => ({ text: host.name, style: 'bold' }) },
  { title: 'CPU', drop: 1, right: true, cell: (host) => percentCell(host.cpu) },
  { title: 'MEMORY', drop: 2, right: true, cell: (host) => percentCell(host.memory) },
  { title: 'DISK', drop: 3, right: true, cell: (host) => percentCell(host.disk) },
  { title: 'TEMP', drop: 5, right: true, cell: (host) => ({ text: host.temperatureC === null ? '—' : `${Math.round(host.temperatureC)}°C` }) },
  { title: 'NET', drop: 6, right: true, cell: (host) => ({ text: formatRate(host.bytesPerSecond) }) },
  { title: 'UPTIME', drop: 7, right: true, cell: (host) => ({ text: formatUptime(host.uptimeSeconds) }) },
  { title: 'CPU TREND', drop: 4, cell: (host) => ({ text: sparkline(host.cpuTrend), style: 'cyan' }) },
]);

/**
 * @param {any[]} hosts
 * @param {number} width
 * @param {ReturnType<typeof painter>} paint
 */
function hostTable(hosts, width, paint) {
  const NAME = 1;
  let columns = HOST_COLUMNS
    .map((column, index) => ({ ...column, index, cells: hosts.map(column.cell) }))
    // A column nobody has data for is noise.
    .filter((column) => column.drop < 4 || column.cells.some((cell) => cell.text !== '' && cell.text !== '—'))
    .map((column) => ({ ...column, width: Math.max(column.title.length, ...column.cells.map((cell) => displayWidth(cell.text))) }));
  const total = () => columns.reduce((sum, column) => sum + column.width + 2, -2);
  const name = /** @type {(typeof columns)[number]} */ (columns.find((column) => column.index === NAME));
  const fullName = name.width;
  // Long names give way before a column does, down to a width that still tells hosts apart.
  const shortName = Math.min(fullName, 16);
  name.width = shortName;
  while (total() > width) {
    const drop = Math.max(...columns.map((column) => column.drop));
    if (drop === 0) break;
    columns = columns.filter((column) => column.drop !== drop);
  }
  if (total() > width) {
    // Too narrow for the word; the symbol alone still tells states apart.
    const state = columns[0];
    state.title = '';
    state.cells = state.cells.map((cell) => ({ ...cell, text: cell.text.slice(0, 1) }));
    state.width = 1;
  }
  name.width = Math.max(1, Math.min(fullName, shortName + width - total()));

  const line = (/** @type {(column: (typeof columns)[number]) => Cell} */ cellOf) => columns.map((column, i) => {
    const cell = cellOf(column);
    const text = truncate(cell.text, column.width);
    const pad = ' '.repeat(column.width - displayWidth(text));
    if (column.right) return pad + paint(text, cell.style);
    return paint(text, cell.style) + (i === columns.length - 1 ? '' : pad);
  }).join('  ');
  return [
    line((column) => ({ text: column.title, style: 'dim' })),
    ...hosts.map((_, row) => line((column) => column.cells[row])),
  ];
}

/** @returns {string[]} */
function widgetLines(/** @type {any} */ widget) {
  if (widget.family === 'unsupported') return [widget.reason ?? 'Unsupported widget'];
  if (widget.items.length === 0) return ['Nothing reported'];
  return widget.items.map((/** @type {any} */ item) => {
    const unit = item.unit ? (item.unit === '%' ? '%' : ` ${item.unit}`) : '';
    switch (widget.family) {
      case 'statistics': return `${item.label}: ${item.value.displayText}${item.value.kind === 'missing' ? '' : unit}`;
      case 'gauges': return `${item.title}: ${item.value === null ? '—' : `${Number(item.value.toFixed(1))}${unit}`}`;
      case 'health': return `${item.title}: ${item.state}${item.detail ? ` (${item.detail})` : ''}`;
      case 'list': return `${item.title}: ${item.state}${item.detail ? ` (${item.detail})` : ''}`;
      default: {
        const latest = item.points.at(-1);
        return `${item.title}: ${latest ? `${Number(latest.value.toFixed(1))}${unit}` : '—'}`;
      }
    }
  });
}

/**
 * @param {ReturnType<typeof import('./report.mjs').buildReport>} report
 * @param {{ nowMs: number, width: number, color: boolean, maxRows?: number, footer?: string }} options
 *   `maxRows` bounds the whole frame; what does not fit is counted, never silently cut.
 * @returns {string[]}
 */
export function renderReport(report, { nowMs, width, color, maxRows = Infinity, footer }) {
  const paint = painter(color);
  const plain = (/** @type {string} */ text, /** @type {Style | undefined} */ style = undefined) => paint(truncate(text, width), style);

  const up = report.hosts.filter((host) => host.status === 'up').length;
  const facts = [
    report.hosts.length > 0 ? `${up} of ${report.hosts.length} up` : null,
    report.alerts.length > 0 ? `${report.alerts.length} alert${report.alerts.length === 1 ? '' : 's'}` : 'no alerts',
    report.sampledAtMs === null ? 'no sample time' : `sampled ${formatCompactAge((nowMs - report.sampledAtMs) / 1000)}`,
    report.stale ? 'STALE' : null,
    report.synthetic ? 'SYNTHETIC DATA' : null,
  ].filter(Boolean).join(' · ');
  const head = [
    plain(report.title, 'bold'),
    plain(facts, report.status === 'critical' ? 'red' : report.status === 'warning' ? 'yellow' : 'green'),
    ...report.notices.map((notice) => plain(notice, 'yellow')),
  ];

  /** @type {string[]} */
  const body = [];
  if (report.alerts.length > 0) {
    body.push('', plain('ALERTS', 'dim'));
    for (const alert of report.alerts) {
      const critical = alert.severity === 'critical';
      body.push(plain(`${critical ? '✕ Critical' : '▲ Warning '}  ${alert.subject}: ${alert.message}`, critical ? 'red' : 'yellow'));
    }
  }
  if (report.hosts.length > 0) body.push('', ...hostTable(report.hosts, width, paint));
  for (const widget of report.widgets) {
    body.push('', plain(`${widget.title}${widget.stale ? ' (stale)' : ''}`, 'bold'), ...widgetLines(widget).map((line) => plain(`  ${line}`)));
  }
  if (report.hosts.length === 0 && report.widgets.length === 0) body.push('', 'No computers reported.');

  const tail = footer === undefined ? [] : ['', plain(footer, 'dim')];
  const room = maxRows - head.length - tail.length;
  if (body.length > room) {
    const kept = Math.max(0, room - 1);
    body.splice(kept, Infinity, plain(`… ${body.length - kept} more lines; enlarge the terminal or run "status"`, 'dim'));
  }
  return [...head, ...body, ...tail].slice(0, maxRows);
}
