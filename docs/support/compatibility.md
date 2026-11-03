# Compatibility

Which TVs Castle reaches from which phone, what works on each, and the limits to know before you cast. The sources are the [product specification](../product/spec.md#receivers) and the [protocol analysis](../research/protocols.md). No device has completed the [hardware test matrix](../guides/hardware-testing.md) yet; this page describes what Castle 0.1.0 is built to do.

## Phones

| Phone | Minimum | Notes |
|---|---|---|
| Android phones and tablets | Android 8.0 | Android 17 and later ask for local network access |
| iPhone and iPad | iOS and iPadOS 17 | Asks for local network access on first use |

## Receivers by phone

| Receiver | Examples | From Android | From iPhone and iPad | Pairing |
|---|---|---|---|---|
| Roku with the Castle channel | Roku players and Roku TVs | Yes | Yes | Once per phone, by PIN or QR code |
| Roku without the Castle channel | Any Roku | Listed with **Get Castle for Roku** | Same | Install the channel |
| Google Cast | Chromecast, Google TV, Android TV, TVs with Cast built in | Yes | Yes | None |
| AirPlay | Apple TV, AirPlay 2 TVs (LG, Samsung, Sony, Vizio), Roku 4K | No | Yes | Handled by iOS |
| DLNA renderer | Many Samsung, LG, Sony and Philips TVs; Xbox; Kodi | Yes | Not yet: needs an Apple entitlement | None |

When one TV can be reached several ways, for example a Roku TV with the Castle channel that also accepts AirPlay, Castle lists it once and uses the best way in this order: Castle channel, Google Cast, AirPlay, DLNA.

## Features by receiver

| Receiver | Queue | Seek | Playback status on the phone | Volume | Subtitles |
|---|---|---|---|---|---|
| Roku with the Castle channel | Yes, on the TV | Yes | Live | No; use the TV remote | WebVTT, SRT, TTML |
| Google Cast | Yes, Cast queue | Yes | Live | Yes | WebVTT |
| AirPlay | Kept on the phone | Yes | Live | With the phone's volume buttons | When the stream carries them |
| DLNA renderer | Kept on the phone | Depends on the model | Checked every few seconds | Yes, on most models | Depends on the model |

"Kept on the phone" means the phone holds the queue and starts the next item when the current one ends, so the phone has to stay on the network for the queue to continue.

## Media

| Source | Android | iPhone and iPad |
|---|---|---|
| Photos and videos from the library | Yes, with the system photo picker | Yes, with the system photo picker |
| Files | Yes | Yes, from Files |
| Share a file from another app | Yes | Yes, "Cast with Castle" |
| Share or paste a web link | Yes | Yes |
| Media servers on the network (DLNA) | Planned for v1.1 | Planned for v1.1 |

Formats depend on the TV. Before sending, Castle compares each item with what that TV reports it can decode (containers such as MP4, MKV and TS; codecs such as H.264, HEVC and VP9; HLS and DASH streams). An item the TV cannot play is marked with the reason and left out. Castle does not convert video.

## Known limits

### Roku in Limited mode

Since Roku OS 14.1 Rokus default to **Limited** network access for mobile apps. Castle only needs the Roku to open the Castle channel, and sends no remote keypresses, so it works in Limited mode. If a Roku refuses even that, open Castle on the TV with the remote and pair by QR code, or change **Settings › System › Advanced system settings › Control by mobile apps › Network access**. See [troubleshooting](troubleshooting.md#roku-is-listed-but-castle-does-not-open-on-it).

### Roku without the Castle channel

Castle shows the Roku but cannot play on it until the channel is installed. It does not fall back to controlling the Roku by keypresses ([ADR 0006](../decisions/0006-roku-ecp-launch-only.md)).

### AirPlay is iPhone and iPad only

There is no public AirPlay sender for Android, and Castle does not reverse-engineer one ([ADR 0004](../decisions/0004-airplay-ios-only.md)). An Android phone in a home with only an Apple TV cannot cast with Castle.

### DLNA varies by model

DLNA is an old standard and TVs implement it differently. Some refuse HLS streams, some ignore seeking, some accept only exact file descriptions. Castle keeps a table of known quirks by manufacturer and model and hides controls a TV does not support. The first quirk table (Samsung, LG, Sony) is planned for 0.3 in the [roadmap](../../ROADMAP.md).

### DLNA on iPhone and iPad

Finding DLNA TVs needs a network capability that Apple grants on request. Castle has requested it; until it is granted, DLNA TVs do not appear on iOS.

### Google Cast shows Google's player

Castle uses Google's Default Media Receiver, so the TV shows Google's standard playback screen during a Cast session ([ADR 0009](../decisions/0009-google-cast-default-receiver.md)). Web streams (HLS and DASH) cast to Google Cast only when the website allows other players to load them.

### Local files depend on the phone

Photos and files from the phone are served by the phone for the length of the session. On iPhone and iPad this works while Castle is open on screen. See [troubleshooting](troubleshooting.md#local-files-stop-when-the-phone-locks).

### Not supported in v1

Screen mirroring, DRM-protected media, casting from outside the home network, converting video, and native receivers for Fire TV, Samsung Tizen and LG webOS.
