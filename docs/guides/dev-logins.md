# Development defaults

Every default value a developer meets in Castle, where it is set, and whether it changes for production. Castle has no accounts, servers or API keys, so this list is short. `tools/logins/check.mjs` fails `make validate` when a default in the code is missing here.

| Default | Value | Set in | Production |
|---|---|---|---|
| CRP receiver port | `47630` | `docs/protocol/crp-v1.md`, receivers | Same |
| Local media server port | `47631` (next free if taken) | Android and iOS `MediaServer` | Same |
| Simulator PIN | Random; fixed with `--pin` | `packages/sim/bin/castle-sim.mjs` | Not shipped |
| Google Cast application ID | `CC1AD845` (Default Media Receiver) | `CASTLE_CAST_APP_ID` build setting | Replaced by a Styled Media Receiver ID in v1.1 |
| Roku channel ID for ECP launch | `dev` (side-loaded build) | Sender build setting `CASTLE_ROKU_CHANNEL_ID` | The store channel ID after publication |
| Roku developer web installer | `http://<roku-ip>`, user `rokudev`, password chosen when enabling developer mode | The Roku device | Not used |
| Android application ID | `com.aidenlive.castle` | `apps/android/app/build.gradle.kts` | Confirm before store submission ([ADR 0001](../decisions/0001-product-name.md)) |
| iOS bundle ID | `com.aidenlive.castle` | `apps/ios/project.yml` | Confirm before store submission |
| iOS app group | `group.com.aidenlive.castle` | `apps/ios/project.yml` | Same |

There are no seeded accounts, passwords, tokens or secrets: pairing secrets are generated on the devices at pairing time and never leave them.
