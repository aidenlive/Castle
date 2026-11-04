#!/usr/bin/env node
// Draws every bitmap the channel uses, from the brand geometry
// (packages/design/brand/README.md) and source/generated/tokens.brs:
//
//   icon_*.png, splash_fhd.png   pink mark on neutral-950 (manifest)
//   ui/mark_<px>.png             the mark, white with the signal cut out; tinted on screen
//   ui/glow_{soft,wide}_<px>.png radial glows, white to transparent (SceneGraph has no blur)
//   ui/rings_signal.png          Signal's idle rings, half resolution
//   ui/wave_512.png              soft ring for Signal's pulse
//   ui/dot_128.png               disc for scrubber heads, swatches, status dots
//   ui/scrim_{bottom,top}.png    black gradients behind the player overlay
//   ui/rr<r>[_s2|_s4].9.png      rounded rectangles as 9-patches: fill, 2 px and 4 px outline
//
// Everything in ui/ is white (or black) with alpha so Poster.blendColor tints it at
// runtime with the person's primary. Deterministic: the same tokens give the same bytes.
'use strict';
const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');

const app = path.resolve(__dirname, '..');
const tokens = fs.readFileSync(path.join(app, 'source', 'generated', 'tokens.brs'), 'utf8');
const hex = (h) => [0, 2, 4].map((i) => parseInt(h.slice(i, i + 2), 16));
const color = (name) => {
  const m = new RegExp(`\\b${name}: "0x([0-9A-F]{6})[0-9A-F]{2}"`).exec(tokens);
  if (!m) throw new Error(`token ${name} not found`);
  return hex(m[1]);
};
const primaryOf = (family) => {
  const m = new RegExp(`\\b${family}: \\{ primary: "0x([0-9A-F]{6})`).exec(tokens);
  if (!m) throw new Error(`primary ${family} not found`);
  return hex(m[1]);
};
const bg = color('background'); // neutral-950
const pink = primaryOf('pink'); // pink-400 in the dark scheme: the store icon stays pink

// ---- PNG -----------------------------------------------------------------------
function png(width, height, channels, pixel) {
  const stride = width * channels + 1;
  const raw = Buffer.alloc(stride * height);
  for (let y = 0; y < height; y++) {
    raw[y * stride] = 0;
    for (let x = 0; x < width; x++) raw.set(pixel(x, y), y * stride + 1 + x * channels);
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
  ihdr.set([8, channels === 4 ? 6 : 2, 0, 0, 0], 8);
  return Buffer.concat([
    Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]),
    chunk('IHDR', ihdr),
    chunk('IDAT', zlib.deflateSync(raw, { level: 9 })),
    chunk('IEND', Buffer.alloc(0)),
  ]);
}
const clamp01 = (v) => (v < 0 ? 0 : v > 1 ? 1 : v);
const byte = (v) => Math.round(clamp01(v) * 255);
// Deterministic noise for dithering gradients (no banding on 8-bit panels).
function rng(seed) {
  let s = seed >>> 0;
  return () => ((s = (s * 1664525 + 1013904223) >>> 0) / 2 ** 32);
}
const white = (a) => [255, 255, 255, byte(a)];

// ---- the mark (32-unit grid) -----------------------------------------------------
// body   M3 5h6v4h4V5h6v4h4V5h6v20a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z
// signal dot (9.5, 21.5) r 1.7; arcs r 5 and r 10 about the dot, stroke 2.3, round caps
function inBody(u, v) {
  if (u < 3 || u > 29 || v < 5 || v > 27) return false;
  if (v < 9) return (u <= 9) || (u >= 13 && u <= 19) || u >= 23;
  if (v > 25) {
    if (u < 5) return (u - 5) ** 2 + (v - 25) ** 2 <= 4;
    if (u > 27) return (u - 27) ** 2 + (v - 25) ** 2 <= 4;
  }
  return true;
}
function inSignal(u, v) {
  const cx = 9.5, cy = 21.5, hw = 1.15;
  const dx = u - cx, dy = v - cy;
  const d = Math.hypot(dx, dy);
  if (d <= 1.7) return true;
  for (const r of [5, 10]) {
    if (dx >= 0 && dy <= 0 && Math.abs(d - r) <= hw) return true;
    if (Math.hypot(u - cx, v - (cy - r)) <= hw) return true;
    if (Math.hypot(u - (cx + r), v - cy) <= hw) return true;
  }
  return false;
}
const inMark = (u, v) => inBody(u, v) && !inSignal(u, v);

// Coverage of the mark at pixel (x, y) for a 32-unit grid of `grid` px at (gx, gy).
function markCoverage(x, y, gx, gy, grid) {
  const s = grid / 32;
  const u0 = (x - gx) / s, v0 = (y - gy) / s;
  if (u0 < 2 || u0 > 30 || v0 < 4 || v0 > 28) return 0;
  const n = 5;
  let hit = 0;
  for (let j = 0; j < n; j++) for (let i = 0; i < n; i++) if (inMark((x - gx + (i + 0.5) / n) / s, (y - gy + (j + 0.5) / n) / s)) hit++;
  return hit / (n * n);
}

// ---- glows ---------------------------------------------------------------------------
// A disc of radius R blurred by a Gaussian of sigma, drawn to radius R + 3 sigma.
// Profiles match the references: Cinema's big glow (R 550, blur 160) and small glow (R 350, blur 160).
function erfc(x) {
  // Abramowitz and Stegun 7.1.26
  const z = Math.abs(x);
  const t = 1 / (1 + 0.5 * z);
  const r = t * Math.exp(-z * z - 1.26551223 + t * (1.00002368 + t * (0.37409196 + t * (0.09678418 + t * (-0.18628806 + t * (0.27886807 + t * (-1.13520398 + t * (1.48851587 + t * (-0.82215223 + t * 0.17087277)))))))));
  return x >= 0 ? r : 2 - r;
}
function glow(size, R, sigma, seed) {
  const E = R + 3 * sigma;
  const rand = rng(seed);
  const c = (size - 1) / 2;
  const at = (r) => 0.5 * erfc((r - R) / (sigma * Math.SQRT2));
  const peak = at(0);
  return png(size, size, 4, (x, y) => {
    const r = (Math.hypot(x - c, y - c) / (size / 2)) * E;
    const a = r >= E ? 0 : at(r) / peak;
    return white(a + (a > 0 ? (rand() - 0.5) / 255 : 0));
  });
}

// ---- rounded rectangles ----------------------------------------------------------------
function sdRoundBox(px, py, w, h, r) {
  const qx = Math.abs(px - w / 2) - (w / 2 - r);
  const qy = Math.abs(py - h / 2) - (h / 2 - r);
  return Math.min(Math.max(qx, qy), 0) + Math.hypot(Math.max(qx, 0), Math.max(qy, 0)) - r;
}
// Roku 9-patch: 1 px border, black marks on top/left for the stretch band (the two
// middle pixels), on bottom/right for the content area.
function ninePatch(r, stroke) {
  const inner = 2 * r + 2;
  const size = inner + 2;
  const black = [0, 0, 0, 255];
  const clear = [0, 0, 0, 0];
  return png(size, size, 4, (x, y) => {
    const onTop = y === 0, onLeft = x === 0, onBottom = y === size - 1, onRight = x === size - 1;
    if (onTop || onBottom) {
      if (x === 0 || x === size - 1) return clear;
      if (onTop) return x === r + 1 || x === r + 2 ? black : clear;
      return black;
    }
    if (onLeft || onRight) {
      if (onLeft) return y === r + 1 || y === r + 2 ? black : clear;
      return black;
    }
    const px = x - 1 + 0.5, py = y - 1 + 0.5;
    const outer = clamp01(0.5 - sdRoundBox(px, py, inner, inner, r));
    if (!stroke) return white(outer);
    const ri = Math.max(r - stroke, 0);
    const innerCov = clamp01(0.5 - sdRoundBox(px - stroke, py - stroke, inner - 2 * stroke, inner - 2 * stroke, ri));
    return white(outer - innerCov);
  });
}

// ---- write -------------------------------------------------------------------------------
const outDir = path.join(app, 'images');
const uiDir = path.join(outDir, 'ui');
fs.mkdirSync(uiDir, { recursive: true });
for (const f of fs.readdirSync(uiDir)) fs.unlinkSync(path.join(uiDir, f));
const written = [];
const put = (rel, buf) => {
  fs.writeFileSync(path.join(outDir, rel), buf);
  written.push(`images/${rel} ${buf.length} B`);
};

// Channel art: pink mark centred on neutral-950 with a faint pink glow behind it.
function channelArt(w, h, grid, glowAlpha) {
  const gx = (w - grid) / 2, gy = (h - grid) / 2;
  const R = grid * 0.55, sigma = grid * 0.45;
  const E = R + 3 * sigma;
  const rand = rng(w * 7 + h);
  const peak = 0.5 * erfc(-R / (sigma * Math.SQRT2));
  return png(w, h, 3, (x, y) => {
    let base = bg;
    if (glowAlpha > 0) {
      const r = Math.hypot(x + 0.5 - w / 2, y + 0.5 - h / 2);
      const a = r >= E ? 0 : (glowAlpha * 0.5 * erfc((r - R) / (sigma * Math.SQRT2))) / peak;
      if (a > 0) base = bg.map((b, i) => Math.round(clamp01((b + (pink[i] - b) * a + (rand() - 0.5)) / 255) * 255));
    }
    const c = markCoverage(x, y, gx, gy, grid);
    if (c === 0) return base;
    return base.map((b, i) => Math.round(b + (pink[i] - b) * c));
  });
}
put('icon_focus_fhd.png', channelArt(540, 405, 240, 0.22));
put('icon_focus_hd.png', channelArt(290, 218, 130, 0.22));
put('icon_side_hd.png', channelArt(108, 69, 52, 0));
put('splash_fhd.png', channelArt(1920, 1080, 300, 0.14));

for (const px of [40, 56, 64, 96]) put(`ui/mark_${px}.png`, png(px, px, 4, (x, y) => white(markCoverage(x, y, 0, 0, px))));

for (const px of [256, 512]) {
  put(`ui/glow_soft_${px}.png`, glow(px, 550, 160, px + 1));
  put(`ui/glow_wide_${px}.png`, glow(px, 350, 160, px + 2));
}

// Signal: rings about (1380, 540) with radii 260/400/560/740 and opacities .6/.35/.18/.08
// (docs/design/looks/B-tv). The image covers x 640..1920 of the screen at half resolution.
{
  const rings = [[260, 0.6], [400, 0.35], [560, 0.18], [740, 0.08]];
  const W = 640, H = 540, cx = (1380 - 640) / 2, cy = 540 / 2, half = 0.625; // 2.5 px stroke on screen
  put('ui/rings_signal.png', png(W, H, 4, (x, y) => {
    const d = Math.hypot(x + 0.5 - cx, y + 0.5 - cy);
    let a = 0;
    for (const [r, o] of rings) a = Math.max(a, o * clamp01(half + 0.5 - Math.abs(d - r / 2)));
    return white(a);
  }));
}
{
  const S = 512, c = S / 2, r = S * 0.42, w = S * 0.035;
  put('ui/wave_512.png', png(S, S, 4, (x, y) => {
    const d = Math.hypot(x + 0.5 - c, y + 0.5 - c);
    return white(Math.exp(-(((d - r) / w) ** 2)) * (d < r ? 1 : 1));
  }));
}
put('ui/dot_128.png', png(128, 128, 4, (x, y) => white(clamp01(64.5 - Math.hypot(x + 0.5 - 64, y + 0.5 - 64)))));
{
  const rand = rng(9);
  const ease = (t) => t * t * (3 - 2 * t);
  put('ui/scrim_bottom.png', png(4, 256, 4, (x, y) => [0, 0, 0, byte(0.9 * ease(y / 255) ** 1.2 + (rand() - 0.5) / 255)]));
  put('ui/scrim_top.png', png(4, 256, 4, (x, y) => [0, 0, 0, byte(0.75 * ease(1 - y / 255) ** 1.4 + (rand() - 0.5) / 255)]));
}
for (const r of [10, 16, 24, 32, 35, 40, 45, 56]) {
  put(`ui/rr${r}.9.png`, ninePatch(r, 0));
  put(`ui/rr${r}_s2.9.png`, ninePatch(r, 2));
  put(`ui/rr${r}_s4.9.png`, ninePatch(r, 4));
}
for (const w of written) console.log(w);
