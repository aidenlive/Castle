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

// The Castle mark: a rounded-square screen with a beacon and one signal arc. One colour, currentColor.
export const markPaths =
  '<rect x="3" y="4.5" width="18" height="15" rx="4" fill="none" stroke="currentColor" stroke-width="2"/>' +
  '<circle cx="12" cy="14.5" r="1.75" fill="currentColor"/>' +
  '<path d="M8.25 12.25a5.25 5.25 0 0 1 7.5 0" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>';

export const mark = (cls = 'mark') =>
  `<svg class="${cls}" viewBox="0 0 24 24" width="24" height="24" aria-hidden="true" focusable="false">${markPaths}</svg>`;
