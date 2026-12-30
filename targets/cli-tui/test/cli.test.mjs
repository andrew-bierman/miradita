import { after, before, describe, test } from 'node:test';
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { createServer } from 'node:http';
import { fileURLToPath } from 'node:url';

const BIN = fileURLToPath(new URL('../miradita.mjs', import.meta.url));
const FIXTURES = fileURLToPath(new URL('../../../Tests/DashboardCoreTests/Fixtures/', import.meta.url));

function start(args, { env = {}, input } = {}) {
  const child = spawn(process.execPath, [BIN, ...args], { env: { PATH: process.env.PATH, ...env } });
  child.out = '';
  child.err = '';
  child.stdout.setEncoding('utf8').on('data', (text) => { child.out += text; });
  child.stderr.setEncoding('utf8').on('data', (text) => { child.err += text; });
  child.stdin.end(input);
  return child;
}
async function run(args, options) {
  const child = start(args, options);
  const [code] = await once(child, 'close');
  return { code, out: child.out, err: child.err };
}

const fleet = (extra = {}) => JSON.stringify({ v: 1, title: 'Rack', ts: Date.now(), hosts: [{ id: 'a', name: 'alpha', status: 'up', cpu: 12, ...extra }] });

describe('miradita', { concurrency: 4 }, () => {
  let server;
  let base;
  const requests = [];
  before(async () => {
    server = createServer((req, res) => {
      requests.push({ url: req.url, authorization: req.headers.authorization, etag: req.headers['if-none-match'] });
      const { pathname } = new URL(req.url, 'http://x');
      if (pathname === '/ok') return res.end(fleet());
      if (pathname === '/down') return res.end(fleet({ status: 'down' }));
      if (pathname === '/redirect') return res.writeHead(302, { location: '/ok' }).end();
      if (pathname === '/junk') return res.end('<html>');
      return res.writeHead(pathname === '/private' ? 401 : 500).end();
    });
    server.listen(0, '127.0.0.1');
    await once(server, 'listening');
    base = `http://127.0.0.1:${server.address().port}`;
  });
  after(() => {
    server.closeAllConnections();
    server.close();
  });

  test('status exit codes follow the fleet', async () => {
    const [ok, down] = await Promise.all([run(['status', '--endpoint', `${base}/ok`]), run(['status'], { env: { MIRADITA_ENDPOINT: `${base}/down` } })]);
    assert.equal(ok.code, 0, ok.err);
    assert.match(ok.out, /1 of 1 up · no alerts/);
    assert.equal(down.code, 1);
    assert.match(down.out, /✕ Critical {2}alpha: Down/);
  });

  test('status --json is parseable for results and failures', async () => {
    const [ok, junk] = await Promise.all([run(['status', '--json', '--endpoint', `${base}/ok`]), run(['status', '--json', '--endpoint', `${base}/junk`])]);
    assert.equal(JSON.parse(ok.out).hosts[0].name, 'alpha');
    assert.equal(junk.code, 3);
    assert.equal(JSON.parse(junk.out).status, 'unavailable');
  });

  test('the token is sent but neither it nor the query is printed', async () => {
    const env = { MIRADITA_TOKEN: 'sekret-token' };
    const denied = await run(['status', '--endpoint', `${base}/private?key=sekret-query`], { env });
    assert.equal(denied.code, 3);
    assert.match(denied.err, /HTTP 401/);
    assert.doesNotMatch(denied.out + denied.err, /sekret/);
    assert.equal(requests.find((r) => r.url.startsWith('/private')).authorization, 'Bearer sekret-token');
  });

  test('mistakes with secrets are reported without repeating them', async () => {
    const [token, positional] = await Promise.all([
      run(['status', '--json', '--endpoint', `${base}/ok`], { env: { MIRADITA_TOKEN: 'sekret1\nsekret2' } }),
      run(['status', `${base}/ok?token=sekret`]),
    ]);
    for (const result of [token, positional]) {
      assert.equal(result.code, 2);
      assert.doesNotMatch(result.out + result.err, /sekret/);
    }
  });

  test('a closed pipe does not hide the verdict', async () => {
    const child = start(['status', '--endpoint', `${base}/down`]);
    child.stdout.destroy();
    const [code] = await once(child, 'exit');
    assert.equal(code, 1);
  });

  test('redirects are not followed, so a token cannot be forwarded', async () => {
    assert.equal((await run(['status', '--endpoint', `${base}/redirect`])).code, 3);
  });

  test('status reads files and standard input', async () => {
    const [file, stdin, layout, missing] = await Promise.all([
      run(['status', '--file', `${FIXTURES}systems.json`]),
      run(['status', '--file', '-'], { input: `\uFEFF${fleet()}` }),
      run(['status', '--file', `${FIXTURES}kitchen-sink-layout.json`]),
      run(['status', '--file', '/nonexistent']),
    ]);
    assert.equal(file.code, 1);
    assert.match(file.out, /STALE/);
    assert.equal(stdin.code, 0, stdin.err);
    assert.equal(layout.code, 3);
    assert.match(layout.err, /validate-config/);
    assert.equal(missing.code, 2);
  });

  test('watch --json prints one object per poll and stops on SIGTERM', async () => {
    const child = start(['watch', '--json', '--interval', '5', '--endpoint', `${base}/ok`]);
    await once(child.stdout, 'data');
    child.kill('SIGTERM');
    const [code] = await once(child, 'close');
    assert.equal(code, 0, child.err);
    const lines = child.out.trim().split('\n');
    assert.equal(lines.length, 1);
    assert.equal(JSON.parse(lines[0]).status, 'ok');
    assert.doesNotMatch(child.out, /\x1b/);
  });

  test('validate-config accepts app layouts and pinpoints errors', async () => {
    const card = { id: 'c', type: 'mystery', binding: { source: 's', fieldKeys: ['api_key'] } };
    const layout = { version: 1, title: 'T', columns: 1, cards: [card] };
    const [fixture, warned, broken, evidence] = await Promise.all([
      run(['validate-config', `${FIXTURES}kitchen-sink-layout.json`]),
      run(['validate-config', '-', '--json'], { input: JSON.stringify(layout) }),
      run(['validate-config', '-', '--json'], { input: JSON.stringify({ ...layout, cards: [card, card] }) }),
      run(['validate-config', '-'], { input: JSON.stringify({ ...layout, importEvidence: { blob: 'x'.repeat(300_000) } }) }),
    ]);
    assert.equal(fixture.code, 0, fixture.err);
    assert.match(fixture.out, /6 cards, 1 section, 2 columns/);
    assert.equal(JSON.parse(warned.out).warnings.length, 2);
    assert.equal(broken.code, 1);
    assert.equal(JSON.parse(broken.out).error.path, 'cards[1].id');
    assert.equal(evidence.code, 0, 'import evidence has its own budget');
    assert.match(evidence.out, /not checked/);
  });

  test('usage errors exit 2 and help exits 0', async () => {
    const cases = [[], ['nope'], ['status'], ['status', '--bogus'], ['status', 'extra'], ['validate-config'],
      ['watch', '--interval', '1', '--endpoint', `${base}/ok`], ['watch', '--file', 'x'], ['status', '--endpoint', 'http://example.com/x']];
    const results = [];
    for (let i = 0; i < cases.length; i += 3) results.push(...await Promise.all(cases.slice(i, i + 3).map((args) => run(args))));
    assert.deepEqual(results.map((r) => r.code), cases.map(() => 2));
    assert.ok(results.every((r) => r.out === '' && r.err.startsWith('miradita: ')));
    assert.equal((await run(['--help'])).code, 0);
  });
});
