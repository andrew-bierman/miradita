// Disposable local workerd fixture for the real Swift client. No private input is read.
import { readFileSync } from 'node:fs';
import { createInterface } from 'node:readline';
import { Miniflare } from 'miniflare';
const configuration = scenario => ({ host: '127.0.0.1', port: 0, workers: [{ config: {
  name: 'miradita-swift-fixture', compatibilityDate: '2026-10-16', compatibilityFlags: ['nodejs_compat'],
  manifest: { mainModule: 'worker.js', modulesRoot: process.cwd(), modules: { 'worker.js': { type: 'esm', contents: readFileSync('.out/worker.js', 'utf8') } } },
  env: Object.fromEntries(Object.entries({ SYNTHETIC_PASSWORD: 'synthetic-local-integration-password', SESSION_SIGNING_KEY: 'synthetic-local-integration-signing-key-at-least-32-bytes', SCENARIO: scenario }).map(([key,value]) => [key, {type: 'text',value}]))
} }] });
const runtime = new Miniflare(configuration('healthy'));
console.log(JSON.stringify({ event: 'ready', origin: (await runtime.ready).origin }));
const input = createInterface({ input: process.stdin });
for await (const line of input) {
  let command;
  try { command = JSON.parse(line); } catch { continue; }
  if (!['healthy', 'offline', 'auth-required'].includes(command.scenario)) continue;
  await runtime.setOptions(configuration(command.scenario));
  console.log(JSON.stringify({ event: 'scenario', origin: (await runtime.ready).origin }));
}
await runtime.dispose();
