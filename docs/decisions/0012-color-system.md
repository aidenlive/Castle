# 0012. Colour follows the Color Standard, with a primary each person can choose

Status: Accepted · 2026-11-04 · Supersedes the colour part of [ADR 0008](0008-design-system.md)

## Context

The first tokens took Neue's colour roles and gave Castle a cobalt primary. The owner wants no dark blue, neutral grounds, a full palette in the Color Standard's shape, pink as the brand colour, and people able to choose their own primary in the apps.

## Decision

- **Palette.** OKLCH only. `neutral` 0–950 (0 pure white, 950 pure black, chroma 0: no blue cast) and fifteen families (blue, sky, cyan, teal, emerald, green, lime, yellow, amber, orange, red, pink, purple, violet, indigo) on the same eleven steps 50–950, 500 canonical. Values are Tailwind CSS v4's palette (MIT, Tailwind Labs), which already has this shape.
- **Semantic roles**, identical names in both themes: `background`, `surface`, `surface-2`, `surface-3`, `border`, `border-strong`, `text`, `text-secondary`, `text-muted`, `text-disabled`, `inverse-*`, `primary`, `primary-hover`, `primary-active`, `primary-text`, `primary-soft`, `on-primary`, and status `success` (green-500), `warning` (amber-500), `error` (red-500), `info` (blue-500) with `-text` and `-surface` pairs. Light grounds are neutral-50 and white; dark grounds are neutral-950 and 900.
- **Primary.** Pink by default. Any of the fifteen families can be chosen. The generator starts each family at 500 (light) or 400 (dark) and steps it until it clears 3:1 as a fill, picks a text shade that clears 4.5:1, and puts black or white text on it, whichever reads better. `make validate` fails if any option fails.
- **Receiver categories** use families as meaning, not decoration: Roku violet, Google Cast teal, AirPlay sky, DLNA orange.
- **Platforms.** `CastleColorScheme.withPrimary(...)` (Kotlin, Swift), `data-primary="<family>"` on the web, `CastleTokens().primaries` on Roku. The phone stores the person's choice; a paired TV may follow it.
- **Compatibility.** Neue's role names (`on-surface`, `outline`, `focus`…) remain as aliases of the semantic roles until the apps move to the new names.

## Consequences

- Every surface is neutral; colour appears only as the primary, status, receiver kind and content artwork.
- Bright families (yellow, lime, amber…) render a shade or two darker in the light theme than their 500 swatch; that is the price of contrast.
