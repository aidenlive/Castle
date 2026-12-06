# Privacy

Castle collects nothing. There is no Castle account, no analytics, no advertising and no Castle server, so there is nowhere for your data to go. This page says what Castle keeps on your devices and what it sends on your network.

Applies to: the Castle apps for Android, iPhone and iPad, the Castle channel for Roku, and this website. Version 0.1.0.

## What Castle collects

Nothing. Castle does not send usage data, crash data, device identifiers, your media or your viewing history to Castle or to anyone else. It has no remote configuration and no third-party analytics or advertising code.

If you opt in to crash reporting offered by Google Play or the App Store, those reports are handled by Google or Apple under their policies. Castle adds nothing to them.

## What stays on your devices

| Data | Where | Why | How to remove it |
|---|---|---|---|
| Pairing secret for each paired Roku | Your phone's secure storage (Android Keystore, iOS Keychain) | Signs each command so only paired phones control the TV | Delete the app, or remove the phone on the Roku |
| List of paired phones: a phone ID, its name and its pairing secret | The Roku, inside the Castle channel's own storage | Accepts commands only from phones you paired | On the Roku: Castle › Settings › Paired phones, or **Forget all** |
| The TV name you set for Castle | The Roku | Shown on your phones | Castle › Settings on the Roku |
| Your settings and the devices Castle has seen | The phone | Shows your TVs faster next time | Delete the app |
| Recent links and favourites: each link's address, title, visit count and time | The phone, in Castle's own storage; never sent anywhere | Lets you cast a site again with one tap | Settings › Links › **Clear recent links**; unfavourite in Sources › Link; or turn off **Remember recent links** |

## What Castle sends on your network

All of Castle's traffic stays on your home network, with one kind of exception you control: the TV fetches the web links you send it.

- **Finding TVs.** Castle sends discovery messages on the local network and asks devices for their name and model.
- **Pairing and control.** Commands go from your phone straight to the TV. Pairing with a Roku sends the pairing secret across your network once, unencrypted; anyone who captures that moment could control the TV. After pairing, every command is signed.
- **Photos and files from your phone.** While you cast them, the phone serves them to the TV over your Wi-Fi. Each item gets an unguessable address that stops working when the session ends, and nothing else on the phone can be reached.
- **Web links.** When you cast a link, the TV fetches the video directly from that website. The website sees a request from your TV, as it would if you played it there, and its own privacy policy applies. Castle may read the page you shared to find its video file; it does not run the page's scripts.

## Devices and services from other companies

Google Cast devices, Apple TV and AirPlay, Roku and smart TVs are made by other companies and work under their own privacy policies. With Google Cast, the video plays inside Google's own player on the device.

## Permissions

| Permission | Platform | Used for |
|---|---|---|
| Local network access | iPhone, iPad; Android 17 and later | Finding Roku, Castle and DLNA TVs and talking to them |

Castle asks for nothing else. Photos and files are chosen with the system picker, so Castle does not ask for access to your whole library. Scanning a Roku's QR code uses your camera app, not a camera permission in Castle.

## This website

The website sets no cookies, has no analytics and loads nothing from other servers. If you switch between light and dark themes, the choice is saved in your browser's local storage on your device only.

## Children

Castle collects nothing from anyone, including children.

## Changes

Changes to this policy are recorded in the [changelog](../../CHANGELOG.md).

## Contact

Ask questions on [GitHub issues](https://github.com/aidenlive/Castle/issues). Report security problems through the [security policy](../../SECURITY.md).
