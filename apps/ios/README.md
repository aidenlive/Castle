# Castle for iPhone and iPad

The Castle sender for iOS and iPadOS 17+: find TVs on the Wi-Fi, pair, and play photos, videos, music and links on them over the Castle Receiver Protocol (the Castle Roku channel), Google Cast, AirPlay and DLNA.

```sh
cd apps/ios
(cd CastleKit && swift test)        # core: CRP codec + signing vectors, parsers, registry, queue, media server
brew install xcodegen && xcodegen generate
open Castle.xcodeproj               # scheme "Castle", iPhone or iPad
```

| Path | What |
|---|---|
| `CastleKit/` | Swift package, Foundation-only core: CRP models and client, signing, SSDP, Roku ECP, DLNA, registry, sweep, queue, compatibility, URL resolver and page reader, stream sniffer (ADR 0011), link library (recent links and favourites, ADR 0014), media server |
| `Castle/` | The SwiftUI app: discovery, AirPlay and Google Cast adapters, pairing, sessions, screens, Find video (in-app browser) |
| `CastleShare/` | "Cast with Castle" share extension (hands off through the app group) |
| `Shared/` | Code compiled into both the app and the extension |
| `project.yml` | XcodeGen spec; the `.xcodeproj` is generated, never committed |

Build switches: `CASTLE_MULTICAST=YES` (only once Apple grants the multicast entitlement), `CASTLE_CAST_APP_ID`, `CASTLE_ROKU_CHANNEL_ID`. Google Cast needs the Cast SDK, which is not on SwiftPM; without it Cast devices show as "Google Cast unavailable in this build".

Everything else, including the device test checklist and the entitlement request text: [docs/guides/ios.md](../../docs/guides/ios.md).
