// index.html at the repository root: the "Get Castle" resource page for someone holding the repo.
import { marker, a } from '../lib/parts.mjs';
import { mdText } from '../lib/util.mjs';

export default function rootIndex({ P, site, esc, rel, docPath, read, exists }) {
  const out = P.rootIndex;
  // Requirements are stated once, in the local development guide.
  let needs = [];
  const guide = 'docs/guides/local-development.md';
  if (exists(guide)) {
    const sec = (read(guide).split(/^## Requirements$/m)[1] || '').split(/^## /m)[0];
    needs = sec.split('\n').filter((l) => /^\|/.test(l) && !/^\|\s*-/.test(l)).slice(1).map((l) => l.split('|').slice(1, -1).map((c) => mdText(c.trim())));
  }
  const reqs = needs.length ? needs.map(([f, n]) => `${esc(n)} (${esc(f.toLowerCase())})`).join('; ') : 'Node 20+';
  const rows = [
    ['Run it', `Install the Node packages, run every check, and start a reference receiver to cast to. ${exists(guide) ? a(out, docPath(guide), 'Local development') : ''}`, [[docPath('docs/support/setup.md'), 'Set up the apps']]],
    ['Read the docs', 'Setup, troubleshooting and FAQ for people using Castle; specification, protocol, architecture and decisions for people building it.', [[P.docs, 'Docs'], [docPath('docs/protocol/crp-v1.md'), 'CRP v1']]],
    ['See it', 'The public website, the design kit generated from the shared tokens, and the system graph.', [[P.home, 'Website'], [P.design, 'Design kit'], [P.system, 'System'], ['docs/screenshot.png', 'Screenshot']]],
    ['Get the source', `The repository on GitHub. Report problems in its issues.`, [[site.repo, 'GitHub'], [site.issues, 'Issues']]],
  ];
  const main = `<div class="frame page-head resource-head">
  <h1>Get Castle</h1>
  <p class="lead">${esc(site.purpose)}</p>
  <p class="meta-line"><span class="badge">v${site.version}</span><span>${esc(site.status)}</span><span aria-hidden="true">·</span><span>${esc(site.licence)}</span></p>
  <p class="meta-line"><span class="meta-key">Needs</span><span>${reqs}</span></p>
</div>
<div class="frame section-tight">
  <ol class="resource-rows plain">
    ${rows
      .map(
        ([t, body, links], i) => `<li class="resource-row">${marker(i + 1)}<div class="resource-body"><h2>${t}</h2><p>${body}</p></div><p class="resource-links">${links.map(([to, l]) => a(out, to, esc(l))).join('')}</p></li>`,
      )
      .join('\n    ')}
  </ol>
</div>
<div class="frame section-tight">
  <h2 class="h-sm" id="commands">Commands</h2>
  <pre class="code" tabindex="0" aria-labelledby="commands"><code>make setup        # install every Node package
make test         # contracts, sim, Roku unit tests, Android core tests
make validate     # tokens, contracts, sim, site check, Roku validation
make site         # rebuild public/ and this page from docs/
make site-serve   # serve public/ on http://localhost:8080
make roku         # package the Roku channel to apps/roku/out/</code></pre>
</div>`;
  return { out, title: 'Get Castle', description: `${site.purpose} Version ${site.version}, in development.`, section: '', main, bodyClass: 'page-resource' };
}
