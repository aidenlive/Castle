# Castle brand assets

| File | Use |
|---|---|
| `mark.svg` | The mark: a castle-wall screen (three merlons) with a cast signal. Body `currentColor`, signal cut in black |
| `mark-knockout.svg` | The same with the signal cut out (transparent), for any background |
| `app-icon.svg`, `app-icon-1024.png` | Store and home-screen icon: pink-400 mark on pure black, 62.5% of the canvas |

Geometry, 32 × 32 grid (copy it exactly into Android vectors, SwiftUI shapes or Roku images):

```
body   M3 5h6v4h4V5h6v4h4V5h6v20a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z
signal dot  circle cx=9.5 cy=21.5 r=1.7
signal arcs M9.5 16.5a5 5 0 0 1 5 5  M9.5 11.5a10 10 0 0 1 10 10   stroke 2.3, round caps
```

Colours come from tokens: the mark is `primary`; on the icon, `pink-400` on `neutral-950`. With a person's chosen primary, the in-app mark follows it; the store icon stays pink.

Android adaptive icon: background `neutral-950`; foreground the mark at 66 dp wide inside the 108 dp canvas (safe zone); monochrome layer = `mark-knockout`.
