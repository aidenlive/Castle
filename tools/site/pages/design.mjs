// public/design/index.html: the design kit, rendered from packages/design/tokens.json
// (the values public/design/tokens.css is generated from). Swatches show literal token values so
// both themes are visible at once; type, space and radius samples use the live CSS variables.
import { sectionHead, a, button, pageHead, table } from '../lib/parts.mjs';

const GROUPS = [
  ['Primary', /^(primary|on-primary)/],
  ['Surfaces', /^(background|surface|inverse-surface)/],
  ['Text', /^(text|inverse-text)/],
  ['Borders', /^border/],
  ['Status', /^(error|on-error|success|warning|info)/],
  ['Receiver categories', /^cat-/],
  ['Scrims', /^(scrim|overlay)/],
];

export default function design({ P, esc, docPath, tokens }) {
  const out = P.design;
  const { json, hex, ratio, hexOf } = tokens;
  const keys = Object.keys(json.color.light);
  const grouped = GROUPS.map(([name, re]) => [name, keys.filter((k) => re.test(k) && GROUPS.find(([, r]) => r.test(k))[0] === name)]);
  const textRoles = { text: 'surface', 'text-secondary': 'surface', 'text-muted': 'surface', 'primary-text': 'surface', primary: 'background', 'on-primary': 'primary', 'border-strong': 'surface', 'success-text': 'success-surface', 'warning-text': 'warning-surface', 'error-text': 'error-surface', 'info-text': 'info-surface', 'on-error': 'error', 'cat-roku': 'cat-roku-surface', 'cat-cast': 'cat-cast-surface', 'cat-airplay': 'cat-airplay-surface', 'cat-dlna': 'cat-dlna-surface' };

  const panel = (theme) => {
    const c = json.color[theme];
    const groups = grouped
      .map(([name, ks]) => `<h4 class="swatch-group">${name}</h4><ul class="swatches">${ks
        .map((k) => {
          const bg = textRoles[k];
          const cr = bg ? `<span class="swatch-ratio">${ratio(theme, k, bg).toFixed(1)}:1 on ${bg}</span>` : '';
          return `<li class="swatch"><span class="swatch-chip" style="background:${c[k]}"></span><span class="swatch-text"><code class="swatch-name">--color-${k}</code><span class="swatch-value">${esc(c[k])} · ${hex[theme][k]}</span>${cr}</span></li>`;
        })
        .join('')}</ul>`)
      .join('');
    return `<section class="theme-panel" aria-labelledby="t-${theme}" style="background:${c.background};color:${c.text};border-color:${c.border};--panel-muted:${c['text-secondary']};--panel-chip-line:${c['border-strong']}">
  <h3 id="t-${theme}">${theme === 'light' ? 'Light' : 'Dark'}</h3>${groups}</section>`;
  };

  const typeRows = Object.entries(json.type)
    .map(([k, t]) => {
      const mono = k.startsWith('mono');
      const sample = k.startsWith('headline') ? 'Living Room is ready' : k.startsWith('label') ? 'Pair this TV' : k.startsWith('caption') ? 'NEARBY · 3 TVS' : mono ? 'GET /crp/v1/status?since=42' : 'Castle checks each item against what the TV can decode.';
      return `<li class="type-row"><span class="type-meta"><code>--type-${k}</code><span>${t.size}/${Math.round(t.size * t.lineHeight)} · ${t.weight}${t.tracking ? ` · ${t.tracking}em` : ''}</span></span><span class="type-sample" style="font-size:var(--type-${k}-size);font-weight:var(--type-${k}-weight);line-height:var(--type-${k}-line);letter-spacing:var(--type-${k}-tracking)${mono ? ';font-family:var(--font-mono)' : ''}">${sample}</span></li>`;
    })
    .join('');
  const space = Object.entries(json.space).map(([k, v]) => `<li class="space-row"><code>--spacing-${k}</code><span class="space-bar" style="width:var(--spacing-${k})"></span><span class="space-value">${v}px</span></li>`).join('');
  const radius = Object.entries(json.radius).map(([k, v]) => `<li class="radius-item"><span class="radius-box" style="border-radius:var(--rounded-${k})"></span><code>--rounded-${k}</code><span class="space-value">${v === 9999 ? 'full' : `${v}px`}</span></li>`).join('');
  const palette = Object.entries(json.palette).map(([fam, shades]) => `<div class="palette-row"><span class="palette-name">${fam}</span>${Object.entries(shades).map(([k, v]) => `<span class="palette-chip" style="background:${v}" title="--${fam}-${k}: ${esc(v)}"><span class="palette-step">${k}</span></span>`).join('')}</div>`).join('');
  const primaries = Object.entries(json.primarySets).map(([fam, s]) => `<li class="primary-item"><span class="primary-chip" style="background:${s.light.primary};color:${s.light['on-primary']}">Cast</span><span class="primary-chip" style="background:${s.dark.primary};color:${s.dark['on-primary']}">Cast</span><code>${fam}</code><span class="space-value">${hexOf(s.light.primary)} · ${hexOf(s.dark.primary)}</span></li>`).join('');
  const sizeRows = [...Object.entries(json.size).map(([k, v]) => [`<code>--size-${k}</code>`, `${v}px`]), ...Object.entries(json.motion).map(([k, v]) => [`<code>--motion-${k}</code>`, `${v}ms`])];

  const main = `${pageHead('Design kit', `Castle’s tokens: the Color Standard palette and semantic roles on Neue 2.0.0’s type, space and shape, generated for the web, Android, iOS and Roku from one file. This page is built from that file, so it always matches the site. Why: ${a(out, docPath('docs/decisions/0012-color-system.md'), 'ADR 0012')}.`, `<div class="actions">${button(out, P.tokens, 'Tokens')}</div>`)}
<section class="frame section-tight" aria-labelledby="colour">
  ${sectionHead(1, 'Colour', 'colour', 'Semantic roles, shown with the default primary. Neutrals carry the interface; colour marks the primary action, status and receiver kind. Ratios are WCAG contrast against the surface each role is used on.')}
  <div class="grid grid-2 theme-panels">${panel('light')}${panel('dark')}</div>
</section>
<section class="frame section-tight" aria-labelledby="palette">
  ${sectionHead(2, 'Palette', 'palette', 'OKLCH only. Neutral runs from pure white (0) to pure black (950); fifteen families share the same eleven steps, 500 being each family’s canonical colour. Components never use these directly: they use the semantic roles above.')}
  <div class="palette-scroll" tabindex="0" role="region" aria-label="Palette">${palette}</div>
</section>
<section class="frame section-tight" aria-labelledby="primaries">
  ${sectionHead(3, 'Primary choices', 'primaries', `One primary per product: ${esc(json.primary.default)} by default. A person can choose any family below; each is stepped to a shade that passes contrast in both themes, and text on it is black or white, whichever reads better.`)}
  <ul class="primary-list plain">${primaries}</ul>
</section>
<section class="frame section-tight" aria-labelledby="type">
  ${sectionHead(4, 'Type roles', 'type', `${esc(json.fonts.sans)} at 400 and 500 for reading and interface text; ${esc(json.fonts.mono)} for machine text: addresses, code, protocol names. Size/line height in pixels.`)}
  <ul class="type-list plain">${typeRows}</ul>
</section>
<section class="frame section-tight" aria-labelledby="space">
  ${sectionHead(5, 'Space', 'space', 'A 4px base. Gutters are 16, 24 and 32px at narrow, medium and wide frames; the frame stops at 1280px.')}
  <ul class="space-list plain">${space}</ul>
</section>
<section class="frame section-tight" aria-labelledby="radius">
  ${sectionHead(6, 'Radius', 'radius', 'Controls and navigation islands are fully round; cards use md.')}
  <ul class="radius-list plain">${radius}</ul>
</section>
<section class="frame section-tight" aria-labelledby="sizes">
  ${sectionHead(7, 'Sizes and motion', 'sizes', 'Every hit area is at least 44px. Motion is off when the system asks for reduced motion.')}
  ${table('Size and motion tokens', ['Token', 'Value'], sizeRows)}
</section>`;
  return { out, title: 'Design kit', description: 'Castle design tokens: colour roles in light and dark with contrast ratios, type roles, space, radius, sizes and motion.', section: 'developers', main };
}
