# FAQ

Short answers about what Castle does, what it does not do, and why.

## Can I download Castle from a store?

Not yet. Castle 0.1.0 is in development and has no Google Play, App Store or Roku Channel Store release. You can build it from source today; see [setup](setup.md). Store releases are planned for 1.0 in the [roadmap](../../ROADMAP.md).

## Does Castle cost anything, or show ads?

Castle has no ads, no subscription and no in-app purchases in v1.

## Do I need an account?

No. There is no Castle account and no sign-in. Castle has no server to sign in to.

## Which TVs does it work with?

Roku (with the free Castle channel), Google Cast devices such as Chromecast and Google TV, AirPlay devices such as Apple TV (from iPhone and iPad), and many smart TVs that act as DLNA renderers. The [compatibility tables](compatibility.md) list what works from each phone.

## Why can't my Android phone use AirPlay?

Apple publishes no way for Android apps to send AirPlay. Apps that do it rely on reverse-engineering the protocol, and Castle does not ship that. On Android, an Apple TV is listed as not supported. Roku 4K devices also accept AirPlay, but Android phones reach them through the Castle channel instead.

## Does Castle mirror my screen?

No. Castle sends the photo, video or stream itself to the TV, which plays it at full quality while your phone stays free. Screen mirroring is a different product and is not planned for v1.

## Can I cast Netflix, Disney+ or other paid services?

No. Those services protect their video with DRM, and Castle does not play, unlock or relay protected media. Use the service's own app and its cast button.

## Can I cast a video from a web page?

Often. Share the page from your browser to Castle, or paste its link. Castle looks for a direct video file (`.mp4`, `.m3u8`, `.mpd`) or the page's declared video. It does not run the page's scripts or get around sign-in; when there is nothing it can play, it says so.

## Does it work away from home, or on mobile data?

No. The phone and the TV must be on the same home network. Casting from outside is not part of v1.

## Does Castle convert videos the TV can't play?

No. Castle checks each item against the TV first and tells you when it can't play, for example "This TV can't play HEVC 10-bit". It does not convert video.

## Why does the TV keep playing when I close the app?

Leaving Castle without pressing **Stop** leaves the TV playing. Web videos carry on by themselves. Videos from your phone need the phone: see [troubleshooting](troubleshooting.md#local-files-stop-when-the-phone-locks).

## Can two phones control the same TV?

Yes. A second phone sees what the TV is playing. On a Roku it must pair once before it can control playback.

## What about Fire TV, Samsung or LG TVs?

Castle has no native receiver for Fire TV, Samsung Tizen or LG webOS in v1. Many Samsung and LG TVs work as DLNA renderers, and many recent ones also support AirPlay from an iPhone.

## Is my data collected?

No. Castle collects nothing and has no server. The [privacy policy](privacy.md) lists what stays on your devices.

## Is Castle open source?

The source is public at [github.com/aidenlive/Castle](https://github.com/aidenlive/Castle). No licence has been chosen yet, so all rights are reserved for now; see the [terms](terms.md).

## How do I report a problem?

Open an issue at [github.com/aidenlive/Castle/issues](https://github.com/aidenlive/Castle/issues). For a security problem, follow the [security policy](../../SECURITY.md) instead of opening a public issue.
