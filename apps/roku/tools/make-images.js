#!/usr/bin/env node
// Draws the channel icons and splash screen: a castle mark in the primary
// colour on the background colour, both read from source/generated/tokens.brs.
'use strict';
const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');

const app = path.resolve(__dirname, '..');
const tokens = fs.readFileSync(path.join(app, 'source', 'generated', 'tokens.brs'), 'utf8');
const color = (name) => {
  const m = new RegExp(`\\b${name}: "0x([0-9A-F]{6})[0-9A-F]{2}"`).exec(tokens);
  if (!m) throw new Error(`token ${name} not found`);
  return [0, 2, 4].map((i) => parseInt(m[1].slice(i, i + 2), 16));
};
const bg = color('background');
const fg = color('primary');

function png(width, height, pixel) {
  const raw = Buffer.alloc((width * 3 + 1) * height);
  for (let y = 0; y < height; y++) {
    raw[y * (width * 3 + 1)] = 0;
    for (let x = 0; x < width; x++) {
      const c = pixel(x, y);
      raw.set(c, y * (width * 3 + 1) + 1 + x * 3);
    }
  }
  const chunk = (type, data) => {
    const len = Buffer.alloc(4);
    len.writeUInt32BE(data.length);
    const td = Buffer.concat([Buffer.from(type, 'ascii'), data]);
    const crc = Buffer.alloc(4);
    crc.writeUInt32BE(zlib.crc32(td));
    return Buffer.concat([len, td, crc]);
  };
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(width, 0);
  ihdr.writeUInt32BE(height, 4);
  ihdr.set([8, 2, 0, 0, 0], 8);
  return Buffer.concat([
    Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]),
    chunk('IHDR', ihdr),
    chunk('IDAT', zlib.deflateSync(raw, { level: 9 })),
    chunk('IEND', Buffer.alloc(0)),
  ]);
}

// Castle mark in a unit box: three merlons, a wall, an arched door.
function inMark(u, v) {
  if (u < 0 || u > 1 || v < 0 || v > 1) return false;
  const wallTop = 0.32;
  if (v < wallTop) {
    const merlon = Math.floor(u * 5);
    return merlon % 2 === 0 && v > 0.08;
  }
  const doorL = 0.38, doorR = 0.62, doorTop = 0.58;
  if (u > doorL && u < doorR && v > doorTop) {
    const cx = 0.5, r = (doorR - doorL) / 2;
    if (v > doorTop + r) return false;
    if ((u - cx) ** 2 + (v - (doorTop + r)) ** 2 < r * r) return false;
  }
  return true;
}

function draw(width, height, markHeight) {
  const size = markHeight;
  const x0 = (width - size) / 2;
  const y0 = (height - size) / 2;
  return png(width, height, (x, y) => (inMark((x + 0.5 - x0) / size, (y + 0.5 - y0) / size) ? fg : bg));
}

const out = path.join(app, 'images');
fs.mkdirSync(out, { recursive: true });
const images = [
  ['icon_focus_fhd.png', 540, 405, 220],
  ['icon_focus_hd.png', 290, 218, 118],
  ['icon_side_hd.png', 108, 69, 40],
  ['splash_fhd.png', 1920, 1080, 260],
];
for (const [name, w, h, mark] of images) {
  fs.writeFileSync(path.join(out, name), draw(w, h, mark));
  console.log(`images/${name} ${w}x${h}`);
}
