# 0010. Local media is served by the phone over HTTP with per-session, unguessable paths

Status: Accepted · 2026-11-03

## Context

Receivers fetch media by URL. Files on the phone and in its photo library have no URL.

## Decision

- While a session plays local media, the sender runs an HTTP/1.1 server on port 47631 (or the next free port), bound to the Wi-Fi interface only.
- Each shared item gets a path `/m/<128-bit random token>/<sanitised file name>`. Only tokens issued in the current session are served; tokens expire when the session ends.
- The server supports `GET`, `HEAD`, single `Range` requests (`206`), correct `Content-Type`, and `Access-Control-Allow-Origin: *` for Cast receivers.
- Android runs it in a foreground service (`mediaPlayback`) with a Wi-Fi lock; iOS runs it while the app is active.

## Consequences

- Nobody on the network can list or guess media; a URL that leaks is useless after the session.
- Photos that exist only in iCloud are downloaded first, with consent.
- Transcoding is out of scope: an item the receiver cannot decode is refused before sending, with the reason.
