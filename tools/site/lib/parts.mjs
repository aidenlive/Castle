// Small building blocks for hand-written pages.
import { esc, rel } from './util.mjs';
import { icon } from './icons.mjs';

export const marker = (n) => `<span class="marker" aria-hidden="true">${String(n).padStart(2, '0')}</span>`;

export const sectionHead = (n, title, id, lead = '') =>
  `<div class="section-head">${marker(n)}<h2 id="${id}">${title}</h2></div>${lead ? `<p class="section-lead">${lead}</p>` : ''}`;

const SUPPORT = { yes: ['yes', 'Supported'], no: ['no', 'Not supported'], partial: ['partial', 'Partly supported'], pending: ['info', 'Pending'] };

// A status cell: shape + word, colour only reinforces it.
export function pill([state, word]) {
  const [ic, sr] = SUPPORT[state];
  return `<span class="pill pill-${state}">${icon[ic]}<span>${esc(word)}</span>${word.toLowerCase() === sr.toLowerCase() ? '' : `<span class="visually-hidden"> (${sr})</span>`}</span>`;
}

export const kind = (k, label) => `<span class="kind kind-${k}"><span class="kind-dot" aria-hidden="true"></span>${esc(label)}</span>`;

export function button(out, to, label, { primary = false, external = false } = {}) {
  return `<a class="btn${primary ? ' btn-primary' : ''}" href="${esc(rel(out, to))}"${external ? ' rel="external"' : ''}>${esc(label)}${external ? icon.external : ''}</a>`;
}

export const a = (out, to, label) => `<a href="${esc(rel(out, to))}"${/^https?:/.test(to) ? ' rel="external"' : ''}>${label}</a>`;

export function table(caption, head, rows, { captionHidden = false } = {}) {
  return `<div class="table-scroll" tabindex="0" role="region" aria-label="${esc(caption)}"><table>
<caption${captionHidden ? ' class="visually-hidden"' : ''}>${esc(caption)}</caption>
<thead><tr>${head.map((h, i) => `<th scope="col"${i === 0 ? ' class="col-name"' : ''}>${h}</th>`).join('')}</tr></thead>
<tbody>${rows.map((r) => `<tr>${r.map((c, i) => (i === 0 ? `<th scope="row">${c}</th>` : `<td>${c}</td>`)).join('')}</tr>`).join('\n')}</tbody>
</table></div>`;
}

export const pageHead = (title, lead, extra = '') =>
  `<div class="frame page-head"><h1>${title}</h1>${lead ? `<p class="lead">${lead}</p>` : ''}${extra}</div>`;
