#!/usr/bin/env node
// Checks every internal link and asset reference in public/ and the repository index.html:
// the target file must exist and a #fragment must match an id in the target page.
//   node tools/site/links.mjs      exit 1 on any broken link
import { readFileSync, readdirSync, statSync, existsSync } from 'node:fs';
import { join, dirname, relative, posix } from 'node:path';
import { root } from './lib/config.mjs';

function walk(dir) {
  const out = [];
  for (const name of readdirSync(dir).sort()) {
    const p = join(dir, name);
    if (statSync(p).isDirectory()) out.push(...walk(p));
    else if (/\.(html|css|svg)$/.test(name)) out.push(p);
  }
  return out;
}

const files = [...walk(join(root, 'public')), join(root, 'index.html')];
const idCache = new Map();
const ids = (file) => {
  if (!idCache.has(file)) {
    const html = readFileSync(file, 'utf8');
    idCache.set(file, new Set([...html.matchAll(/\sid="([^"]+)"/g)].map((m) => m[1])));
  }
  return idCache.get(file);
};
const decode = (s) => s.replace(/&amp;/g, '&').replace(/&quot;/g, '"').replace(/&#39;/g, "'");

let checked = 0, anchors = 0, external = 0;
const broken = [];
const externalSet = new Set();
for (const file of files) {
  const text = readFileSync(file, 'utf8');
  const refs = file.endsWith('.css')
    ? [...text.matchAll(/url\(\s*["']?([^"')]+)["']?\s*\)/g)].map((m) => m[1])
    : [...text.matchAll(/\s(?:href|src)="([^"]*)"/g)].map((m) => decode(m[1]));
  for (const ref of refs) {
    if (/^(https?:|mailto:)/.test(ref)) { external++; externalSet.add(ref); continue; }
    if (/^(data:|javascript:)/.test(ref)) continue;
    if (ref.startsWith('/')) { broken.push(`${relative(root, file)}: root-absolute ${ref} breaks when opened from disk`); continue; }
    const [pathPart, frag] = ref.split('#');
    const path = pathPart.split('?')[0];
    const target = path === '' ? file : join(dirname(file), decodeURI(path));
    checked++;
    if (!existsSync(target) || statSync(target).isDirectory()) { broken.push(`${relative(root, file)}: ${ref} → missing ${relative(root, target)}`); continue; }
    if (frag !== undefined && frag !== '' && target.endsWith('.html')) {
      anchors++;
      if (frag !== 'top' && !ids(target).has(decodeURIComponent(frag))) broken.push(`${relative(root, file)}: ${ref} → no id "${frag}" in ${relative(root, target)}`);
      if (frag === 'top' && !ids(target).has('top')) broken.push(`${relative(root, file)}: #top missing`);
    }
  }
}

console.log(`links: ${files.length} files, ${checked} internal references (${anchors} with fragments), ${external} external (${externalSet.size} distinct, not fetched)`);
if (broken.length) {
  for (const b of broken) console.error(`broken: ${b}`);
  console.error(`links: ${broken.length} broken`);
  process.exit(1);
}
console.log('links: 0 broken');
