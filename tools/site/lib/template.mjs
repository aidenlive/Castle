// The one shared shell: head, navigation islands, mobile dock and sheet, footer, docs reading shell.
// Every page of the site (hand-written templates, generated docs, the repository index) is wrapped here.
import { esc, rel } from './util.mjs';
import { icon, mark } from './icons.mjs';
import { site, P } from './config.mjs';

export const nav = [
  { key: 'download', label: 'Download', to: P.download },
  { key: 'devices', label: 'Devices', to: P.devices },
  { key: 'docs', label: 'Docs', to: P.docs },
  { key: 'developers', label: 'Developers', to: P.developers },
  { key: 'support', label: 'Support', to: P.support },
];

// Footer link columns. Paths are filled in by build.mjs once docs pages are known.
export function footerColumns(docPath) {
  return [
    { title: 'Product', links: [['Download', P.download], ['Devices', P.devices], ['Releases', P.releases]] },
    {
      title: 'Help',
      links: [
        ['Setup', docPath('docs/support/setup.md')],
        ['Troubleshooting', docPath('docs/support/troubleshooting.md')],
        ['FAQ', docPath('docs/support/faq.md')],
        ['Report an issue', site.issues],
      ],
    },
    {
      title: 'Developers',
      links: [
        ['Docs', P.docs],
        ['Protocol', docPath('docs/protocol/crp-v1.md')],
        ['Design kit', P.design],
        ['System', P.system],
        ['llm.txt', P.llm],
        ['Source', site.repo],
      ],
    },
  ];
}

const ext = (to) => /^https?:/.test(to);

function link(out, to, label, attrs = '') {
  const e = ext(to);
  return `<a href="${esc(rel(out, to))}"${attrs}${e ? ' rel="external"' : ''}>${label}${e ? `<span class="visually-hidden"> (opens GitHub)</span>` : ''}</a>`;
}

function header(out, section) {
  const u = (p) => esc(rel(out, p));
  const links = nav
    .map((n) => `<li><a href="${u(n.to)}"${n.key === section ? ' aria-current="page"' : ''}>${n.label}</a></li>`)
    .join('');
  return `<header class="site-header">
  <div class="frame header-row">
    <a class="island island-brand" href="${u(P.home)}" aria-label="Castle home">${mark()}<span class="brand-name" aria-hidden="true">Castle</span></a>
    <nav class="island island-links" aria-label="Primary"><ul>${links}</ul></nav>
    <div class="island island-utility">
      <a class="icon-button" href="${u(P.search)}" aria-label="Search"${section === 'search' ? ' aria-current="page"' : ''}>${icon.search}</a>
      <button class="icon-button theme-toggle" type="button" aria-label="Switch theme" data-theme-toggle>${icon.theme}</button>
    </div>
  </div>
</header>`;
}

function dock(out, section) {
  const u = (p) => esc(rel(out, p));
  const links = nav
    .map((n) => `<li><a href="${u(n.to)}"${n.key === section ? ' aria-current="page"' : ''}>${n.label}</a></li>`)
    .join('');
  return `<div class="dock" data-dock>
  <div class="frame dock-row">
    <button class="island dock-button" type="button" popovertarget="site-sheet" aria-label="Menu" aria-controls="site-sheet">${icon.menu}</button>
    <a class="island dock-button" href="#top" aria-label="Back to top">${icon.up}</a>
  </div>
</div>
<div class="sheet" id="site-sheet" popover>
  <div class="sheet-head">
    <span class="sheet-title">Menu</span>
    <button class="icon-button" type="button" popovertarget="site-sheet" popovertargetaction="hide" aria-label="Close menu">${icon.close}</button>
  </div>
  <nav aria-label="Menu"><ul class="sheet-links">${links}<li><a href="${u(P.home)}"${section === 'home' ? ' aria-current="page"' : ''}>Home</a></li></ul></nav>
</div>`;
}

function footer(out, docPath) {
  const cols = footerColumns(docPath)
    .map(
      (c) => `<div class="footer-col"><h2 class="footer-title">${c.title}</h2><ul>${c.links
        .map(([l, to]) => `<li>${link(out, to, esc(l))}</li>`)
        .join('')}</ul></div>`,
    )
    .join('');
  return `<footer class="site-footer">
  <div class="frame">
    <p class="footer-closing">Castle plays what you choose on the TV you choose, and keeps it on your home network.</p>
    <div class="footer-cols">${cols}</div>
    <p class="footer-meta"><span>© ${site.year} ${site.name}</span><span aria-hidden="true">·</span><span class="badge">v${site.version}</span><span aria-hidden="true">·</span><span>${esc(site.licence)}</span><span aria-hidden="true">·</span>${link(out, docPath('LICENSE'), 'Licence')}<span aria-hidden="true">·</span>${link(out, P.privacy, 'Privacy')}<span aria-hidden="true">·</span>${link(out, P.terms, 'Terms')}</p>
  </div>
</footer>`;
}

// Runs before first paint: applies a stored theme choice and marks that scripts run.
const headScript =
  "(function(d){d.classList.remove('no-js');d.classList.add('js');try{var t=localStorage.getItem('castle-theme');if(t==='light'||t==='dark')d.setAttribute('data-theme',t)}catch(e){}})(document.documentElement);";

export function shell({ out, title, description, section = '', main, docPath, bodyClass = '' }) {
  const u = (p) => esc(rel(out, p));
  const fullTitle = section === 'home' ? title : `${title} · Castle`;
  return `<!doctype html>
<html lang="en" class="no-js">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${esc(fullTitle)}</title>
<meta name="description" content="${esc(description)}">
<meta name="color-scheme" content="light dark">
<link rel="icon" href="${u(P.favicon)}" type="image/svg+xml">
<link rel="stylesheet" href="${u(P.tokens)}">
<link rel="stylesheet" href="${u(P.css)}">
<script>${headScript}</script>
<script src="${u(P.js)}" defer></script>
</head>
<body${bodyClass ? ` class="${bodyClass}"` : ''} id="top">
<a class="skip-link" href="#main">Skip to content</a>
${header(out, section)}
<main id="main" tabindex="-1">
${main}
</main>
${footer(out, docPath)}
${dock(out, section)}
</body>
</html>
`;
}

// ---- Docs reading shell ----------------------------------------------------------

export function docsTree(out, groups, current) {
  return groups
    .map(
      (g) => `<div class="tree-group"><p class="tree-title">${esc(g.title)}</p><ul>${g.pages
        .map(
          (p) =>
            `<li><a href="${esc(rel(out, p.out))}"${p.out === current ? ' aria-current="page"' : ''}>${esc(p.navTitle)}</a></li>`,
        )
        .join('')}</ul></div>`,
    )
    .join('');
}

const tocList = (toc) =>
  `<ul class="toc-list">${toc.map((t) => `<li><a href="#${esc(t.id)}">${t.html}</a></li>`).join('')}</ul>`;

export function readingShell({ out, groups, toc, article, pager, crumb }) {
  const tree = (cur) => docsTree(out, groups, cur);
  const hasToc = toc.length > 1;
  return `<div class="frame docs">
  <nav class="docs-rail docs-tree" aria-label="Docs">${tree(out)}</nav>
  <div class="docs-main">
    <div class="docs-disclosures">
      <details class="disclosure" data-docs-disclosure><summary><span>All docs</span>${icon.next}</summary><nav aria-label="Docs (compact)">${tree(out)}</nav></details>
      ${hasToc ? `<details class="disclosure" data-docs-disclosure><summary><span>On this page</span>${icon.next}</summary>${tocList(toc)}</details>` : ''}
    </div>
    <article class="reading prose">
      ${crumb ? `<p class="crumb">${esc(crumb)}</p>` : ''}
      ${article}
    </article>
    ${pager}
  </div>
  ${hasToc ? `<nav class="docs-rail docs-toc" aria-label="On this page"><p class="tree-title">On this page</p>${tocList(toc)}</nav>` : '<div class="docs-rail" aria-hidden="true"></div>'}
</div>`;
}

export function pager(out, prev, next) {
  if (!prev && !next) return '';
  const card = (p, dir) =>
    p
      ? `<a class="card pager-card pager-${dir}" href="${esc(rel(out, p.out))}" rel="${dir}"><span class="pager-label">${dir === 'prev' ? icon.prev + 'Previous' : 'Next' + icon.next}</span><span class="pager-title">${esc(p.navTitle)}</span></a>`
      : '<span></span>';
  return `<nav class="pager" aria-label="Previous and next page">${card(prev, 'prev')}${card(next, 'next')}</nav>`;
}
