#!/usr/bin/env node
// Builds the Castle website and docs into public/ (and the repository's index.html).
//   node tools/site/build.mjs           write every output
//   node tools/site/build.mjs --check   exit 1 if any output is missing or stale
// Deterministic: inputs are files in the repository; no clock, no randomness, sorted traversal.
import { readFileSync, writeFileSync, mkdirSync, existsSync, readdirSync, statSync } from 'node:fs';
import { join, dirname, posix } from 'node:path';
import { createRequire } from 'node:module';
import { root, site, P } from './lib/config.mjs';
import { shell, readingShell, pager } from './lib/template.mjs';
import { renderMarkdown } from './lib/markdown.mjs';
import { esc, rel, clip } from './lib/util.mjs';
import { markPaths } from './lib/icons.mjs';
import { receivers, crpEndpoints } from './lib/data.mjs';
import { tokenData } from './lib/tokens.mjs';

const here = dirname(new URL(import.meta.url).pathname);
const require = createRequire(import.meta.url);
const outputs = new Map(); // repo-relative path → string | Buffer
const emit = (path, content) => outputs.set(path, content);
const read = (p) => readFileSync(join(root, p), 'utf8');
const exists = (p) => existsSync(join(root, p));

// ---- 1. Sources -------------------------------------------------------------------
function walk(dir) {
  const out = [];
  for (const name of readdirSync(join(root, dir)).sort()) {
    const p = posix.join(dir, name);
    if (statSync(join(root, p)).isDirectory()) out.push(...walk(p));
    else if (name.endsWith('.md')) out.push(p);
  }
  return out;
}

const ROOT_DOCS = ['ROADMAP.md', 'CHANGELOG.md', 'SECURITY.md', 'CONTRIBUTORS.md', 'AGENTS.md'];
const sources = [...walk('docs'), ...ROOT_DOCS.filter(exists)];
if (exists('LICENSE')) sources.push('LICENSE');

function outFor(src) {
  if (src === 'docs/README.md') return P.docs;
  if (src === 'LICENSE') return 'public/docs/licence.html';
  if (!src.startsWith('docs/')) return `public/docs/${src.replace(/\.md$/, '').toLowerCase()}.html`;
  return `public/docs/${src.slice(5).replace(/\.md$/, '.html')}`;
}

// Sidebar groups, in reading order.
const START = ['docs/support/setup.md', 'docs/support/compatibility.md', 'docs/support/troubleshooting.md', 'docs/support/faq.md'];
const REFERENCE = ['docs/product/spec.md', 'docs/architecture.md', 'docs/protocol/crp-v1.md', 'docs/research/protocols.md', 'docs/research/feasibility.md', 'docs/research/competitive.md'];
const GUIDES = ['docs/guides/local-development.md', 'docs/guides/android.md', 'docs/guides/ios.md', 'docs/guides/roku.md', 'docs/guides/hardware-testing.md', 'docs/guides/release.md', 'docs/guides/dev-logins.md'];
const PROJECT = ['docs/README.md', 'ROADMAP.md', 'CHANGELOG.md', 'SECURITY.md', 'CONTRIBUTORS.md', 'AGENTS.md', 'docs/support/privacy.md', 'docs/support/terms.md', 'LICENSE'];

function groupOf(src) {
  if (START.includes(src)) return 'start';
  if (PROJECT.includes(src)) return 'project';
  if (src.startsWith('docs/guides/')) return 'guides';
  if (src.startsWith('docs/decisions/')) return 'decisions';
  if (src.startsWith('docs/support/')) return 'start';
  return 'reference';
}
const order = (list) => (a, b) => {
  const ia = list.indexOf(a), ib = list.indexOf(b);
  return (ia < 0 ? 999 : ia) - (ib < 0 ? 999 : ib) || (a < b ? -1 : a > b ? 1 : 0);
};
const GROUPS = [
  { id: 'start', title: 'Start', sort: order(START) },
  { id: 'guides', title: 'Guides', sort: order(GUIDES) },
  { id: 'reference', title: 'Reference', sort: order(REFERENCE) },
  { id: 'decisions', title: 'Decisions', sort: order([]) },
  { id: 'project', title: 'Project', sort: order(PROJECT) },
];

// Directory links (`decisions/`) get a generated listing page.
const dirs = [...new Set(sources.filter((s) => s.startsWith('docs/') && s.split('/').length > 2).map((s) => posix.dirname(s)))].sort();
const dirOut = (d) => `public/docs/${d.slice(5)}/index.html`;

const pageBySource = new Map(sources.map((s) => [s, outFor(s)]));
function resolve(repoPath) {
  const p = repoPath.replace(/\/$/, '');
  if (pageBySource.has(p)) return pageBySource.get(p);
  if (p === 'packages/contracts/schema/crp-v1.schema.json') return P.schema;
  if (p === 'docs') return P.docs;
  if (dirs.includes(p)) return dirOut(p);
  if (p === 'public' || p === 'public/index.html') return P.home;
  return null;
}
export const docPath = (src) => pageBySource.get(src) || resolve(src) || P.docs;

// ---- 2. Docs pages ----------------------------------------------------------------
const missingLinks = new Set();
const docs = sources.map((src) => {
  const out = outFor(src);
  if (src === 'LICENSE') {
    const text = read(src);
    return { src, out, group: 'project', title: 'Licence', navTitle: 'Licence', description: clip(text.split('\n\n')[0].replace(/\s+/g, ' ')), html: `<h1 id="licence">Licence</h1>\n<pre class="code licence" tabindex="0"><code>${esc(text)}</code></pre>\n<p>The licence file is <code>LICENSE</code> at the repository root.</p>`, toc: [] };
  }
  const r = renderMarkdown({ src, md: read(src), out, resolve });
  r.missing.forEach((m) => missingLinks.add(`${src} → ${m}`));
  const navTitle = src === 'docs/README.md' ? 'Overview' : r.navTitle;
  return { src, out, group: groupOf(src), ...r, navTitle };
});

const groups = GROUPS.map((g) => ({ ...g, pages: docs.filter((d) => d.group === g.id).sort((a, b) => g.sort(a.src, b.src)) })).filter((g) => g.pages.length);
const flat = groups.flatMap((g) => g.pages);

for (const [i, d] of flat.entries()) {
  const group = groups.find((g) => g.id === d.group);
  const main = readingShell({ out: d.out, groups, toc: d.toc, article: d.html, pager: pager(d.out, flat[i - 1], flat[i + 1]), crumb: group.title });
  emit(d.out, shell({ out: d.out, title: d.out === P.docs ? 'Docs' : `${d.title} · Docs`, description: d.description, section: 'docs', main, docPath }));
}

// Directory listings.
for (const d of dirs) {
  const out = dirOut(d);
  const pages = docs.filter((x) => posix.dirname(x.src) === d).sort((a, b) => (a.src < b.src ? -1 : 1));
  const name = d.slice(5).replace(/^./, (c) => c.toUpperCase());
  const title = name === 'Decisions' ? 'Decision records' : name;
  const list = pages.map((p) => `<li><a class="card list-card" href="${esc(rel(out, p.out))}"><span class="list-card-title">${esc(p.navTitle)}</span><span class="list-card-text">${esc(p.description)}</span></a></li>`).join('');
  const article = `<h1 id="${d.slice(5)}">${esc(title)}</h1>\n<p>${pages.length} ${pages.length === 1 ? 'page' : 'pages'} in <code>${esc(d)}/</code>.</p>\n<ul class="card-list">${list}</ul>`;
  emit(out, shell({ out, title: `${title} · Docs`, description: `Every page in ${d}/ of the Castle documentation.`, section: 'docs', main: readingShell({ out, groups, toc: [], article, pager: '' }), docPath }));
}

// ---- 3. Hand-written pages from tools/site/pages/ ----------------------------------
const endpoints = crpEndpoints();
const tokens = tokenData();
const ctx = { site, P, rel, esc, docPath, groups, docs, flat, receivers, endpoints, tokens, read, exists, renderMarkdown, resolve, readingShell, shell };
const pageModules = readdirSync(join(here, 'pages')).filter((f) => f.endsWith('.mjs')).sort();
const pages = [];
for (const f of pageModules) {
  const mod = await import(join(here, 'pages', f));
  for (const pg of [].concat(mod.default(ctx))) {
    pages.push(pg);
    emit(pg.out, pg.raw ?? shell({ ...pg, docPath }));
  }
}

// Search: every page as a list that also works without scripts.
{
  const out = P.search;
  const all = [
    ...pages.filter((p) => p.out.startsWith('public/') && p.out !== out).map((p) => ({ out: p.out, title: p.title, description: p.description, kind: 'Page' })),
    ...flat.map((d) => ({ out: d.out, title: d.title, description: d.description, kind: groups.find((g) => g.id === d.group).title, extra: d.toc.map((t) => t.html.replace(/<[^>]+>/g, '')).join(' ') })),
  ];
  const items = all
    .map((p) => `<li data-search="${esc([p.title, p.description, p.kind, p.extra || ''].join(' ').toLowerCase())}"><a class="card list-card" href="${esc(rel(out, p.out))}"><span class="list-card-kind">${esc(p.kind)}</span><span class="list-card-title">${esc(p.title)}</span><span class="list-card-text">${esc(p.description)}</span></a></li>`)
    .join('');
  const main = `<div class="frame page-head">
  <h1>Search</h1>
  <p class="lead">Every page of the site and the docs. Type to filter the list.</p>
  <form class="search-form" role="search" action="#" data-search-form>
    <label for="q" class="label">Search the site</label>
    <input id="q" name="q" type="search" class="field" autocomplete="off" spellcheck="false" placeholder="pairing, DLNA, 403…" data-search-input>
  </form>
  <p class="search-count" aria-live="polite" data-search-count>${all.length} pages</p>
</div>
<div class="frame section-tight"><ul class="card-list" data-search-list>${items}</ul><p class="empty" hidden data-search-empty>No page matches. Try a shorter word, or see <a href="${esc(rel(out, docPath('docs/support/faq.md')))}">the FAQ</a>.</p></div>`;
  emit(out, shell({ out, title: 'Search', description: 'Search every page of the Castle website and documentation.', section: 'search', main, docPath }));
  pages.push({ out, title: 'Search', description: 'Search every page.' });
}

// ---- 4. Machine-readable outputs ---------------------------------------------------
emit(P.schema, read('packages/contracts/schema/crp-v1.schema.json'));

{
  const lines = [
    `# ${site.name}`,
    '',
    `> ${site.purpose}`,
    '',
    `Version: ${site.version}`,
    `Status: ${site.statusLine}`,
    `Source: ${site.repo}`,
    `Support: ${site.issues}`,
    'Network: local only. No account, no analytics, no backend.',
    '',
    '## Pages',
    '',
    ...pages.filter((p) => p.out.startsWith('public/')).map((p) => `- ${rel(P.llm, p.out)}: ${p.title}`),
    '',
    '## Docs',
    '',
    ...groups.flatMap((g) => [`### ${g.title}`, ...g.pages.map((d) => `- ${rel(P.llm, d.out)}: ${d.title}. ${d.description}`), '']),
    '## Castle Receiver Protocol v1 endpoints',
    '',
    `Base: http://<receiver>:47630/crp/v1. Spec: ${rel(P.llm, docPath('docs/protocol/crp-v1.md'))}. Schema: ${rel(P.llm, P.schema)}.`,
    '',
    ...endpoints.map((e) => `- ${e.method} ${e.path} · ${e.signed ? 'signed' : 'unsigned'} · ${e.summary}`),
    '',
  ];
  if (exists('AGENTS.md')) {
    const agents = read('AGENTS.md');
    const never = (agents.split(/^## Never\s*$/m)[1] || agents).split(/^## /m)[0];
    const rules = never.split('\n').filter((l) => /^\s*(\d+\.|[-*])\s+/.test(l)).map((l) => l.trim().replace(/^(\d+\.|[-*])\s+/, '- ')).slice(0, 40);
    lines.push('## Rules for agents (summary of AGENTS.md)', '', ...rules.map((r) => r.replace(/\[([^\]]+)\]\([^)]+\)/g, '$1')), '', `Full text: ${rel(P.llm, docPath('AGENTS.md'))}`, '');
  }
  emit(P.llm, lines.join('\n'));
}

// ---- 5. Brand assets and fonts -----------------------------------------------------
emit(P.mark, `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" width="24" height="24" color="${tokens.hex.light.primary}"><title>Castle</title>${markPaths}</svg>\n`);
emit(
  P.favicon,
  `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><style>svg{color:${tokens.hex.light.primary}}@media (prefers-color-scheme:dark){svg{color:${tokens.hex.dark.primary}}}</style>${markPaths}</svg>\n`,
);
const FONTS = [
  ['@fontsource/dm-sans/files/dm-sans-latin-400-normal.woff2', 'dm-sans-latin-400-normal.woff2'],
  ['@fontsource/dm-sans/files/dm-sans-latin-500-normal.woff2', 'dm-sans-latin-500-normal.woff2'],
  ['@fontsource/jetbrains-mono/files/jetbrains-mono-latin-400-normal.woff2', 'jetbrains-mono-latin-400-normal.woff2'],
  ['@fontsource/jetbrains-mono/files/jetbrains-mono-latin-500-normal.woff2', 'jetbrains-mono-latin-500-normal.woff2'],
];
for (const [from, name] of FONTS) emit(`public/assets/fonts/${name}`, readFileSync(require.resolve(from)));

// ---- 6. Write or check -------------------------------------------------------------
const check = process.argv.includes('--check');
let stale = 0;
for (const [path, content] of [...outputs].sort(([a], [b]) => (a < b ? -1 : 1))) {
  const abs = join(root, path);
  const buf = Buffer.isBuffer(content) ? content : Buffer.from(content);
  if (check) {
    if (!existsSync(abs) || !readFileSync(abs).equals(buf)) { console.error(`stale: ${path}`); stale++; }
  } else {
    mkdirSync(dirname(abs), { recursive: true });
    if (!existsSync(abs) || !readFileSync(abs).equals(buf)) writeFileSync(abs, buf);
  }
}
for (const m of [...missingLinks].sort()) if (process.argv.includes('--verbose')) console.log(`as code (no page): ${m}`);
if (check) {
  if (stale) { console.error(`site: ${stale} of ${outputs.size} outputs stale; run node tools/site/build.mjs`); process.exit(1); }
  console.log(`site: ${outputs.size} outputs up to date`);
} else {
  console.log(`site: ${outputs.size} outputs (${flat.length} docs pages, ${pages.length} site pages), ${missingLinks.size} repo links shown as code`);
}
