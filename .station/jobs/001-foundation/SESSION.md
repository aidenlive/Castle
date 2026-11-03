# 001 · Foundation

Status: DONE · 2026-11-03

## Objective

Turn the Universal Cast brief into a repository: research, specification, architecture, protocol contract, design system, and first implementations of every platform, all verified as far as the development environment allows.

## Completed

- Research: protocols, competitors, feasibility with eight risks.
- Specification, architecture, ten ADRs.
- CRP v1: spec, JSON Schema, fixtures, signing vectors; additive `bootId` and unsigned-receiver rules after review.
- `packages/sim`: reference receiver and 37-check conformance runner.
- Design tokens with generators for CSS, Kotlin, Swift, BrightScript.
- Roku channel; Android app (`:core` + `:app`); iOS app (`CastleKit` + app + share extension); website and docs site.
- Makefile, CI workflows (core, Android, iOS), Station root files.

## Active

None.

## Blockers

None for this job. Platform SDK builds were impossible in the environment (Maven, Google Maven, Gradle and Swift downloads blocked); they move to CI.

## Decisions

ADRs 0001–0010 in `docs/decisions/`.

## Files changed

Whole repository (initial commit series on branch `foundation`, merged to `main`).

## Verification

See [STATUS](../../STATUS.md#what-passes). `make validate` green.

## Next actions

1. Let CI run on GitHub; fix Android `:app` and iOS compile errors.
2. Side-load the Roku channel; run `make e2e HOST=<roku>` on two models.
3. Decide the three CRP open items before v1 freezes.
