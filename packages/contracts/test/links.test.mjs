// Reference implementation of the link library (ADR 0014), run against the shared fixtures so the
// fixtures are proven consistent before Android and iOS implement them.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const read = (p) => JSON.parse(readFileSync(new URL(p, import.meta.url), 'utf8'));
const TRACKING = /^(utm_.*|fbclid|gclid|dclid|msclkid|mc_eid|igshid|si)$/i;

export function normalize(input) {
  let u;
  try { u = new URL(String(input).trim()); } catch { return null; }
  if (u.protocol !== 'http:' && u.protocol !== 'https:') return null;
  u.hash = '';
  for (const k of [...u.searchParams.keys()]) if (TRACKING.test(k)) u.searchParams.delete(k);
  let s = `${u.protocol}//${u.host}${u.pathname === '/' ? '' : u.pathname}`;
  const q = u.searchParams.toString();
  if (q) s += `?${q}`;
  return s;
}
const host = (url) => new URL(url).hostname.replace(/^www\./, '');

function library() {
  const L = { recents: [], favorites: [], remember: true };
  L.visit = (url, title, at) => {
    const n = normalize(url); if (!n || !L.remember) return;
    const i = L.recents.findIndex((r) => r.url === n);
    const t = title && title.trim() ? title.trim() : null;
    const r = i >= 0 ? L.recents.splice(i, 1)[0] : { url: n, title: t ?? host(n), visits: 0 };
    if (t) r.title = t;
    r.visits += 1; r.lastVisitedAt = at;
    L.recents.unshift(r); L.recents.length = Math.min(L.recents.length, 100);
  };
  L.favorite = (url, title, at) => {
    const n = normalize(url); if (!n || L.favorites.some((f) => f.url === n)) return;
    const page = (title && title.trim()) || L.recents.find((r) => r.url === n)?.title || host(n);
    L.favorites.push({ url: n, title: page, pageTitle: page, addedAt: at });
  };
  L.rename = (url, name) => {
    const f = L.favorites.find((x) => x.url === normalize(url)); if (!f) return;
    const t = name.trim().slice(0, 200); f.title = t || f.pageTitle;
  };
  L.move = (url, to) => {
    const i = L.favorites.findIndex((x) => x.url === normalize(url)); if (i < 0) return;
    const [f] = L.favorites.splice(i, 1); L.favorites.splice(Math.max(0, Math.min(to, L.favorites.length)), 0, f);
  };
  return L;
}

for (const c of read('../fixtures/links/normalize.json').cases) {
  test(`normalize: ${JSON.stringify(c.input)}`, () => assert.equal(normalize(c.input), c.output));
}

for (const c of read('../fixtures/links/operations.json').cases) {
  test(`links: ${c.name}`, () => {
    const L = library();
    for (const o of c.ops) {
      if (o.op === 'visit') L.visit(o.url, o.title, o.at);
      else if (o.op === 'setRemember') L.remember = o.on;
      else if (o.op === 'removeRecent') L.recents = L.recents.filter((r) => r.url !== normalize(o.url));
      else if (o.op === 'clearRecents') L.recents = [];
      else if (o.op === 'favorite') L.favorite(o.url, o.title, o.at);
      else if (o.op === 'unfavorite') L.favorites = L.favorites.filter((f) => f.url !== normalize(o.url));
      else if (o.op === 'rename') L.rename(o.url, o.name);
      else if (o.op === 'move') L.move(o.url, o.to);
      else throw new Error(`unknown op ${o.op}`);
    }
    const e = c.expect;
    const cmp = (actual, want) => {
      assert.equal(actual.length, want.length, JSON.stringify(actual.map((a) => a.url)));
      want.forEach((w, i) => { for (const [k, v] of Object.entries(w)) assert.equal(actual[i][k], k === 'url' ? normalize(v) : v, `${i}.${k}`); });
    };
    if (e.recents) cmp(L.recents, e.recents);
    if (e.favorites) cmp(L.favorites, e.favorites);
    if (e.recentsCount !== undefined) assert.equal(L.recents.length, e.recentsCount);
    if (e.recentsFirst) assert.equal(L.recents[0].url, e.recentsFirst);
    if (e.recentsLast) assert.equal(L.recents.at(-1).url, e.recentsLast);
    for (const [u, v] of Object.entries(e.isFavorite ?? {})) assert.equal(L.favorites.some((f) => f.url === normalize(u)), v, u);
  });
}
