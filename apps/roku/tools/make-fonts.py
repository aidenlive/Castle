#!/usr/bin/env python3
"""Cuts the channel's static fonts from the Google Fonts variable sources.

Usage: python3 tools/make-fonts.py <DMSans[opsz,wght].ttf> <JetBrainsMono[wght].ttf>
Sources: github.com/google/fonts ofl/dmsans and ofl/jetbrainsmono (SIL OFL 1.1).
Needs fontTools (pip install fonttools). Writes fonts/*.ttf and prints the
code-point ranges CastleBrandFontCovers() in source/lib/appearance.brs must match.

Roku renders TrueType through FreeType without fallback, so text outside these
ranges (a TV or phone name in another script) is drawn with the system font.
"""
import os
import sys
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont
from fontTools import subset

APP = os.path.abspath(os.path.join(os.path.dirname(__file__), '..'))
OUT = os.path.join(APP, 'fonts')

# Latin, Latin-1, Latin Extended-A/B as far as the fonts go, punctuation, euro, arrows.
WANT = [(0x20, 0x7E), (0xA0, 0x24F), (0x2010, 0x2044), (0x20AC, 0x20AC), (0x2122, 0x2122), (0x2190, 0x2193)]

def cut(src, axes, name):
    f = TTFont(src)
    instantiateVariableFont(f, axes, inplace=True, updateFontNames=False)
    have = set(f.getBestCmap().keys())
    cps = [c for lo, hi in WANT for c in range(lo, hi + 1) if c in have]
    opts = subset.Options()
    opts.layout_features = ['kern', 'liga', 'calt', 'tnum', 'lnum']
    opts.name_IDs = ['*']
    opts.notdef_outline = True
    opts.hinting = False
    s = subset.Subsetter(opts)
    s.populate(unicodes=cps)
    s.subset(f)
    path = os.path.join(OUT, name)
    f.save(path)
    return path, sorted(cps)

def ranges(cps):
    out = []
    for c in cps:
        if out and c == out[-1][1] + 1:
            out[-1][1] = c
        else:
            out.append([c, c])
    return out

def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    os.makedirs(OUT, exist_ok=True)
    dm, jb = sys.argv[1], sys.argv[2]
    covered = None
    for src, axes, name in [
        (dm, {'opsz': 40, 'wght': 500}, 'DMSans-Display.ttf'),
        (dm, {'opsz': 24, 'wght': 500}, 'DMSans-Medium.ttf'),
        (dm, {'opsz': 24, 'wght': 400}, 'DMSans-Regular.ttf'),
        (jb, {'wght': 500}, 'JetBrainsMono-Medium.ttf'),
    ]:
        path, cps = cut(src, axes, name)
        print(f'fonts/{name}: {len(cps)} code points, {os.path.getsize(path)} bytes')
        covered = set(cps) if covered is None else covered & set(cps)
    print('common ranges:', ', '.join(f'[&h{lo:X}, &h{hi:X}]' for lo, hi in ranges(sorted(covered))))

if __name__ == '__main__':
    main()
