// public/support/index.html: the help hub. Answers live in docs/support/.
import { sectionHead, button, a, pageHead } from '../lib/parts.mjs';
import { rel } from '../lib/util.mjs';

export default function support({ P, site, esc, docPath, docs }) {
  const out = P.support;
  const card = (src, label) => {
    const d = docs.find((x) => x.src === src);
    return `<li><a class="card list-card" href="${esc(rel(out, d.out))}"><span class="list-card-title">${esc(label || d.title)}</span><span class="list-card-text">${esc(d.description)}</span></a></li>`;
  };
  const main = `${pageHead('Support', 'Set Castle up, fix a TV that will not show or a video that will not play, or ask a question. Castle has no help desk; questions and bug reports go to GitHub, where the people who build it read them.')}
<section class="frame section-tight" aria-labelledby="help">
  ${sectionHead(1, 'Find an answer', 'help')}
  <ul class="grid grid-2 plain">
    ${card('docs/support/setup.md', 'Set up Castle')}
    ${card('docs/support/troubleshooting.md')}
    ${card('docs/support/faq.md', 'Frequently asked questions')}
    ${card('docs/support/compatibility.md')}
  </ul>
</section>
<section class="frame section-tight" aria-labelledby="contact">
  ${sectionHead(2, 'Report a problem', 'contact')}
  <div class="split">
    <div class="prose">
      <p>Open an issue on GitHub. You need a free GitHub account; Castle itself never asks for one. Include:</p>
      <ul>
        <li>Your phone model and its Android or iOS version.</li>
        <li>The TV model and what it is: Roku, Chromecast or Google TV, Apple TV, or another TV.</li>
        <li>What you did, what you expected, and the exact message Castle showed.</li>
        <li>The Castle version, shown on the Roku channel’s settings screen.</li>
      </ul>
      <div class="actions">${button(out, site.newIssue, 'Report', { primary: true, external: true })}${button(out, site.issues, 'Issues', { external: true })}</div>
    </div>
    <div class="card fact">
      <h3>Security problems</h3>
      <p>Do not open a public issue for a vulnerability. ${a(out, docPath('SECURITY.md'), 'The security policy')} says how to report one privately.</p>
    </div>
  </div>
</section>`;
  return { out, title: 'Support', description: 'Castle help: setup, troubleshooting, FAQ, compatibility, and how to report a problem on GitHub.', section: 'support', main };
}
