// @ts-check
import { createBeszelClient } from './beszel.mjs';
import { ConfigError, loadConfig } from './config.mjs';
import { createFleetSource } from './fleet.mjs';
import { createGatewayServer, loadKiosk } from './server.mjs';

const log = (/** @type {string} */ message) => console.log(`${new Date().toISOString()} ${message}`);

try {
  const config = loadConfig(process.env);
  let kiosk;
  try {
    kiosk = loadKiosk(config.kioskDir);
  } catch {
    throw new ConfigError('The web kiosk files were not found. Set MIRADITA_KIOSK_DIR to targets/web-kiosk.');
  }
  const { listSystems } = createBeszelClient(config);
  const source = createFleetSource({ listSystems, onState: (state, message) => log(`hub ${state}: ${message}`) });
  const server = createGatewayServer({ source, kiosk, token: config.token, allowedHosts: config.allowedHosts });

  server.on('error', (error) => {
    console.error(`Cannot listen: ${/** @type {NodeJS.ErrnoException} */ (error).code}`);
    process.exit(1);
  });
  server.listen(config.port, config.host, () => {
    const address = /** @type {import('node:net').AddressInfo} */ (server.address());
    log(`listening on ${config.host} port ${address.port}, ${config.token ? 'token required' : 'open to anyone who can reach it'}`);
    // Report a wrong address or password now, not when the first display wakes up.
    source.read().catch(() => {});
  });
  for (const signal of ['SIGINT', 'SIGTERM']) {
    process.once(signal, () => {
      server.close(() => process.exit(0));
      server.closeIdleConnections();
      setTimeout(() => process.exit(0), 8_000).unref();
    });
  }
} catch (error) {
  if (!(error instanceof ConfigError)) throw error;
  console.error(`Configuration error: ${error.message}`);
  process.exit(2);
}
