# 0014. Recent links and favourites, kept on the phone

Status: Accepted · 2026-12-06

## Context

People cast from the same sites again and again: a news channel, a festival page, a podcast. Today every link has to be pasted or shared again.

## Decision

Each phone keeps two lists of web links, on the device only (no account, no sync, [ADR 0003](0003-local-first-no-backend.md)):

- **Recent**: every link opened through Castle (pasted, typed, shared in, opened in Find video, or tapped in these lists), newest first, at most 100. Opening a link again moves it to the top and counts the visit.
- **Favourites**: links the person saves, in the order they choose, at most 500, each with an editable name.

Behaviour is defined once in [`packages/contracts/fixtures/links/`](../../packages/contracts/fixtures/links/) (normalisation and list operations) and both platforms test against it:

- **Same link** means the same normalised URL: scheme and host lower-cased, default port and `#fragment` removed, tracking parameters removed (`utm_*`, `fbclid`, `gclid`, `dclid`, `msclkid`, `mc_eid`, `igshid`, `si`), a bare `/` path removed. Only `http` and `https` links are kept.
- **Titles** come from the page (`<title>` or `og:title`) when Castle reads it; otherwise the host. A favourite's name can be changed; an empty name reverts to the page title.
- **Settings › Links**: "Remember recent links" (on by default; off stops recording and keeps nothing new), "Clear recent links", and the favourites count. "Clear browser data" does not touch these lists, and these do not touch the browser's cookies.

Where they appear:

| Place | What |
|---|---|
| Sources › Link | The link field, then **Favourites** and **Recent**. Tapping one runs the normal link flow (cast, chooser, Find video or the protected-site message). Each row has a menu: Favourite / Unfavourite, Rename (favourites), Copy link, Remove. Favourites can be reordered in Edit |
| Find video | A star in the top bar saves or unsaves the page; its state follows the list |
| Link results | The version chooser and the protected-site message both offer Save |

## Consequences

- The lists are plain JSON in app storage (`links.json`, `{ "version": 1, "recents": [...], "favorites": [...] }`). On iOS they sit in the app group container, which the device's own backup includes. On Android the app currently opts out of backup entirely (`allowBackup="false"`); including only `links.json` is an open decision in [STATUS](../../.station/STATUS.md).
- Nothing about these lists ever leaves the phone; the privacy policy says so.
