# 0013. Three looks: Cinema by default, Signal and Gallery as choices

Status: Accepted · 2026-11-04

## Context

The first app screens were stock Material 3 and SwiftUI lists in Castle's colours. Three directions were designed ([`docs/design/looks/`](../design/looks/)); the owner wants all three, with Cinema as the default and the others offered as a personal choice, alongside the primary colour choice of [ADR 0012](0012-color-system.md).

## Decision

- A **look** is a complete presentation of the same screens and state: **Cinema** (default), **Signal**, **Gallery**. Looks share every ViewModel, model and string; they differ in layout and composition of the signature screens, and in theme and component styling elsewhere.
- **Signature screens** have one implementation per look: Home (choose a screen) and Now Playing on phones; the idle screen on Roku. Every other screen (pairing, sources, link chooser, Find video, settings, queue, empty and error states) is one implementation styled by the active look's tokens.
- **Settings › Appearance** holds Look (three cards with live previews) and Colour (the fifteen primary families). Both apply instantly, persist on the device, and are respected by widgets, notifications and Live Activities where those exist.
- **Theme per look:** Cinema and Signal are dark always; Gallery follows the system appearance.
- **Roku** has the same three looks in its own Settings; the default is Cinema. Syncing the look and colour from a paired phone is a later CRP addition.
- **Brand:** one mark and one icon everywhere ([`packages/design/brand`](../../packages/design/brand/)).

## Consequences

- Two signature screens are built three times per phone platform. The cost is contained because state and actions are shared.
- Screenshots, store listings and the website use Cinema.
