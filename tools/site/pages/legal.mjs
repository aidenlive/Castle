// public/privacy/, public/terms/ and public/releases/: rendered from the same Markdown as the docs,
// so each fact is written once (docs/support/privacy.md, docs/support/terms.md, CHANGELOG.md).
export default function legal({ P, site, esc, rel, docPath, read, exists, renderMarkdown, resolve }) {
  const page = (out, src, section, extraNote) => {
    const r = renderMarkdown({ src, md: read(src), out, resolve });
    const toc = r.toc.length > 2 ? `<nav class="page-toc" aria-label="On this page"><p class="tree-title">On this page</p><ul class="toc-list">${r.toc.map((t) => `<li><a href="#${esc(t.id)}">${t.html}</a></li>`).join('')}</ul></nav>` : '';
    const main = `<div class="frame page-reading"><article class="reading prose">${r.html}<p class="source-note">${extraNote} Source: <a href="${esc(rel(out, docPath(src)))}">${esc(r.title)} in the docs</a>.</p></article>${toc}</div>`;
    return { out, title: r.title, description: r.description, section, main };
  };
  const pages = [
    page(P.privacy, 'docs/support/privacy.md', '', 'The same policy covers the apps, the Roku channel and this site.'),
    page(P.terms, 'docs/support/terms.md', '', 'These terms are a draft until the owner approves them.'),
  ];
  if (exists('CHANGELOG.md')) {
    const p = page(P.releases, 'CHANGELOG.md', '', `Castle ${site.version} is the current version and is in development; no version has been released to a store.`);
    pages.push({ ...p, main: p.main.replace(/<h1 id="[^"]*">[^<]*<\/h1>/, '<h1 id="releases">Releases</h1>'), title: 'Releases', description: `Release notes for every Castle version. Current: ${site.version}, in development.` });
  } else {
    const out = P.releases;
    pages.push({
      out,
      title: 'Releases',
      description: `Castle ${site.version} is in development.`,
      section: '',
      main: `<div class="frame page-reading"><article class="reading prose"><h1>Releases</h1><h2 id="v${site.version}">${site.version}: in development</h2><p>No version of Castle has been released yet. Release notes appear here when one is.</p></article></div>`,
    });
  }
  return pages;
}
