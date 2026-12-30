#!/usr/bin/env node
// @ts-check
import { main } from './src/cli.mjs';

// `miradita status | head` closes the pipe early. That is not an error, and it must not
// replace the exit code either.
process.stdout.on('error', (err) => {
  if (/** @type {NodeJS.ErrnoException} */ (err).code !== 'EPIPE') throw err;
});

process.exitCode = await main(process.argv.slice(2));
