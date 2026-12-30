#!/usr/bin/env node
// @ts-check
import { main } from './src/cli.mjs';

// `miradita status | head` closes the pipe early; that is not an error.
process.stdout.on('error', (err) => {
  if (/** @type {NodeJS.ErrnoException} */ (err).code === 'EPIPE') process.exit(0);
  throw err;
});

process.exitCode = await main(process.argv.slice(2));
