# 0004. AirPlay from iOS only

Status: Accepted · 2026-11-03

## Context

AirPlay senders exist on Android only by reverse-engineering Apple's protocol. There is no licence or public API for it.

## Decision

Castle supports AirPlay only on iOS and iPadOS, through AVFoundation (`AVRoutePickerView`, `AVPlayer` external playback). Android shows AirPlay-only receivers as not supported and does not attempt a connection.

## Consequences

- An Android user with only an Apple TV cannot cast with Castle. The compatibility directory says so.
- Roku 4K devices accept AirPlay, so iPhone users reach those Rokus either way; Castle prefers the Castle channel because it supports the queue and status.
