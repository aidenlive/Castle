# Local development

## Requirements

| For | Needs |
|---|---|
| Contracts, sim, tokens, site, Roku validation | Node 20+ |
| Android | JDK 21, Android Studio (or the Android SDK command-line tools) |
| iOS | macOS with Xcode 16+, [XcodeGen](https://github.com/yonaskolb/XcodeGen) |
| Roku device testing | A Roku in developer mode on the same network |

## First run

```sh
make setup      # npm ci in every Node package
make validate   # tokens, contracts, sim, site check, Roku validation
make sim        # reference receiver on :47630, PIN printed when a phone pairs
```

Then build a sender against the sim: the Android emulator reaches the host as `10.0.2.2`; the iOS Simulator shares the Mac's network, so use the Mac's LAN address.

## Everyday commands

| Command | Does |
|---|---|
| `make tokens` | Regenerates platform token files after editing `packages/design/tokens.json` |
| `make test` | Contract, sim, Roku unit tests, Android core tests (when a Kotlin compiler is available) |
| `make site` | Rebuilds `public/` from `docs/` |
| `make site-serve` | Serves `public/` on http://localhost:8080 |
| `make roku` | Packages the Roku channel to `apps/roku/out/` |
| `make android` | `./gradlew assembleDebug` in `apps/android` |
| `make ios` | `xcodegen generate` and an unsigned simulator build |

## Changing the protocol

1. Edit `packages/contracts/schema/crp-v1.schema.json` and add fixtures to `packages/contracts/fixtures/messages.json`.
2. Update [CRP v1](../protocol/crp-v1.md) so it explains the change.
3. Update `packages/sim` and its conformance runner.
4. Update each platform until its fixture tests pass.

Within v1 only additive changes are allowed ([versioning](../protocol/crp-v1.md#versioning)).
