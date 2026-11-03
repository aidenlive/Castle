# 0002. One monorepo, native code per platform, one contract package

Status: Accepted · 2026-11-03

## Context

Four deployables (Android, iOS, Roku, the website) must share behaviour without sharing a runtime. Kotlin Multiplatform or a cross-platform UI layer would put a non-native layer between Castle and each OS, against the native-first brief.

## Decision

- Station monorepo shape: `apps/android`, `apps/ios`, `apps/roku`, `public/` (the website), `packages/`.
- Shared behaviour is a **contract**, not shared code: [`packages/contracts`](../../packages/contracts/) holds the CRP JSON Schema, message fixtures and signing vectors. Every platform's tests run against those fixtures, so a behavioural change is a fixture change that every platform must pass.
- Shared design is generated: [`packages/design`](../../packages/design/) holds `tokens.json`, and `tools/tokens.mjs` writes CSS, Kotlin, Swift and BrightScript from it.
- [`packages/sim`](../../packages/sim/) is a reference CRP receiver and a conformance runner, used in development and in hardware testing.

## Consequences

- Each platform is built and released on its own toolchain (Gradle, Xcode, the Roku packager).
- Protocol logic is implemented three times (Kotlin, Swift, BrightScript). The fixtures are what keep the three honest.
