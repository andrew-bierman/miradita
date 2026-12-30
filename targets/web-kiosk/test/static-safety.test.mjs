import { describe, test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { resolve } from 'node:path';

import {
  buildSparklineSegments,
  formatBytesPerSecond,
  formatMetricValue,
  formatUptime,
  metricSeverity,
  parseQueryOptions,
} from '../src/app.mjs';
import { readBoundedResponseText } from '../src/sync-engine.mjs';

const kioskRoot = fileURLToPath(new URL('../', import.meta.url));
const sourceFiles = ['src/contracts.mjs', 'src/kiosk-engine.mjs', 'src/host-history.mjs', 'src/sync-engine.mjs', 'src/app.mjs'];

describe('Static XSS, CSP, zero-dependency, and accessibility safety checks', () => {
  test('zero innerHTML, outerHTML, insertAdjacentHTML, document.write, eval, or dynamic Function in source', () => {
    const forbidden = [
      /\binnerHTML\b/,
      /\bouterHTML\b/,
      /\binsertAdjacentHTML\b/,
      /\bdocument\.write\b/,
      /\beval\s*\(/,
      /\bnew\s+Function\b/,
    ];
    for (const rel of sourceFiles) {
      const text = readFileSync(resolve(kioskRoot, rel), 'utf8');
      // Strip comment lines before checking identifiers
      const codeOnly = text
        .replace(/\/\*[\s\S]*?\*\//g, '')
        .replace(/\/\/.*$/gm, '');
      for (const pattern of forbidden) {
        assert.doesNotMatch(codeOnly, pattern, `${rel} matched forbidden DOM/JS sink ${pattern}`);
      }
    }
  });

  test('index.html has semantic landmarks, strict CSP, zero inline scripts/handlers, and zero external CDNs', () => {
    const html = readFileSync(resolve(kioskRoot, 'index.html'), 'utf8');
    assert.match(html, /<html\b[^>]*lang="en"/);
    assert.match(html, /<meta\b[^>]*name="viewport"/);
    assert.match(html, /<meta\b[^>]*http-equiv="Content-Security-Policy"/);
    assert.match(html, /script-src 'self'/);
    assert.doesNotMatch(html, /frame-ancestors/, 'frame-ancestors is ignored inside meta CSP tags');
    assert.equal((html.match(/<h1\b/g) ?? []).length, 1);
    assert.match(html, /<main\b[^>]*id="main"/);
    assert.match(html, /href="#main"/);
    assert.match(html, /<header\b/);
    assert.match(html, /<footer\b/);
    assert.match(html, /<script\s+type="module"\s+src="\.\/src\/app\.mjs"><\/script>/);

    // Zero inline event handlers or external CDN scripts/styles
    assert.doesNotMatch(html, /\son[a-z]+\s*=/i);
    assert.doesNotMatch(html, /<script(?![^>]*src="\.\/src\/app\.mjs")/i);
    assert.doesNotMatch(html, /(?:src|href)="https?:\/\//i);
  });

  test('styles.css defines OLED, dark, and light themes with zero external @import or remote assets', () => {
    const css = readFileSync(resolve(kioskRoot, 'styles.css'), 'utf8');
    assert.match(css, /--bg-canvas:\s*#000000/);
    assert.match(css, /:root\[data-theme="dark"\]/);
    assert.match(css, /:root\[data-theme="light"\]/);
    assert.match(css, /@media\s*\(prefers-reduced-motion:\s*reduce\)/);
    assert.doesNotMatch(css, /@import\b|url\(\s*['"]?https?:/i);
  });
});

describe('App formatting, query parsing, sparklines, and bounded response reader', () => {
  test('formats throughput, uptime, metric values, and severity thresholds', () => {
    assert.equal(formatBytesPerSecond(512), '512 B/s');
    assert.equal(formatBytesPerSecond(2048), '2.0 KB/s');
    assert.equal(formatBytesPerSecond(1_572_864), '1.5 MB/s');
    assert.equal(formatBytesPerSecond(null), '—');

    assert.equal(formatUptime(900), '15m');
    assert.equal(formatUptime(7_500), '2h 5m');
    assert.equal(formatUptime(176_400), '2d 1h');
    assert.equal(formatUptime(null), '—');

    assert.equal(formatMetricValue(42.0, '%'), '42%');
    assert.equal(formatMetricValue(42.64, '%'), '42.6%');
    assert.equal(formatMetricValue(null, '%'), 'Unavailable');

    assert.equal(metricSeverity(40), 'healthy');
    assert.equal(metricSeverity(80), 'warning');
    assert.equal(metricSeverity(92), 'critical');
    assert.equal(metricSeverity(null), 'unknown');
  });

  test('parseQueryOptions validates endpoints and rejects javascript: URLs safely', () => {
    const ok = parseQueryOptions('?eink=https://status.example.com/v1/eink-snapshot&theme=light&cycle=15&poll=45&shift=8&dim=22:30-06:15');
    assert.equal(ok.endpointUrl, 'https://status.example.com/v1/eink-snapshot');
    assert.equal(ok.theme, 'light');
    assert.equal(ok.pageCycleIntervalSeconds, 15);
    assert.equal(ok.pollIntervalSeconds, 45);
    assert.equal(ok.pixelShiftEnabled, true);
    assert.equal(ok.pixelShiftMaxOffsetPx, 8);
    assert.deepEqual(ok.dimSchedule, { enabled: true, startHour: 22, startMinute: 30, endHour: 6, endMinute: 15 });

    const blocked = parseQueryOptions('?endpoint=javascript:alert(1)&shift=0&cycle=0');
    assert.equal(blocked.endpointUrl, undefined);
    assert.ok(blocked.invalidEndpointMessage);
    assert.equal(blocked.pixelShiftEnabled, false);
    assert.equal(blocked.autoCycle, false);
  });

  test('buildSparklineSegments separates disconnected segments and computes summary stats', () => {
    const geom = buildSparklineSegments([
      { dateMs: 1_000, value: 10, segment: 0 },
      { dateMs: 2_000, value: 20, segment: 0 },
      { dateMs: 5_000, value: 30, segment: 1 },
      { dateMs: 6_000, value: 20, segment: 1 },
    ]);
    assert.equal(geom.polylines.length, 2);
    assert.equal(geom.areas.length, 2);
    assert.equal(geom.min, 10);
    assert.equal(geom.max, 30);
    assert.equal(geom.avg, 20);
    assert.equal(geom.latest, 20);
  });

  test('buildSparklineSegments does not draw noise as a spike when given a minimum span', () => {
    const ys = (values, minSpan) => buildSparklineSegments(
      values.map((value, i) => ({ dateMs: i + 1, value })), { height: 100, pad: 0, minSpan },
    ).polylines[0].split(' ').map((pair) => Number(pair.split(',')[1]));
    assert.deepEqual(ys([50, 51]), [100, 0]);
    assert.deepEqual(ys([50, 51], 10), [55, 45]);
    assert.deepEqual(ys([0, 1], 10), [100, 90], 'stays on the baseline at zero');
    assert.deepEqual(ys([20, 80], 10), [100, 0], 'a real swing still fills the height');
    assert.deepEqual(ys([7, 7]), [50, 50]);
  });

  test('readBoundedResponseText enforces strict byte cap before parsing', async () => {
    const okRes = new Response('{"ok":true}', { headers: { 'content-length': '11' } });
    assert.equal(await readBoundedResponseText(okRes, 64), '{"ok":true}');

    const tooBig = new Response('x'.repeat(200));
    await assert.rejects(() => readBoundedResponseText(tooBig, 64), /byte safety limit/);
  });
});
