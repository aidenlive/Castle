// Original flat, geometric artwork. Shapes only, theme-aware through token classes in site.css
// (.a-*): paper surfaces, ink outlines, one accent; receiver categories only where kinds are shown.

const arc = (cx, cy, r, deg) => {
  const t = (deg * Math.PI) / 180;
  const x = (cx + r * Math.cos(t)).toFixed(1), y1 = (cy - r * Math.sin(t)).toFixed(1), y2 = (cy + r * Math.sin(t)).toFixed(1);
  return `M${x} ${y1}A${r} ${r} 0 0 1 ${x} ${y2}`;
};

const phone = (x, y, w, h, r = 12) =>
  `<rect class="a-body" x="${x}" y="${y}" width="${w}" height="${h}" rx="${r}"/><rect class="a-screen" x="${x + 6}" y="${y + 10}" width="${w - 12}" height="${h - 20}" rx="${Math.max(3, r - 6)}"/>`;

const tv = (x, y, w, h, stand = true) =>
  `<rect class="a-body" x="${x}" y="${y}" width="${w}" height="${h}" rx="8"/><rect class="a-screen" x="${x + 7}" y="${y + 7}" width="${w - 14}" height="${h - 14}" rx="4"/>` +
  (stand ? `<rect class="a-ink" x="${x + w / 2 - 12}" y="${y + h}" width="24" height="6"/><rect class="a-ink" x="${x + w / 2 - 26}" y="${y + h + 6}" width="52" height="4" rx="2"/>` : '');

export function artDiscover() {
  return `<svg class="art" viewBox="0 0 240 150" role="img" aria-labelledby="art-discover-t"><title id="art-discover-t">A phone sends out signal arcs and two TVs answer.</title>
${phone(24, 25, 60, 100)}
<path class="a-accent-line" d="${arc(92, 75, 20, 48)}"/><path class="a-accent-line" d="${arc(92, 75, 36, 48)}"/><path class="a-faint-line" d="${arc(92, 75, 52, 48)}"/>
${tv(152, 22, 68, 42, false)}${tv(152, 86, 68, 42, false)}
<circle class="a-accent" cx="186" cy="43" r="6"/><rect class="a-faint" x="171" y="104" width="30" height="6" rx="3"/>
</svg>`;
}

export function artConnect() {
  const cells = [0, 1, 2, 3].map((i) => `<rect class="${i < 3 ? 'a-accent' : 'a-cell'}" x="${33 + i * 11}" y="68" width="8" height="12" rx="2"/>`).join('');
  return `<svg class="art" viewBox="0 0 240 150" role="img" aria-labelledby="art-connect-t"><title id="art-connect-t">A TV shows a four-digit PIN; the phone fills four matching boxes.</title>
${phone(24, 25, 60, 100)}${cells}
<path class="a-dash" d="M90 75C104 75 106 62 118 62"/>
${tv(122, 28, 98, 66)}
<text class="a-pin" x="171" y="68" text-anchor="middle">4 7 2 9</text>
</svg>`;
}

export function artPlay() {
  return `<svg class="art" viewBox="0 0 240 150" role="img" aria-labelledby="art-play-t"><title id="art-play-t">A TV plays a video with a progress bar; the phone shows the same position.</title>
${tv(74, 16, 146, 92)}
<path class="a-accent" d="M139 44L161 58L139 72Z"/>
<rect class="a-faint" x="92" y="86" width="110" height="4" rx="2"/><rect class="a-accent" x="92" y="86" width="44" height="4" rx="2"/><circle class="a-accent" cx="136" cy="88" r="5"/>
${phone(20, 58, 44, 78, 10)}
<rect class="a-ink" x="34" y="88" width="5" height="14" rx="1.5"/><rect class="a-ink" x="45" y="88" width="5" height="14" rx="1.5"/>
<rect class="a-faint" x="30" y="114" width="24" height="3" rx="1.5"/><rect class="a-accent" x="30" y="114" width="10" height="3" rx="1.5"/>
</svg>`;
}

// Hero: one phone, four receiver kinds in their category colours, one active connection.
export function artHero() {
  const kinds = ['roku', 'cast', 'airplay', 'dlna'];
  const rows = kinds
    .map((k, i) => {
      const y = 134 + i * 50;
      return `<rect class="a-row" x="62" y="${y}" width="108" height="40" rx="10"/><circle class="a-${k}-dot" cx="81" cy="${y + 20}" r="8"/><rect class="a-faint" x="96" y="${y + 13}" width="56" height="6" rx="3"/><rect class="a-faint" x="96" y="${y + 23}" width="34" height="5" rx="2.5"/>`;
    })
    .join('');
  const glyph = {
    roku: (cx, cy) => `<rect class="a-roku-ink" x="${cx - 16}" y="${cy - 10}" width="32" height="20" rx="5"/>`,
    cast: (cx, cy) => `<path class="a-cast-line" d="${arc(cx - 14, cy, 10, 55)}"/><path class="a-cast-line" d="${arc(cx - 14, cy, 20, 55)}"/><circle class="a-cast-ink" cx="${cx - 14}" cy="${cy}" r="3.5"/>`,
    airplay: (cx, cy) => `<path class="a-airplay-line" d="M${cx - 16} ${cy + 4}V${cy - 12}H${cx + 16}V${cy + 4}"/><path class="a-airplay-ink" d="M${cx} ${cy - 2}L${cx + 11} ${cy + 13}H${cx - 11}Z"/>`,
    dlna: (cx, cy) => `<rect class="a-dlna-ink" x="${cx - 16}" y="${cy - 11}" width="32" height="5" rx="2.5"/><rect class="a-dlna-ink" x="${cx - 16}" y="${cy - 2}" width="24" height="5" rx="2.5"/><rect class="a-dlna-ink" x="${cx - 16}" y="${cy + 7}" width="14" height="5" rx="2.5"/>`,
  };
  const tvs = kinds
    .map((k, i) => {
      const y = 36 + i * 94;
      return `<rect class="a-${k}-tv" x="318" y="${y}" width="172" height="72" rx="12"/>${glyph[k](404, y + 36)}`;
    })
    .join('');
  const links = kinds
    .map((k, i) => {
      const y1 = 154 + i * 50, y2 = 72 + i * 94;
      return `<path class="${i === 0 ? 'a-link-active' : 'a-dash'}" d="M178 ${y1}C248 ${y1} 248 ${y2} 312 ${y2}"/>`;
    })
    .join('');
  return `<svg class="art art-hero" viewBox="0 0 520 420" role="img" aria-labelledby="art-hero-t"><title id="art-hero-t">One phone lists four kinds of TV: Roku, Google Cast, AirPlay and DLNA. One connection is active.</title>
<rect class="a-body" x="44" y="70" width="144" height="300" rx="28"/><rect class="a-screen" x="54" y="92" width="124" height="256" rx="16"/><rect class="a-ink" x="96" y="80" width="40" height="5" rx="2.5"/>
<rect class="a-faint" x="64" y="108" width="62" height="8" rx="4"/>
${rows}${links}${tvs}
</svg>`;
}
