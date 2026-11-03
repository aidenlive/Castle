# Security

## Reporting a vulnerability

Open a [private security advisory](https://github.com/aidenlive/Castle/security/advisories/new) on GitHub. Do not open a public issue for a vulnerability.

Include the affected component (Android app, iOS app, Roku channel, CRP, website), the version, steps to reproduce, and the impact you see. Expect an acknowledgement within 3 working days.

## Scope

| In scope | Notes |
|---|---|
| CRP pairing and request signing | Threat model in [CRP v1 #4](docs/protocol/crp-v1.md#4-request-signing); a passive observer of the pairing exchange is a known, accepted limit |
| The local media server on Android and iOS | Path tokens, interface binding, range handling |
| The Roku channel's CRP server | Parsing, limits, registry storage |
| Secret storage on each platform | Keystore, Keychain, Roku registry |

Out of scope: vulnerabilities in receivers Castle does not ship (Chromecast firmware, TV DLNA stacks), and attacks that need physical access to an unlocked device.
