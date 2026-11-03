// Small helpers shared by the site generator. No clock, no randomness.
import { posix } from 'node:path';

export const esc = (s) =>
  String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');

// Relative URL from one repo-relative output file to another repo-relative path.
// Keeps a #fragment. Every link the site writes goes through this, so the site opens from disk.
export function rel(fromFile, to) {
  if (/^[a-z]+:/i.test(to) || to.startsWith('#')) return to;
  const [path, hash] = to.split('#');
  let r = posix.relative(posix.dirname(fromFile), path);
  if (r === '') r = posix.basename(path);
  return hash !== undefined ? `${r}#${hash}` : r;
}

// GitHub-compatible heading slugs, so links written for GitHub keep working.
export function slugger() {
  const seen = new Map();
  return (text) => {
    let base = String(text)
      .toLowerCase()
      .trim()
      .replace(/<[^>]+>/g, '')
      .replace(/&[a-z]+;|&#\d+;/g, '')
      .replace(/[^\p{L}\p{N}\s_-]/gu, '')
      .replace(/\s/g, '-');
    const n = seen.get(base);
    seen.set(base, n === undefined ? 1 : n + 1);
    return n === undefined ? base : `${base}-${n}`;
  };
}

export const stripTags = (html) =>
  html.replace(/<[^>]+>/g, '').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/&amp;/g, '&');

// Plain text from a Markdown fragment (for descriptions and llm.txt).
export const mdText = (md) =>
  md
    .replace(/`([^`]*)`/g, '$1')
    .replace(/\*\*([^*]+)\*\*/g, '$1')
    .replace(/\*([^*]+)\*/g, '$1')
    .replace(/\[([^\]]+)\]\([^)]+\)/g, '$1')
    .replace(/\s+/g, ' ')
    .trim();

export function clip(s, max = 160) {
  if (s.length <= max) return s;
  const cut = s.slice(0, max);
  return cut.slice(0, cut.lastIndexOf(' ')).replace(/[,;:.\s]+$/, '') + '…';
}
