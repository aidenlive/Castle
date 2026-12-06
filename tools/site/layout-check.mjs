#!/usr/bin/env node
// Layout and accessibility checks on the built site, opened from disk with Playwright (Chromium).
//   node tools/site/layout-check.mjs                 checks every page at 390px and 1440px, light and dark
//   node tools/site/layout-check.mjs --shots <dir>   also saves review screenshots to <dir>
//   node tools/site/layout-check.mjs --final         also writes docs/screenshot.png and the mobile screenshot
// Checks: no horizontal overflow; navigation islands align with the content frame (±1px); every
// icon-only control is square, ≥44px and labelled; no element has a border on exactly one inline
// edge; no "§" in rendered text; one h1, main/header/footer landmarks and a skip link per page;
// unique titles; fonts load.
import { readdirSync, statSync, mkdirSync } from 'node:fs';
import { join, relative } from 'node:path';
import { pathToFileURL } from 'node:url';
import { createRequire } from 'node:module';
import { root } from './lib/config.mjs';

const require = createRequire(import.meta.url);
let playwright;
try { playwright = require('playwright'); } catch { playwright = require(require.resolve('playwright', { paths: ['/usr/lib/node_modules', '/usr/local/lib/node_modules', process.cwd()] })); }

const args = process.argv.slice(2);
const shotsDir = args.includes('--shots') ? args[args.indexOf('--shots') + 1] : null;
const final = args.includes('--final');

function walk(dir) {
  const out = [];
  for (const name of readdirSync(dir).sort()) {
    const p = join(dir, name);
    if (statSync(p).isDirectory()) out.push(...walk(p));
    else if (name.endsWith('.html')) out.push(p);
  }
  return out;
}
const pages = [join(root, 'index.html'), ...walk(join(root, 'public'))];

const VIEWPORTS = [{ width: 390, height: 844 }, { width: 1440, height: 900 }];
const THEMES = ['light', 'dark'];
const failures = [];
const titles = new Map();

const inPage = () => {
  const out = [];
  const vis = (el) => {
    const r = el.getBoundingClientRect();
    const cs = getComputedStyle(el);
    const shown = el.checkVisibility ? el.checkVisibility({ visibilityProperty: true, contentVisibilityAuto: true }) : true;
    return shown && !el.closest('details:not([open]) > :not(summary)') && r.width > 0 && r.height > 0 && cs.visibility !== 'hidden' && cs.display !== 'none';
  };
  const de = document.documentElement;
  if (de.scrollWidth > window.innerWidth + 0.5) {
    const wide = [...document.querySelectorAll('body *')].filter((el) => el.getBoundingClientRect().right > window.innerWidth + 1 && !el.closest('.table-scroll, pre, .figure-scroll')).slice(0, 3).map((el) => el.tagName.toLowerCase() + (el.className && typeof el.className === 'string' ? '.' + el.className.split(' ').join('.') : ''));
    out.push(`horizontal overflow: ${de.scrollWidth} > ${window.innerWidth} (${wide.join(', ')})`);
  }
  // Navigation islands align with the content frame.
  const frame = document.querySelector('main .frame');
  const brand = document.querySelector('.island-brand');
  const util = document.querySelector('.island-utility');
  if (frame && brand && util) {
    const f = frame.getBoundingClientRect();
    const b = brand.getBoundingClientRect();
    const u = util.getBoundingClientRect();
    if (Math.abs(b.left - f.left) > 1) out.push(`brand island left ${b.left.toFixed(1)} ≠ frame left ${f.left.toFixed(1)}`);
    if (Math.abs(u.right - f.right) > 1) out.push(`utility island right ${u.right.toFixed(1)} ≠ frame right ${f.right.toFixed(1)}`);
    for (const el of document.querySelectorAll('.island')) if (vis(el) && Math.round(el.getBoundingClientRect().height) !== 56) out.push(`island height ${el.getBoundingClientRect().height}`);
    const dock = document.querySelector('.dock-row');
    if (dock && vis(dock)) {
      const d = dock.getBoundingClientRect();
      if (Math.abs(d.left - f.left) > 1 || Math.abs(d.right - f.right) > 1) out.push('dock circles do not align with the frame');
    }
  }
  // Icon-only controls: square, at least 44px, labelled.
  for (const el of document.querySelectorAll('a, button, summary')) {
    if (!vis(el)) continue;
    const text = (el.textContent || '').trim();
    if (text) continue;
    const r = el.getBoundingClientRect();
    const label = el.getAttribute('aria-label');
    const name = el.className || el.tagName;
    if (!label) out.push(`icon-only control without aria-label: ${name}`);
    if (Math.abs(r.width - r.height) > 0.5) out.push(`icon-only control not square: ${name} ${r.width}×${r.height}`);
    if (r.width < 44 || r.height < 44) out.push(`icon-only control under 44px: ${name} ${r.width}×${r.height}`);
  }
  // No border on exactly one inline edge (side stripes), elements and pseudo-elements.
  const edge = (cs) => [cs.borderLeftStyle !== 'none' && parseFloat(cs.borderLeftWidth) > 0, cs.borderRightStyle !== 'none' && parseFloat(cs.borderRightWidth) > 0];
  for (const el of document.querySelectorAll('*')) {
    for (const pseudo of [null, '::before', '::after']) {
      const cs = getComputedStyle(el, pseudo);
      if (pseudo && (cs.content === 'none' || cs.content === 'normal')) continue;
      const [l, r] = edge(cs);
      if (l !== r) out.push(`single inline-edge border: ${el.tagName.toLowerCase()}.${el.className}${pseudo || ''}`);
    }
  }
  if (document.body.innerText.includes('§')) out.push('rendered text contains §');
  const h1s = document.querySelectorAll('h1').length;
  if (h1s !== 1) out.push(`${h1s} h1 elements`);
  for (const sel of ['header.site-header', 'main#main', 'footer.site-footer', 'a.skip-link[href="#main"]']) if (!document.querySelector(sel)) out.push(`missing ${sel}`);
  return { problems: out, title: document.title, fonts: [...document.fonts].filter((f) => f.status === 'loaded').map((f) => `${f.family} ${f.weight}`) };
};

const browser = await playwright.chromium.launch();
let runs = 0;
const shots = shotsDir ? ['public/index.html', 'public/docs/protocol/crp-v1.html', 'public/devices/index.html', 'public/design/index.html'] : [];
if (shotsDir) mkdirSync(shotsDir, { recursive: true });
const fontsSeen = new Set();

for (const theme of THEMES) {
  for (const vp of VIEWPORTS) {
    const ctx = await browser.newContext({ viewport: vp, deviceScaleFactor: 1, colorScheme: theme });
    const page = await ctx.newPage();
    for (const file of pages) {
      const relp = relative(root, file);
      await page.goto(pathToFileURL(file).href);
      await page.evaluate(() => document.fonts.ready);
      const r = await page.evaluate(inPage);
      runs++;
      r.fonts.forEach((f) => fontsSeen.add(f));
      for (const p of r.problems) failures.push(`${relp} @${vp.width} ${theme}: ${p}`);
      if (theme === 'light' && vp.width === 1440) {
        if (titles.has(r.title)) failures.push(`${relp}: title "${r.title}" also used by ${titles.get(r.title)}`);
        titles.set(r.title, relp);
      }
      if (shots.includes(relp)) {
        const name = relp.replace(/^public\//, '').replace(/\/index\.html$|\.html$/, '').replace(/\//g, '-') || 'root';
        await page.screenshot({ path: join(shotsDir, `${name}-${vp.width}-${theme}.png`), fullPage: true });
      }
    }
    await ctx.close();
  }
}

// The menu sheet opens without scripts' help (native popover) and the theme toggle persists.
{
  const ctx = await browser.newContext({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 1, colorScheme: 'light' });
  const page = await ctx.newPage();
  await page.goto(pathToFileURL(join(root, 'public/index.html')).href);
  await page.click('.dock-button[popovertarget]');
  const open = await page.evaluate(() => document.getElementById('site-sheet').matches(':popover-open'));
  if (!open) failures.push('menu sheet did not open');
  if (shotsDir) await page.screenshot({ path: join(shotsDir, 'sheet-390-light.png') });
  await page.keyboard.press('Escape');
  await page.click('[data-theme-toggle]');
  await page.reload();
  const t = await page.evaluate(() => document.documentElement.getAttribute('data-theme'));
  if (t !== 'dark') failures.push(`theme toggle did not persist (got ${t})`);
  await ctx.close();
  const nojs = await browser.newContext({ viewport: { width: 1440, height: 900 }, javaScriptEnabled: false });
  const p2 = await nojs.newPage();
  await p2.goto(pathToFileURL(join(root, 'public/docs/support/setup.html')).href);
  const ok = await p2.evaluate(() => !!document.querySelector('.docs-tree a[aria-current]') && getComputedStyle(document.querySelector('.docs-tree')).display !== 'none');
  if (!ok) failures.push('docs tree not usable without JavaScript');
  await nojs.close();
}

if (final) {
  const c1 = await browser.newContext({ viewport: { width: 1440, height: 900 }, deviceScaleFactor: 2, colorScheme: 'light' });
  const p1 = await c1.newPage();
  await p1.goto(pathToFileURL(join(root, 'public/index.html')).href);
  await p1.evaluate(() => document.fonts.ready);
  // The README hero shows the demo at its payoff: the video playing on the TV.
  await p1.evaluate(() => {
    const t = document.querySelector('[data-demo-toggle]');
    if (t && !t.hidden && t.getAttribute('aria-pressed') !== 'true') t.click();
    const s = document.querySelector('[data-demo]');
    if (s) s.dataset.demoStep = '2';
    if (t) t.style.visibility = 'hidden';
  });
  await p1.waitForTimeout(1200);
  await p1.screenshot({ path: join(root, 'docs/screenshot.png') });
  await c1.close();
  mkdirSync(join(root, 'public/assets/screenshots'), { recursive: true });
  const c2 = await browser.newContext({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 2, colorScheme: 'dark' });
  const p2 = await c2.newPage();
  await p2.goto(pathToFileURL(join(root, 'public/index.html')).href);
  await p2.evaluate(() => document.fonts.ready);
  await p2.screenshot({ path: join(root, 'public/assets/screenshots/landing-mobile.png') });
  await c2.close();
  console.log('layout: wrote docs/screenshot.png and public/assets/screenshots/landing-mobile.png');
}
await browser.close();

console.log(`layout: ${pages.length} pages × ${VIEWPORTS.length} widths × ${THEMES.length} themes = ${runs} runs; fonts loaded: ${[...fontsSeen].sort().join(', ') || 'none'}`);
if (failures.length) {
  const uniq = [...new Set(failures)];
  uniq.slice(0, 80).forEach((f) => console.error(`fail: ${f}`));
  console.error(`layout: ${uniq.length} problems`);
  process.exit(1);
}
console.log('layout: 0 problems');
