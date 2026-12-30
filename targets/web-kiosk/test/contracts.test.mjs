import { describe, test } from 'node:test';
import assert from 'node:assert/strict';

import {
  ContractValidationError,
  MAX_CONFIG_BYTES,
  MAX_EINK_BYTES,
  computeGaugeFraction,
  computeWidgetGridPlacement,
  createDemoKioskDocument,
  einkSnapshotToKioskDocument,
  escapeHtml,
  isCredentialLikeKey,
  isSnapshotStale,
  normalizeStatisticValue,
  parseDashboardConfiguration,
  parseEinkSnapshot,
  parseKioskPayload,
  parseTimestampMs,
  parseWidgetSnapshot,
  parseWidgetSnapshots,
  sanitizeText,
  selectCardStatistics,
  stripControlChars,
  validateEndpointUrl,
} from '../src/contracts.mjs';

describe('DashboardConfiguration contract validation', () => {
  test('parses valid Miradita DashboardConfiguration with sections, appearance, and legacy compact flag', () => {
    const config = parseDashboardConfiguration({
      version: 1,
      title: 'Home overview',
      columns: 3,
      visualDensity: 'comfortable',
      appearance: { background: 'midnight', accent: 'teal' },
      screenPaging: true,
      cards: [
        { id: 'hosts', type: 'hosts', title: 'Servers', size: 'medium', binding: { source: 'beszel' } },
        {
          id: 'books',
          type: 'statistics',
          title: 'Audiobooks',
          compact: true,
          binding: {
            source: 'demo:audiobookshelf',
            fieldKeys: ['books', 'hours'],
            fieldLabels: { books: 'Titles' },
          },
        },
        {
          id: 'cpu-trend',
          type: 'hostChart',
          title: 'CPU Trend',
          binding: { source: 'beszel', hostId: 'synthetichost001' },
          chart: { seriesID: 'cpu.total', style: 'area' },
        },
      ],
      sections: [
        { id: 'sec-1', title: 'Infrastructure', cardIDs: ['hosts', 'cpu-trend'] },
        { id: 'sec-2', title: 'Media', cardIDs: ['books'] },
      ],
    });

    assert.equal(config.version, 1);
    assert.equal(config.columns, 3);
    assert.equal(config.resolvedVisualDensity, 'comfortable');
    assert.deepEqual(config.resolvedAppearance, { background: 'midnight', accent: 'teal' });
    assert.equal(config.usesScreenPaging, true);
    assert.equal(config.cards[1].presentationDensity, 'compact');
    assert.equal(config.orderedSections.length, 2);
    assert.deepEqual(config.orderedSections[0].cardIDs, ['hosts', 'cpu-trend']);
  });

  test('synthesizes orderedSections when sections is omitted', () => {
    const config = parseDashboardConfiguration({
      version: 1,
      title: 'At a glance',
      columns: 2,
      cards: [{ id: 'computers', type: 'hosts', binding: { source: 'beszel' } }],
    });
    assert.equal(config.sections, null);
    assert.deepEqual(config.orderedSections, [
      { id: 'dashboard', title: 'At a glance', cardIDs: ['computers'] },
    ]);
  });

  test('enforces strict DashboardConfiguration bounds matching Swift DashboardCore', () => {
    assert.throws(
      () => parseDashboardConfiguration({ version: 2, title: 'Bad', columns: 2, cards: [] }),
      (err) => err instanceof ContractValidationError && err.code === 'UNSUPPORTED_VERSION',
    );
    assert.throws(
      () => parseDashboardConfiguration({ version: 1, title: 'Bad', columns: 5, cards: [] }),
      ContractValidationError,
    );
    assert.throws(
      () => parseDashboardConfiguration({ version: 1, title: '   ', columns: 2, cards: [] }),
      ContractValidationError,
    );
    assert.throws(
      () => parseDashboardConfiguration({ version: 1, title: 'x'.repeat(121), columns: 2, cards: [] }),
      ContractValidationError,
    );

    // > 32 cards rejected
    const tooManyCards = Array.from({ length: 33 }, (_, i) => ({
      id: `card-${i}`,
      type: 'statistics',
      binding: { source: 'ops' },
    }));
    assert.throws(
      () => parseDashboardConfiguration({ version: 1, title: 'Too many', columns: 2, cards: tooManyCards }),
      ContractValidationError,
    );

    // Duplicate card IDs rejected
    assert.throws(
      () =>
        parseDashboardConfiguration({
          version: 1,
          title: 'Dupes',
          columns: 2,
          cards: [
            { id: 'same', type: 'hosts', binding: { source: 'beszel' } },
            { id: 'same', type: 'list', binding: { source: 'ops' } },
          ],
        }),
      ContractValidationError,
    );

    // hostChart requires both chart and binding.hostId
    assert.throws(
      () =>
        parseDashboardConfiguration({
          version: 1,
          title: 'Missing host',
          columns: 2,
          cards: [{ id: 'c1', type: 'hostChart', binding: { source: 'beszel' }, chart: { seriesID: 'cpu' } }],
        }),
      ContractValidationError,
    );

    // fieldLabels key must belong to fieldKeys when fieldKeys is present
    assert.throws(
      () =>
        parseDashboardConfiguration({
          version: 1,
          title: 'Bad label',
          columns: 2,
          cards: [
            {
              id: 'c1',
              type: 'statistics',
              binding: { source: 'ops', fieldKeys: ['a'], fieldLabels: { b: 'B' } },
            },
          ],
        }),
      ContractValidationError,
    );

    // sections must partition all cards exactly once
    assert.throws(
      () =>
        parseDashboardConfiguration({
          version: 1,
          title: 'Bad sections',
          columns: 2,
          cards: [
            { id: 'a', type: 'hosts', binding: { source: 'beszel' } },
            { id: 'b', type: 'list', binding: { source: 'ops' } },
          ],
          sections: [{ id: 's1', title: 'Only A', cardIDs: ['a'] }],
        }),
      ContractValidationError,
    );

    // Exceeding MAX_CONFIG_BYTES throws TOO_LARGE
    const huge = JSON.stringify({ version: 1, title: 'Big', columns: 2, cards: [], extra: 'a'.repeat(MAX_CONFIG_BYTES) });
    assert.throws(
      () => parseDashboardConfiguration(huge),
      (err) => err instanceof ContractValidationError && err.code === 'TOO_LARGE',
    );
  });
});

describe('WidgetSnapshot contract, staleness, gauges, and statistics', () => {
  test('parses all 7 Miradita widget families and enforces family mismatch fallback', () => {
    const now = Date.UTC(2026, 11, 29, 13, 0, 0);
    const { snapshots } = parseWidgetSnapshots([
      {
        config: { id: 'm1', title: 'Hosts', family: 'metrics', source: 'beszel', provenance: 'live', staleAfter: 180 },
        sampledAt: '2026-12-29 13:00:00.000Z',
        value: { metrics: [{ id: 'h1', name: 'Node 1', status: 'up', cpu: 22.5, memory: 48, disk: 30 }] },
      },
      {
        config: { id: 's1', title: 'Stats', family: 'statistics', source: 'ops', provenance: 'live' },
        sampledAt: now,
        value: {
          statistics: [
            { id: 'zero', label: 'Blocked', value: 0, unit: 'jobs' },
            { id: 'flag', label: 'Paused', value: false, unit: '' },
            { id: 'absent', label: 'Missing', value: null, unit: '' },
          ],
        },
      },
      {
        config: { id: 'g1', title: 'Gauges', family: 'gauges', source: 'ops' },
        sampledAt: now,
        value: {
          family: 'gauges',
          items: [
            { id: 'disk', title: 'Disk', value: 120, unit: '%', minimum: 0, maximum: 100 },
            { id: 'bad-range', title: 'Broken', value: 50, unit: '%', minimum: 100, maximum: 100 },
          ],
        },
      },
      {
        config: { id: 'h1', title: 'Health', family: 'health', source: 'ops' },
        sampledAt: now,
        value: { family: 'health', items: [{ id: 'gw', title: 'Gateway', detail: 'OK', state: 'healthy' }] },
      },
      {
        config: { id: 'l1', title: 'Workers', family: 'list', source: 'ops' },
        sampledAt: now,
        value: { family: 'list', items: [{ id: 'w1', title: 'Worker A', detail: 'Busy', state: 'Running' }] },
      },
      {
        config: { id: 'ts1', title: 'History', family: 'timeSeries', source: 'ops' },
        sampledAt: now,
        value: {
          family: 'timeSeries',
          items: [{ id: 'rps', title: 'RPS', unit: 'req/s', points: [{ date: now - 60_000, value: 10, segment: 0 }, { date: now, value: 14, segment: 0 }] }],
        },
      },
      {
        config: { id: 'mismatch', title: 'Wrong Family', family: 'statistics', source: 'ops' },
        sampledAt: now,
        value: { family: 'list', items: [] },
      },
    ]);

    assert.equal(snapshots.length, 7);
    assert.equal(snapshots[0].value.items[0].cpu, 22.5);
    assert.equal(snapshots[0].sampledAtMs, now);

    // Zero and false are preserved distinctly from missing
    assert.deepEqual(snapshots[1].value.items[0].value, { kind: 'number', value: 0, displayText: '0' });
    assert.deepEqual(snapshots[1].value.items[1].value, { kind: 'boolean', value: false, displayText: 'No' });
    assert.deepEqual(snapshots[1].value.items[2].value, { kind: 'missing', value: null, displayText: 'Unavailable' });

    // Gauge clamps visual fill while preserving raw measured reading
    assert.equal(snapshots[2].value.items[0].value, 120);
    assert.equal(snapshots[2].value.items[0].fraction, 1);
    assert.equal(snapshots[2].value.items[1].fraction, null);

    // Mismatched value family coerces to unsupported
    assert.equal(snapshots[6].value.family, 'unsupported');
    assert.equal(snapshots[6].issue, 'unsupported');
  });

  test('isSnapshotStale enforces Swift WidgetSnapshot.isStale(at:) exact clock-skew and boundary rules', () => {
    const sampledAtMs = Date.UTC(2026, 11, 29, 13, 0, 0);
    const snap = parseWidgetSnapshot({
      config: { id: 'c1', title: 'C1', family: 'statistics', source: 'ops', staleAfter: 180 },
      sampledAt: sampledAtMs,
      value: { family: 'statistics', items: [] },
    });

    assert.equal(isSnapshotStale(snap, sampledAtMs), false);
    assert.equal(isSnapshotStale(snap, sampledAtMs + 179_000), false);
    assert.equal(isSnapshotStale(snap, sampledAtMs + 180_000), true);
    assert.equal(isSnapshotStale(snap, sampledAtMs - 59_000), false);
    assert.equal(isSnapshotStale(snap, sampledAtMs - 61_000), true);

    const sourceStale = parseWidgetSnapshot({
      config: { id: 'c2', title: 'C2', family: 'statistics', source: 'ops', staleAfter: 180 },
      sampledAt: sampledAtMs,
      sourceIsStale: true,
      value: { family: 'statistics', items: [] },
    });
    assert.equal(isSnapshotStale(sourceStale, sampledAtMs), true);

    const noTimestamp = parseWidgetSnapshot({
      config: { id: 'c3', title: 'C3', family: 'statistics', source: 'ops', staleAfter: 180 },
      sampledAt: null,
      value: { family: 'statistics', items: [] },
    });
    assert.equal(isSnapshotStale(noTimestamp, sampledAtMs), true);
  });

  test('normalizeStatisticValue, computeGaugeFraction, and parseTimestampMs handle edge values cleanly', () => {
    assert.deepEqual(normalizeStatisticValue(-0), { kind: 'number', value: -0, displayText: '0' });
    assert.deepEqual(normalizeStatisticValue(Number.NaN), { kind: 'missing', value: null, displayText: 'Unavailable' });
    assert.equal(computeGaugeFraction(-5, 0, 100), 0);
    assert.equal(computeGaugeFraction(25, 0, 100), 0.25);
    assert.equal(computeGaugeFraction(150, 0, 100), 1);
    assert.equal(computeGaugeFraction(50, 100, 0), null);

    assert.equal(parseTimestampMs('2026-12-29 13:05:00Z'), Date.UTC(2026, 11, 29, 13, 5, 0));
    assert.equal(parseTimestampMs(1_767_013_500), 1_767_013_500_000);
    assert.equal(parseTimestampMs(1_767_013_500_000), 1_767_013_500_000);
    assert.equal(parseTimestampMs('not-a-date'), null);
  });
});

describe('Compact /v1/eink-snapshot and Worker RecordPage contracts', () => {
  test('parses compact e-ink payload under 2 KiB budget and projects to kiosk document', () => {
    const raw = JSON.stringify({
      v: 1,
      title: 'Rack Wall',
      provenance: 'live',
      ts: 1_767_013_200,
      hosts: [
        { id: 'n1', name: 'proxmox-01', status: 'up', cpu: 24.5, mem: 61.2, disk: 44.0, temp: 48.0 },
        { id: 'n2', name: 'nas-01', status: 'down', cpu: 0, mem: 0, disk: 72.6, temp: 31.2 },
      ],
    });
    const eink = parseEinkSnapshot(raw);
    assert.equal(eink.withinCompactBudget, true);
    assert.equal(eink.provenance, 'live');
    assert.equal(eink.hosts.length, 2);
    assert.equal(eink.hosts[0].name, 'proxmox-01');
    assert.equal(eink.hosts[0].cpu, 24.5);
    assert.equal(eink.hosts[0].temperatureC, 48);
    assert.equal(eink.hosts[1].status, 'down');

    const doc = einkSnapshotToKioskDocument(eink);
    assert.equal(doc.payloadType, 'eink-snapshot');
    assert.equal(doc.snapshots.length, 4);
    const healthSnap = doc.snapshots.find((s) => s.config.family === 'health');
    assert.equal(healthSnap?.value.items[1].state, 'critical');
  });

  test('auto-detects Miradita Worker Beszel RecordPage<SystemRecord> with synthetic provenance', () => {
    const workerPage = {
      page: 1,
      perPage: 500,
      totalPages: 1,
      totalItems: 2,
      synthetic: true,
      items: [
        {
          id: 'synthetichost001',
          name: 'DEMO Server',
          status: 'up',
          updated: '2026-12-29T13:00:00.000Z',
          info: { cpu: 28.5, mp: 44.2, dp: 37.1, bb: 520000, u: 345600, v: 'synthetic-contract-1', la: [0.98, 0.8, 0.6] },
        },
      ],
    };

    const doc = parseKioskPayload(workerPage);
    assert.equal(doc.payloadType, 'eink-snapshot');
    assert.equal(doc.provenance, 'fixture');
    const host = doc.snapshots[0].value.items[0];
    assert.equal(host.name, 'DEMO Server');
    assert.equal(host.cpu, 28.5);
    assert.equal(host.bytesPerSecond, 520000);
    assert.deepEqual(host.loadAverage, [0.98, 0.8, 0.6]);
  });

  test('rejects oversized e-ink payload', () => {
    const huge = JSON.stringify({ v: 1, hosts: [{ name: 'a'.repeat(MAX_EINK_BYTES) }] });
    assert.throws(
      () => parseEinkSnapshot(huge),
      (err) => err instanceof ContractValidationError && err.code === 'TOO_LARGE',
    );
  });

  describe('Large Beszel fleets', () => {
    /** Realistic records: the `info` object makes each one several hundred bytes. */
    const record = (i, extra = {}) => ({
      id: `system${String(i).padStart(9, '0')}`,
      collectionId: '2hz5ncl8tizk5nx',
      collectionName: 'systems',
      name: `node-${i}`,
      status: 'up',
      host: `10.0.${i >> 8}.${i & 255}`,
      port: '45876',
      users: ['abcdefghijklmno'],
      created: '2026-01-01 00:00:00.000Z',
      updated: '2026-12-29 13:00:00.000Z',
      info: { h: `node-${i}`, k: '6.8.0-generic', c: 8, t: 16, m: 'Example CPU', cpu: 10, mp: 20, dp: 30, u: 1000, v: '0.17.0', la: [1, 1, 1] },
      ...extra,
    });
    const fleet = (count, overrides = {}) => Array.from({ length: count }, (_, i) => record(i, overrides[i]));
    const page = (items, extra = {}) => JSON.stringify({ page: 1, perPage: 500, totalPages: 1, totalItems: items.length, items, ...extra });
    const byId = (doc, id) => doc.snapshots.find((s) => s.id === id);
    const hostIds = (doc) => doc.snapshots.filter((s) => s.config.family === 'metrics').flatMap((s) => s.value.items.map((h) => h.id));

    test('a record page past the compact limits still shows every host once, in source order', () => {
      for (const count of [5, 33, 65, 87, 88, 500]) {
        const items = fleet(count);
        const doc = parseKioskPayload(page(items));
        assert.deepEqual(hostIds(doc), items.map((i) => i.id), `${count} hosts`);
        assert.ok(doc.configuration.cards.length <= 32);
        assert.deepEqual(
          doc.configuration.cards.map((c) => c.id).sort(),
          doc.snapshots.map((s) => s.id).sort(),
          'every card has data and all data has a card',
        );
      }
      assert.ok(Buffer.byteLength(page(fleet(65))) > MAX_EINK_BYTES);
    });

    test('small fleets keep the single-page layout', () => {
      const doc = parseKioskPayload(page(fleet(4)));
      assert.equal(doc.configuration.orderedSections.length, 1);
      assert.deepEqual(doc.configuration.cards.map((c) => c.id), ['eink-hosts', 'eink-summary', 'eink-capacity', 'eink-health']);
      assert.equal(byId(doc, 'eink-health').value.items.length, 4);
    });

    test('the first page leads with the worst hosts, wherever they are in the list', () => {
      const hot = (cpu) => ({ info: { cpu, mp: 20, dp: 30 } });
      const doc = parseKioskPayload(page(fleet(80, { 3: hot(91), 40: hot(97), 79: { status: 'down' }, 50: { status: 'paused', info: {} } })));
      assert.equal(doc.configuration.orderedSections[0].cardIDs[0], 'eink-health');
      assert.deepEqual(byId(doc, 'eink-health').value.items.map((i) => i.title), ['node-79', 'node-40', 'node-3', 'node-50']);
    });

    test('a down host is listed even when its name looks like a credential', () => {
      const down = { status: 'down', name: 'secrets-vault' };
      for (const count of [2, 5]) {
        const items = byId(parseKioskPayload(page(fleet(count, { 1: down }))), 'eink-health').value.items;
        assert.equal(items.find((i) => i.title === 'secrets-vault')?.state, 'critical', `${count} hosts`);
      }
    });

    test('says how many attention hosts did not fit, and when nothing needs attention', () => {
      const card = (doc) => doc.configuration.cards.find((c) => c.id === 'eink-health');
      const outage = parseKioskPayload(page(fleet(20, Object.fromEntries(Array.from({ length: 11 }, (_, i) => [i, { status: 'down' }])))));
      assert.equal(byId(outage, 'eink-health').value.items.length, 8);
      assert.equal(card(outage).notice, '3 more need attention.');
      const healthy = parseKioskPayload(page(fleet(20)));
      assert.deepEqual(byId(healthy, 'eink-health').value.items.map((i) => [i.title, i.state]), [['All clear', 'healthy']]);
      assert.equal(card(healthy).notice, null);
    });

    test('a partial record page is never presented as the whole fleet', () => {
      const notice = (raw) => parseKioskPayload(raw).configuration.cards.find((c) => c.id === 'eink-summary').notice;
      assert.equal(
        notice(page(fleet(30), { perPage: 30, totalPages: 3, totalItems: 84 })),
        'Showing 30 of 84 computers. Set perPage=500 in the endpoint URL to load more.',
      );
      assert.equal(notice(page(fleet(500), { totalItems: 600 })), 'Showing 500 of 600 computers.');
      assert.equal(notice(page(fleet(100), { page: 2, totalItems: 600 })), 'Showing 100 of 600 computers.');
      assert.equal(notice(page(fleet(30), { totalItems: -1 })), null);
      assert.equal(notice(page(fleet(30))), null);
    });

    test('the compact format keeps its device-sized limits', () => {
      const hosts = Array.from({ length: 33 }, (_, i) => ({ name: `n${i}` }));
      assert.throws(() => parseKioskPayload(JSON.stringify({ v: 1, hosts })), { code: 'INVALID_SCHEMA' });
      assert.throws(() => parseKioskPayload(page(fleet(501))), ContractValidationError);
    });
  });

  test('createDemoKioskDocument produces valid multi-section fixture payload', () => {
    const now = Date.UTC(2026, 11, 29, 13, 0, 0);
    const demo = createDemoKioskDocument(now);
    assert.equal(demo.provenance, 'fixture');
    assert.equal(demo.configuration.orderedSections.length, 2);
    assert.equal(demo.snapshots.length, 6);
    assert.ok(demo.snapshots.every((s) => s.config.provenance === 'fixture'));
  });
});

describe('XSS escaping, control/bidi sanitization, credential suppression, and URL validation', () => {
  test('escapeHtml neutralizes script, attribute, and quote injection payloads', () => {
    assert.equal(
      escapeHtml(`<script>alert("xss")</script>`),
      '&lt;script&gt;alert(&quot;xss&quot;)&lt;/script&gt;',
    );
    assert.equal(
      escapeHtml(`<img src=x onerror='alert(\`1\`)'> &`),
      '&lt;img src=x onerror=&#39;alert(&#96;1&#96;)&#39;&gt; &amp;',
    );
  });

  test('stripControlChars and sanitizeText strip NUL, control bytes, and Unicode bidi overrides', () => {
    const nasty = 'Host\u0000\u0007\u202Eevil\u2066Name\nLine2';
    assert.equal(stripControlChars(nasty, { collapseWhitespace: true }), 'HostevilName Line2');
    assert.equal(sanitizeText(nasty, 12), 'HostevilName');
  });

  test('suppresses credential-like keys in statistics, fieldNotices, and selectCardStatistics', () => {
    assert.equal(isCredentialLikeKey('api_key'), true);
    assert.equal(isCredentialLikeKey('Authorization'), true);
    assert.equal(isCredentialLikeKey('sessionToken'), true);
    assert.equal(isCredentialLikeKey('cpuPercent'), false);

    const snap = parseWidgetSnapshot({
      config: { id: 'sec', title: 'Security Test', family: 'statistics', source: 'ops' },
      sampledAt: Date.now(),
      fieldNotices: {
        cpu: 'Normal',
        api_key: 'sk-live-do-not-display',
        password: 'hunter2',
      },
      value: {
        family: 'statistics',
        items: [
          { id: 'pending', label: 'Pending', value: 4, unit: 'jobs' },
          { id: 'bearer_token', label: 'Token', value: 'eyJhbGciOi...', unit: '' },
          { id: 'db_password', label: 'Password', value: 'secret', unit: '' },
        ],
      },
    });

    assert.deepEqual(Object.keys(snap.fieldNotices), ['cpu']);
    assert.deepEqual(
      snap.value.items.map((i) => i.id),
      ['pending'],
    );

    const selected = selectCardStatistics(
      { binding: { fieldKeys: ['pending', 'api_key'], fieldLabels: { pending: 'Queued' } } },
      snap.value.items,
    );
    assert.equal(selected.length, 1);
    assert.equal(selected[0].label, 'Queued');
  });

  test('validateEndpointUrl enforces HTTPS / local-LAN HTTP and blocks unsafe schemes or embedded creds', () => {
    assert.equal(validateEndpointUrl('https://status.example.com/v1/eink-snapshot'), 'https://status.example.com/v1/eink-snapshot');
    assert.equal(validateEndpointUrl('http://localhost:8787/v1/eink-snapshot'), 'http://localhost:8787/v1/eink-snapshot');
    assert.equal(validateEndpointUrl('http://192.168.1.42:8080/v1/eink-snapshot'), 'http://192.168.1.42:8080/v1/eink-snapshot');
    assert.equal(validateEndpointUrl('http://raspberrypi.local:8080/snapshot.json'), 'http://raspberrypi.local:8080/snapshot.json');

    for (const unsafe of [
      'javascript:alert(1)',
      'data:text/html,<script>alert(1)</script>',
      'file:///etc/passwd',
      'https://user:pass@status.example.com/v1/eink-snapshot',
      'https://status.example.com/v1/eink-snapshot#fragment',
      'http://public.example.com/v1/eink-snapshot',
      '',
    ]) {
      assert.throws(
        () => validateEndpointUrl(unsafe),
        (err) => err instanceof ContractValidationError && err.code === 'UNSAFE_URL',
        `Expected unsafe URL to be rejected: ${unsafe}`,
      );
    }
  });

  test('computeWidgetGridPlacement preserves forward-only reading order matching Swift DashboardCore', () => {
    const placements = computeWidgetGridPlacement(['small', 'medium', 'small'], 2);
    assert.deepEqual(
      placements.map((p) => ({ row: p.row, column: p.column, span: p.span })),
      [
        { row: 0, column: 0, span: { columns: 1, rows: 1 } },
        { row: 1, column: 0, span: { columns: 2, rows: 1 } },
        { row: 2, column: 0, span: { columns: 1, rows: 1 } },
      ],
    );
  });
});
