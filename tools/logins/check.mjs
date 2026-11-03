#!/usr/bin/env node
// Fails when a development default used in the code is missing from docs/guides/dev-logins.md (Station #13).
import { readFileSync, existsSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '../..');
const page = readFileSync(join(root, 'docs/guides/dev-logins.md'), 'utf8');

// [value, file that must contain it] — each default is listed once here and must appear on the page.
const defaults = [
  ['47630', 'packages/sim/src/receiver.mjs'],
  ['47631', 'docs/decisions/0010-local-media-server.md'],
  ['CC1AD845', 'docs/decisions/0009-google-cast-default-receiver.md'],
  ['CASTLE_CAST_APP_ID', 'docs/decisions/0009-google-cast-default-receiver.md'],
  ['CASTLE_ROKU_CHANNEL_ID', 'docs/guides/dev-logins.md'],
  ['com.aidenlive.castle', 'docs/decisions/0001-product-name.md'],
  ['group.com.aidenlive.castle', 'docs/guides/dev-logins.md'],
];

let failed = 0;
for (const [value, file] of defaults) {
  if (!existsSync(join(root, file)) || !readFileSync(join(root, file), 'utf8').includes(value)) { console.error(`logins: ${value} no longer appears in ${file}; update this check`); failed++; }
  if (!page.includes(value)) { console.error(`logins: ${value} is missing from docs/guides/dev-logins.md`); failed++; }
}
if (failed) process.exit(1);
console.log(`logins: ${defaults.length} development defaults documented`);
