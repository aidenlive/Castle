// Design tokens for the design kit and brand assets: values from packages/design/tokens.json,
// checked against the generated public/design/tokens.css so the kit never shows a token the site lacks.
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { root } from './config.mjs';
import { parseOklch, oklchToSrgb, contrast } from '../../tokens.mjs';

const hex = (v) => {
  const { r, g, b } = oklchToSrgb(parseOklch(v));
  return '#' + [r, g, b].map((n) => n.toString(16).padStart(2, '0')).join('').toUpperCase();
};

export function tokenData() {
  const json = JSON.parse(readFileSync(join(root, 'packages/design/tokens.json'), 'utf8'));
  const css = readFileSync(join(root, 'public/design/tokens.css'), 'utf8');
  const vars = new Set([...css.matchAll(/--([a-z0-9-]+):/g)].map((m) => m[1]));
  const need = [
    ...Object.keys(json.color.light).map((k) => `color-${k}`),
    ...Object.keys(json.space).map((k) => `spacing-${k}`),
    ...Object.keys(json.radius).map((k) => `rounded-${k}`),
    ...Object.keys(json.type).map((k) => `type-${k}-size`),
  ];
  const absent = need.filter((v) => !vars.has(v));
  if (absent.length) throw new Error(`tokens.css is missing ${absent.join(', ')}; run node tools/tokens.mjs`);
  const hexes = { light: {}, dark: {} };
  for (const t of ['light', 'dark']) for (const [k, v] of Object.entries(json.color[t])) hexes[t][k] = hex(v);
  const ratio = (theme, fg, bg) => contrast(oklchToSrgb(parseOklch(json.color[theme][fg])), oklchToSrgb(parseOklch(json.color[theme][bg])));
  return { json, hex: hexes, ratio };
}
