// Inline icons: 24px grid, 1.75 stroke, currentColor. Decorative unless the caller labels the control.
const svg = (body, extra = '') =>
  `<svg class="icon" viewBox="0 0 24 24" width="20" height="20" aria-hidden="true" focusable="false" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"${extra}>${body}</svg>`;

export const icon = {
  search: svg('<circle cx="11" cy="11" r="6.5"/><path d="m20 20-4.4-4.4"/>'),
  theme: svg('<circle cx="12" cy="12" r="8"/><path d="M12 4a8 8 0 0 1 0 16Z" fill="currentColor"/>'),
  menu: svg('<path d="M4 7h16M4 12h16M4 17h16"/>'),
  up: svg('<path d="M12 19V5M6 11l6-6 6 6"/>'),
  close: svg('<path d="M6 6l12 12M18 6 6 18"/>'),
  prev: svg('<path d="M15 6l-6 6 6 6"/>'),
  next: svg('<path d="M9 6l6 6-6 6"/>'),
  external: svg('<path d="M14 5h5v5M19 5l-8 8M18 14v4a1 1 0 0 1-1 1H6a1 1 0 0 1-1-1V7a1 1 0 0 1 1-1h4"/>'),
  yes: svg('<path d="M5 12.5l4.5 4.5L19 7.5"/>'),
  no: svg('<path d="M7 7l10 10M17 7 7 17"/>'),
  partial: svg('<path d="M6 12h12"/>'),
  info: svg('<circle cx="12" cy="12" r="8"/><path d="M12 11v5M12 8h.01"/>'),
};

// The Castle mark (packages/design/brand): a castle-wall screen with a cast signal cut out. One path, currentColor.
export const markPath = 'M3 5h6v4h4V5h6v4h4V5h6v20a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2zM7.8 21.5a1.7 1.7 0 1 0 3.4 0a1.7 1.7 0 1 0-3.4 0zM9.5 15.35A6.15 6.15 0 0 1 15.65 21.5A1.15 1.15 0 0 1 13.35 21.5A3.85 3.85 0 0 0 9.5 17.65A1.15 1.15 0 0 1 9.5 15.35zM9.5 10.35A11.15 11.15 0 0 1 20.65 21.5A1.15 1.15 0 0 1 18.35 21.5A8.85 8.85 0 0 0 9.5 12.65A1.15 1.15 0 0 1 9.5 10.35z';
export const markPaths = `<path fill="currentColor" fill-rule="evenodd" d="${markPath}"/>`;

export const mark = (cls = 'mark') =>
  `<svg class="${cls}" viewBox="0 0 32 32" width="24" height="24" aria-hidden="true" focusable="false">${markPaths}</svg>`;
