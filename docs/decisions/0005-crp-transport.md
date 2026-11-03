# 0005. CRP is HTTP/1.1 + JSON with long-poll and HMAC signing

Status: Accepted · 2026-11-03

## Context

The receiver that needs CRP first is a Roku channel. BrightScript offers TCP sockets and UDP multicast, HMAC and SHA-256 (`roHMAC`, `roEVPDigest`), and JSON parsing, but no WebSocket server and no TLS server.

## Decision

- HTTP/1.1 with JSON bodies on port 47630, path `/crp/v1`.
- Status by long-poll (`GET /status?since=&waitMs=`), not push.
- Pairing by on-screen PIN or QR code yields a 32-byte secret; every later request is signed with HMAC-SHA256 over method, path, timestamp and body hash, with a 120 s window and replay rejection.
- JSON Schema in `packages/contracts` is the source of truth.

## Consequences

- Any platform with an HTTP client and HMAC can be a sender; any platform that can listen on TCP can be a receiver.
- The pairing exchange is visible to a passive attacker on the LAN. Accepted, and stated in the threat model in the spec.
- Long-poll costs one open request per sender; receivers cap it at 4 concurrent senders.
