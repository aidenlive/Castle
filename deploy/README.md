# Deploy

Castle has no servers ([ADR 0003](../docs/decisions/0003-local-first-no-backend.md)). The only deployable surface is the static website in `public/`.

| What | How |
|---|---|
| Website | Any static host. `make site`, then publish `public/` as the site root. Every link is relative, so a subpath works too |
| Android | Google Play, from a signed AAB built in CI (see [release](../docs/guides/release.md)) |
| iOS | App Store Connect, from an Xcode archive |
| Roku | Roku Channel Store, from `make roku` signed with the developer key |

`static.json` below is the host-neutral description of the site: root folder, clean-URL rule, and headers.
