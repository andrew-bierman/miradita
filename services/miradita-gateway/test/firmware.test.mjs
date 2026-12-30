import assert from 'node:assert/strict';
import { execFileSync, spawnSync } from 'node:child_process';
import { mkdtempSync, rmSync } from 'node:fs';
import { join } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compactSnapshot, projectFleet } from '../src/fleet.mjs';
import { system } from './fake-hub.mjs';

const compiler = process.env.CXX ?? 'c++';
const missing = spawnSync(compiler, ['--version']).status !== 0 && !process.env.CI;

test('the ESP32 parser accepts the compact snapshot', { skip: missing && 'no C++ compiler' }, (t) => {
  const here = fileURLToPath(new URL('.', import.meta.url));
  const firmware = join(here, '../../../targets/esp32-eink/src');
  const build = mkdtempSync(join(here, '.build-'));
  t.after(() => rmSync(build, { recursive: true }));
  const binary = join(build, 'parse');
  execFileSync(compiler, ['-std=c++17', '-I', firmware, join(firmware, 'snapshot_parser.cpp'), join(here, 'firmware.cpp'), '-o', binary]);

  const records = Array.from({ length: 60 }, (_, i) => system(i, { name: `"quoted" é\u0007 ${i}`, info: { dt: undefined } }));
  records.push(system(90, { status: 'paused' }), system(91, { status: 'down', name: 'dead', updated: '' }));
  for (const list of [records, []]) {
    const snapshot = compactSnapshot(projectFleet(list, false, Date.now()), true);
    const output = execFileSync(binary, { input: JSON.stringify(snapshot), encoding: 'utf8' });
    assert.equal(output, `ok 0 ${snapshot.hosts.length} ${list.length ? 'dead' : ''}\n`);
  }
});
