// Markdown → HTML for docs pages: GitHub-style heading ids, an h2 outline, link rewriting.
import { Marked, Renderer } from 'marked';
import { posix } from 'node:path';
import { esc, slugger, stripTags, mdText, clip, rel } from './util.mjs';

// resolve(repoPath) → output path of the page for that repo path, or null.
// Returns { title, navTitle, description, html, toc }.
export function renderMarkdown({ src, md, out, resolve }) {
  const slug = slugger();
  const toc = [];
  let title = null;
  const missing = [];

  const marked = new Marked({ gfm: true });
  marked.use({
    renderer: {
      heading({ tokens, depth, text }) {
        const inner = this.parser.parseInline(tokens);
        const id = slug(stripTags(inner));
        if (depth === 1 && title === null) title = stripTags(inner);
        if (depth === 2) toc.push({ id, html: inner.replace(/<a [^>]*>|<\/a>/g, '') });
        return `<h${depth} id="${esc(id)}">${inner}</h${depth}>\n`;
      },
      link({ href, title: t, tokens }) {
        const inner = this.parser.parseInline(tokens);
        const r = rewrite(href);
        if (r.code) {
          // A repository file with no page: show the path as code, not a dead link.
          const plain = stripTags(inner).replace(/\/$/, '');
          const path = r.code.replace(/\/$/, '');
          if (/^<code>[^<]*<\/code>$/.test(inner)) return inner;
          if (plain === path || path.endsWith('/' + plain)) return `<code>${esc(r.code)}</code>`;
          return `${inner} (<code>${esc(r.code)}</code>)`;
        }
        const external = /^https?:/.test(r.href);
        return `<a href="${esc(r.href)}"${t ? ` title="${esc(t)}"` : ''}${external ? ' rel="external"' : ''}>${inner}</a>`;
      },
      table(token) {
        // Default rendering, wrapped so a wide table scrolls inside itself, not the page.
        let html = Renderer.prototype.table.call(this, token);
        // A table written with a blank header row (`| | |`) gets no header row.
        html = html.replace(/<thead>\s*<tr>(\s*<th[^>]*><\/th>)+\s*<\/tr>\s*<\/thead>/, '');
        return `<div class="table-scroll" tabindex="0" role="region" aria-label="Table">${html}</div>\n`;
      },
      code({ text, lang }) {
        const l = (lang || '').trim().split(/\s+/)[0];
        return `<pre class="code"${l ? ` data-lang="${esc(l)}"` : ''} tabindex="0"><code>${esc(text)}</code></pre>\n`;
      },
    },
  });

  function rewrite(href) {
    if (/^[a-z][a-z0-9+.-]*:/i.test(href) || href.startsWith('#')) return { href };
    const [p, hash] = href.split('#');
    const target = posix.normalize(posix.join(posix.dirname(src), decodeURI(p)));
    const page = resolve(target);
    if (page) return { href: rel(out, page) + (hash ? `#${hash}` : '') };
    missing.push(target);
    return { code: target };
  }

  // House style: section numbers are written as words, never with the section sign.
  const html = marked.parse(md).replace(/§\s*/g, 'section ');
  // Description: the first paragraph after the title.
  const para = md
    .replace(/^#.*$/m, '')
    .split(/\n\s*\n/)
    .map((b) => b.trim())
    .find((b) => b && !/^(#|\||```|[-*] |\d+\. |>|Status:)/.test(b));
  const description = clip(mdText(para || title || src));
  const navTitle = title || src;
  return { title: title || src, navTitle, description, html, toc, missing };
}
