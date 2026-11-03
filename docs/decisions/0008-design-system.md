# 0008. Castle's design system is Neue 2.0.0 with a Castle brand override

Status: Accepted · 2026-11-03

## Context

The project's design reference is Neue 2.0.0. Castle needs one brand across a website, two mobile platforms that each have their own conventions (Material 3, Apple HIG), and a 10-foot TV interface.

## Decision

- `packages/design/tokens.json` is the source. It takes Neue's roles, type scale, spacing, radius and motion, and adds Castle's overrides: one brand hue for `primary` (answering Neue's open question 1), and a TV type scale.
- `tools/tokens.mjs` generates `public/design/tokens.css`, `CastleTokens.kt`, `CastleTokens.swift` and `tokens.brs`, each with a do-not-edit header and a `--check` drift test in CI.
- Each platform maps tokens onto its native components (Material 3 color scheme on Android, SwiftUI `Color` assets and Dynamic Type on iOS, SceneGraph fonts and colours on Roku) rather than recreating web components.

## Consequences

- One palette, one type rhythm, one voice everywhere; native controls on each platform.
- Neue's web-only rules (frame, navigation islands) apply to the website only.
