// @ts-check
/**
 * Miradita CLI — Commands.
 *
 * Parsing, bounds, requests and trends come from the web kiosk's DOM-free modules, so the
 * terminal and the wall accept the same payloads under the same rules.
 *
 * Security invariants:
 * - The bearer token comes from the environment, never from arguments, and is never printed.
 * - Endpoint query strings are never printed.
 * - Everything a source sends is stripped of control characters before it reaches the terminal.
 */

import { createReadStream } from 'node:fs';
import { parseArgs } from 'node:util';
import {
  ContractValidationError,
  isCredentialLikeKey,
  mapCardTypeToFamily,
  parseDashboardConfiguration,
  parseKioskPayload,
  stripControlChars,
  validateEndpointUrl,
} from '../../web-kiosk/src/contracts.mjs';
import { HostHistoryRecorder } from '../../web-kiosk/src/host-history.mjs';
import { createSyncEngine } from '../../web-kiosk/src/sync-engine.mjs';
import { buildReport, reportToJson } from './report.mjs';
import { renderReport } from './render.mjs';

export const EXIT = Object.freeze({ ok: 0, attention: 1, usage: 2, unavailable: 3 });
const DEFAULT_INTERVAL_SECONDS = 30;
/** Layout budget plus the import evidence an app export may carry, with room to spare. */
const MAX_FILE_BYTES = 4 * 1_048_576;

const HELP = `Miradita in the terminal.

Usage:
  miradita status [--endpoint <url> | --file <path>]    Print the fleet once
  miradita watch [--endpoint <url>] [--interval <sec>]  Keep it on screen (q quits, r refreshes)
  miradita validate-config <file|->                     Check a dashboard configuration

Source:
  --endpoint <url>   /v1/eink-snapshot, a kiosk bundle, or a Beszel systems record page
                     Defaults to MIRADITA_ENDPOINT
  --file <path|->    Read a saved payload instead ("status" only)

Options:
  --json             Machine-readable output; "watch" prints one object per line
  --interval <sec>   Seconds between polls, 5 to 3600
  --no-color         Plain text (also NO_COLOR, or when output is not a terminal)
  -h, --help

Environment:
  MIRADITA_TOKEN     Bearer token for the endpoint

Exit codes:
  0  healthy, or the configuration is valid
  1  something needs attention, or data is stale or missing, or the configuration is invalid
  2  wrong usage or unreadable file
  3  the source could not be reached or understood
`;

class UsageError extends Error {}

/**
 * @typedef {object} Io
 * @property {NodeJS.WriteStream} stdout
 * @property {NodeJS.WriteStream} stderr
 * @property {NodeJS.ReadStream} stdin
 * @property {NodeJS.ProcessEnv} env
 */

const messageOf = (/** @type {unknown} */ err) => stripControlChars(err instanceof Error ? err.message : String(err), { collapseWhitespace: true });

/** The endpoint without its query, which can hold credentials. */
function displayUrl(/** @type {string} */ url) {
  const { origin, pathname } = new URL(url);
  return origin + pathname;
}

async function readInput(/** @type {string} */ path, /** @type {Io} */ io) {
  try {
    const chunks = [];
    let total = 0;
    for await (const chunk of path === '-' ? io.stdin : createReadStream(path)) {
      total += chunk.length;
      if (total > MAX_FILE_BYTES) throw new UsageError('Input is larger than 4 MiB.');
      chunks.push(Buffer.from(chunk));
    }
    // Unlike toString, TextDecoder drops the byte order mark some editors add.
    return new TextDecoder().decode(Buffer.concat(chunks));
  } catch (err) {
    throw err instanceof UsageError ? err : new UsageError(`Cannot read ${path === '-' ? 'standard input' : path}: ${messageOf(err)}`);
  }
}

/** A payload must carry data; a bare layout would otherwise report every card as failing. */
function parsePayload(/** @type {string} */ text) {
  const document = parseKioskPayload(text);
  if (document.payloadType === 'dashboard-configuration') {
    throw new ContractValidationError('INVALID_SCHEMA', 'This is a dashboard configuration without data. Check it with "validate-config".');
  }
  return document;
}

function endpointFrom(/** @type {string | undefined} */ option, /** @type {Io} */ io) {
  const raw = option ?? io.env.MIRADITA_ENDPOINT;
  if (!raw) throw new UsageError('No source. Pass --endpoint <url> or set MIRADITA_ENDPOINT.');
  try {
    return validateEndpointUrl(raw);
  } catch (err) {
    throw new UsageError(messageOf(err));
  }
}

/** Checked here because fetch quotes an unusable header value, token included, in its error. */
function tokenFrom(/** @type {Io} */ io) {
  const token = (io.env.MIRADITA_TOKEN ?? '').trim();
  if (/[^\x21-\x7e]/.test(token)) throw new UsageError('MIRADITA_TOKEN contains spaces, line breaks or other characters a token cannot have.');
  return token;
}

const usesColor = (/** @type {any} */ values, /** @type {Io} */ io) =>
  !values['no-color'] && !io.env.NO_COLOR && Boolean(io.stdout.isTTY) && io.env.TERM !== 'dumb';

async function status(/** @type {any} */ values, /** @type {Io} */ io) {
  let document = /** @type {any} */ (null);
  let failure = '';
  if (values.file !== undefined) {
    if (values.endpoint !== undefined) throw new UsageError('Use either --file or --endpoint.');
    const text = await readInput(values.file, io);
    try {
      document = parsePayload(text);
    } catch (err) {
      failure = messageOf(err);
    }
  } else {
    const url = endpointFrom(values.endpoint, io);
    const token = tokenFrom(io);
    const sync = createSyncEngine({
      getTarget: () => ({ url, pollIntervalMs: DEFAULT_INTERVAL_SECONDS * 1000, pollable: false }),
      getBearerToken: () => token,
      onPayload: (text) => { document = parsePayload(text); },
      onUnchanged: () => {},
      onFailure: ({ message }) => { failure = `${displayUrl(url)}: ${stripControlChars(message, { collapseWhitespace: true })}`; },
    });
    await sync.refresh();
    sync.reset();
  }

  const nowMs = Date.now();
  if (!document) {
    if (values.json) io.stdout.write(`${JSON.stringify({ version: 1, checkedAt: new Date(nowMs).toISOString(), status: 'unavailable', error: failure }, null, 2)}\n`);
    else io.stderr.write(`miradita: ${failure}\n`);
    return EXIT.unavailable;
  }
  const report = buildReport(document, nowMs);
  if (values.json) {
    io.stdout.write(`${JSON.stringify(reportToJson(report, nowMs), null, 2)}\n`);
  } else {
    // Piped output has no width; keep every column.
    const lines = renderReport(report, { nowMs, width: io.stdout.columns || 200, color: usesColor(values, io) });
    io.stdout.write(`${lines.join('\n')}\n`);
  }
  return report.status === 'ok' ? EXIT.ok : EXIT.attention;
}

async function watch(/** @type {any} */ values, /** @type {Io} */ io) {
  if (values.file !== undefined) throw new UsageError('"watch" polls an endpoint; use "status" with --file.');
  const interval = Number(values.interval ?? DEFAULT_INTERVAL_SECONDS);
  if (!Number.isInteger(interval) || interval < 5 || interval > 3_600) throw new UsageError('--interval must be 5 to 3600 seconds.');
  const url = endpointFrom(values.endpoint, io);
  const token = tokenFrom(io);
  const pollIntervalMs = interval * 1000;
  const live = Boolean(io.stdout.isTTY) && !values.json;
  const color = usesColor(values, io);
  // In memory only: trends last as long as the command runs.
  const history = new HostHistoryRecorder(null);

  let document = /** @type {any} */ (null);
  let failure = /** @type {{ message: string, retryAtMs: number } | null} */ (null);
  let refreshing = false;

  function draw() {
    const nowMs = Date.now();
    const width = io.stdout.columns || 80;
    const rows = io.stdout.rows || 24;
    const state = refreshing
      ? 'refreshing'
      : failure ? `${failure.message} Retrying in ${Math.max(0, Math.ceil((failure.retryAtMs - nowMs) / 1000))}s` : displayUrl(url);
    const footer = `${state} · r refresh · q quit`;
    const lines = document
      ? renderReport(buildReport(document, nowMs), { nowMs, width, color, maxRows: rows, footer })
      : renderReport({ title: 'Miradita', synthetic: false, sampledAtMs: null, stale: true, status: 'warning', hosts: [], alerts: [], widgets: [], notices: [failure ? 'No data yet' : 'Connecting'] }, { nowMs, width, color, maxRows: rows, footer }).filter((_, i) => i !== 1);
    io.stdout.write(`\x1b[H${lines.map((line) => `${line}\x1b[K`).join('\r\n')}\x1b[J`);
  }

  /** Non-interactive output: one JSON object or one text block per result. */
  function emit() {
    const nowMs = Date.now();
    if (values.json) {
      const value = failure
        ? { version: 1, checkedAt: new Date(nowMs).toISOString(), status: 'unavailable', error: failure.message }
        : reportToJson(buildReport(document, nowMs), nowMs);
      io.stdout.write(`${JSON.stringify(value)}\n`);
    } else if (failure) {
      io.stdout.write(`${new Date(nowMs).toISOString()} ${failure.message}\n\n`);
    } else {
      io.stdout.write(`${renderReport(buildReport(document, nowMs), { nowMs, width: 200, color: false }).join('\n')}\n\n`);
    }
  }

  function settled() {
    refreshing = false;
    if (live) draw();
    else emit();
  }

  const sync = createSyncEngine({
    getTarget: () => ({ url, pollIntervalMs, pollable: true }),
    getBearerToken: () => token,
    onStart: () => {
      refreshing = true;
      if (live) draw();
    },
    onPayload: (text, { nowMs }) => {
      const next = parsePayload(text);
      history.record(next, { source: url, nowMs, pollIntervalMs });
      document = next;
      failure = null;
      settled();
    },
    onUnchanged: () => {
      failure = null;
      settled();
    },
    onFailure: ({ message, retryAtMs }) => {
      failure = { message: stripControlChars(message, { collapseWhitespace: true }), retryAtMs };
      settled();
    },
  });

  const { promise: stopped, resolve: stop } = Promise.withResolvers();
  const onStop = () => stop(undefined);
  const signals = /** @type {const} */ (['SIGINT', 'SIGTERM', 'SIGHUP']);
  const onKey = (/** @type {Buffer} */ key) => {
    const text = key.toString();
    if (text === 'q' || text === '\x03') stop(undefined);
    else if (text === 'r' && !refreshing) void sync.refresh();
  };
  const readsKeys = live && Boolean(io.stdin.isTTY);
  let ticker = /** @type {NodeJS.Timeout | undefined} */ (undefined);

  for (const signal of signals) process.on(signal, onStop);
  // A closed pipe has nobody left to print for.
  io.stdout.on('error', onStop);
  try {
    if (live) {
      io.stdout.write('\x1b[?1049h\x1b[?25l');
      io.stdout.on('resize', draw);
      ticker = setInterval(draw, 1000);
    }
    if (readsKeys) {
      io.stdin.setRawMode(true);
      io.stdin.on('data', onKey);
      io.stdin.resume();
    }
    void sync.refresh();
    await stopped;
  } finally {
    // Whatever ends the command, the terminal goes back to how it was.
    sync.reset();
    clearInterval(ticker);
    for (const signal of signals) process.off(signal, onStop);
    io.stdout.off('error', onStop);
    if (readsKeys) {
      io.stdin.off('data', onKey);
      io.stdin.setRawMode(false);
      io.stdin.pause();
    }
    if (live) {
      io.stdout.off('resize', draw);
      io.stdout.write('\x1b[?25h\x1b[?1049l');
    }
  }
  return EXIT.ok;
}

async function validateConfig(/** @type {any} */ values, /** @type {string | undefined} */ path, /** @type {Io} */ io) {
  if (!path) throw new UsageError('validate-config needs a file, or - for standard input.');
  const text = await readInput(path, io);
  try {
    let data;
    try {
      data = JSON.parse(text);
    } catch {
      throw new ContractValidationError('INVALID_JSON', 'Configuration is not valid JSON.');
    }
    // App exports may carry import evidence, which has its own budget and rules in DashboardCore.
    const { importEvidence, ...layout } = data !== null && typeof data === 'object' && !Array.isArray(data) ? data : { ...null };
    const config = parseDashboardConfiguration(Array.isArray(data) || data === null || typeof data !== 'object' ? data : layout);

    const warnings = [];
    for (const card of config.cards) {
      const name = card.title ?? card.id;
      if (mapCardTypeToFamily(card.type) === 'unsupported') warnings.push(`${name}: card type "${card.type}" shows as a placeholder.`);
      const hidden = (card.binding.fieldKeys ?? []).filter(isCredentialLikeKey);
      if (hidden.length > 0) warnings.push(`${name}: ${hidden.join(', ')} looks like a credential and is never displayed.`);
    }
    if (importEvidence !== undefined && importEvidence !== null) warnings.push('Import evidence is present but not checked.');

    if (values.json) {
      io.stdout.write(`${JSON.stringify({ version: 1, valid: true, title: config.title, columns: config.columns, sections: config.orderedSections.length, cards: config.cards.length, warnings }, null, 2)}\n`);
    } else {
      const count = (/** @type {number} */ n, /** @type {string} */ noun) => `${n} ${noun}${n === 1 ? '' : 's'}`;
      io.stdout.write(`Valid: ${config.title} (${count(config.cards.length, 'card')}, ${count(config.orderedSections.length, 'section')}, ${count(config.columns, 'column')})\n`);
      for (const warning of warnings) io.stdout.write(`Warning: ${warning}\n`);
    }
    return EXIT.ok;
  } catch (err) {
    if (!(err instanceof ContractValidationError)) throw err;
    if (values.json) io.stdout.write(`${JSON.stringify({ version: 1, valid: false, error: { code: err.code, message: messageOf(err), path: err.path || null } }, null, 2)}\n`);
    else io.stderr.write(`Invalid: ${messageOf(err)}\n`);
    return EXIT.attention;
  }
}

/**
 * @param {string[]} argv
 * @param {Io} [io]
 * @returns {Promise<number>} The exit code.
 */
export async function main(argv, io = /** @type {any} */ (process)) {
  try {
    let parsed;
    try {
      parsed = parseArgs({
        args: argv,
        allowPositionals: true,
        options: {
          endpoint: { type: 'string' },
          file: { type: 'string' },
          interval: { type: 'string' },
          json: { type: 'boolean' },
          'no-color': { type: 'boolean' },
          help: { type: 'boolean', short: 'h' },
        },
      });
    } catch (err) {
      throw new UsageError(messageOf(err));
    }
    const { values, positionals: [command, ...rest] } = parsed;
    if (values.help || command === 'help') {
      io.stdout.write(HELP);
      return EXIT.ok;
    }
    if (rest.length > (command === 'validate-config' ? 1 : 0)) {
      // Not echoed: it may be an endpoint with a credential in its query.
      throw new UsageError('Unexpected argument. Pass a source with --endpoint or --file.');
    };
    switch (command) {
      case 'status': return await status(values, io);
      case 'watch': return await watch(values, io);
      case 'validate-config': return await validateConfig(values, rest[0], io);
      default: throw new UsageError(command ? 'Unknown command.' : 'No command.');
    }
  } catch (err) {
    if (!(err instanceof UsageError)) throw err;
    io.stderr.write(`miradita: ${err.message}\nRun "miradita --help" for usage.\n`);
    return EXIT.usage;
  }
}
