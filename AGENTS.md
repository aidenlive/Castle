# AGENTS.md

For an AI agent working in this repository: what to read, what to run, and what never to do.

## Read

1. [docs/README.md](docs/README.md) — the map.
2. [docs/protocol/crp-v1.md](docs/protocol/crp-v1.md) and [packages/contracts](packages/contracts/) — the contract every platform implements. The JSON Schema wins over prose.
3. [docs/architecture.md](docs/architecture.md) — the six sender modules and their names; use the same names on every platform.
4. [.station/STATUS.md](.station/STATUS.md) — what is verified, what is open, who owns it.
5. The guide for the platform you touch: [Android](docs/guides/android.md), [iOS](docs/guides/ios.md), [Roku](docs/guides/roku.md).

## Run

| Before | Command |
|---|---|
| Starting | `make setup` |
| Committing | `make validate` |
| Changing tokens | `make tokens`, then commit the generated files |
| Changing docs | `make site`, then commit `public/` and `index.html` |
| Testing a receiver | `make e2e HOST=<ip>` |

## Never

- Never change CRP behaviour without changing `packages/contracts` first (schema and fixtures), then `docs/protocol/crp-v1.md`, then `packages/sim`. Within v1, changes are additive only.
- Never edit generated files: `public/design/tokens.css`, `CastleTokens.kt`, `CastleTokens.swift`, `apps/roku/source/generated/tokens.brs`, `public/docs/**`, `public/llm.txt`, `index.html`. Edit the source and regenerate.
- Never write a raw colour, size or font in a component; use the tokens.
- Never add a backend, analytics, accounts or remote config without a decision record ([ADR 0003](docs/decisions/0003-local-first-no-backend.md)).
- Never send Roku keypresses over ECP ([ADR 0006](docs/decisions/0006-roku-ecp-launch-only.md)), implement an Android AirPlay sender ([ADR 0004](docs/decisions/0004-airplay-ios-only.md)), or circumvent DRM.
- Never put the multicast entitlement in the default iOS entitlements; it breaks signing until Apple grants it.
- Never claim a build, test or device behaviour works unless you ran it. Record what you could not verify in `.station/STATUS.md`.
- Never commit signing keys, store credentials, or a real pairing secret.
