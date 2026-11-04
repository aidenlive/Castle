#!/usr/bin/env node
// Zips the channel for side-loading: out/castle-roku-<version>.zip with
// manifest, source/, components/, images/, fonts/ at the root.
'use strict';
const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');

const app = path.resolve(__dirname, '..');
const manifest = fs.readFileSync(path.join(app, 'manifest'), 'utf8');
const field = (k) => (new RegExp(`^${k}=(.*)$`, 'm').exec(manifest) || [])[1];
const version = `${field('major_version')}.${field('minor_version')}.${field('build_version')}`;

function walk(dir) {
  const out = [];
  for (const e of fs.readdirSync(path.join(app, dir), { withFileTypes: true }).sort((a, b) => a.name.localeCompare(b.name))) {
    const rel = `${dir}/${e.name}`;
    if (e.isDirectory()) out.push(...walk(rel));
    else out.push(rel);
  }
  return out;
}
const files = ['manifest', ...walk('source'), ...walk('components'), ...walk('images'), ...walk('fonts')];

// Fixed timestamp so the same tree gives the same zip.
const dosTime = 0;
const dosDate = ((2026 - 1980) << 9) | (1 << 5) | 1;
const local = [];
const central = [];
let offset = 0;
for (const name of files) {
  const data = fs.readFileSync(path.join(app, name));
  const deflated = zlib.deflateRawSync(data, { level: 9 });
  const crc = zlib.crc32(data);
  const nameBuf = Buffer.from(name, 'utf8');
  const head = Buffer.alloc(30);
  head.writeUInt32LE(0x04034b50, 0);
  head.writeUInt16LE(20, 4);
  head.writeUInt16LE(0x0800, 6);
  head.writeUInt16LE(8, 8);
  head.writeUInt16LE(dosTime, 10);
  head.writeUInt16LE(dosDate, 12);
  head.writeUInt32LE(crc, 14);
  head.writeUInt32LE(deflated.length, 18);
  head.writeUInt32LE(data.length, 22);
  head.writeUInt16LE(nameBuf.length, 26);
  head.writeUInt16LE(0, 28);
  local.push(head, nameBuf, deflated);
  const c = Buffer.alloc(46);
  c.writeUInt32LE(0x02014b50, 0);
  c.writeUInt16LE(20, 4);
  c.writeUInt16LE(20, 6);
  c.writeUInt16LE(0x0800, 8);
  c.writeUInt16LE(8, 10);
  c.writeUInt16LE(dosTime, 12);
  c.writeUInt16LE(dosDate, 14);
  c.writeUInt32LE(crc, 16);
  c.writeUInt32LE(deflated.length, 20);
  c.writeUInt32LE(data.length, 24);
  c.writeUInt16LE(nameBuf.length, 28);
  c.writeUInt32LE(offset, 42);
  central.push(c, nameBuf);
  offset += head.length + nameBuf.length + deflated.length;
}
const centralBuf = Buffer.concat(central);
const end = Buffer.alloc(22);
end.writeUInt32LE(0x06054b50, 0);
end.writeUInt16LE(files.length, 8);
end.writeUInt16LE(files.length, 10);
end.writeUInt32LE(centralBuf.length, 12);
end.writeUInt32LE(offset, 16);

const outDir = path.join(app, 'out');
fs.mkdirSync(outDir, { recursive: true });
const zipPath = path.join(outDir, `castle-roku-${version}.zip`);
fs.writeFileSync(zipPath, Buffer.concat([...local, centralBuf, end]));
console.log(`${path.relative(app, zipPath)}: ${files.length} files, ${fs.statSync(zipPath).size} bytes`);
