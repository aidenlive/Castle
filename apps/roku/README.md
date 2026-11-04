# Castle for Roku

The Roku receiver channel. It runs a [CRP v1](../../docs/protocol/crp-v1.md) server on TCP 47630, answers SSDP on UDP 1900, pairs phones by on-screen PIN or by the QR code on its idle screen, and plays what phones send with the native `Video` node (video, audio, photo slideshows, queues).

```sh
npm ci
npm run validate   # BrighterScript + bslint, zero diagnostics
npm test           # brs unit tests + QR, PNG, schema and signing checks in Node
npm run package    # out/castle-roku-0.1.0.zip for side-loading
```

Side-loading, ECP smoke commands, the conformance run and the device checklist are in [docs/guides/roku.md](../../docs/guides/roku.md).

| Path | What |
|---|---|
| `source/main.brs` | Entry: screen, deep links (`contentId=castle.receiver`) |
| `source/lib/` | Pure logic, unit-tested: HTTP parser, CRP validation and routing, signing checks, pairing, queue and state rules, SSDP, QR encoder, PNG writer |
| `components/CrpServerTask` | Socket I/O for CRP |
| `components/SsdpTask` | Discovery replies and NOTIFY |
| `components/PlayerController` | Video, slideshow, status |
| `components/MainScene`, `screens/` | Idle (one composition per look), Pairing, Player overlay, Queue, Error, Settings (Look, Colour, motion), Toast |
| `components/common/ui.brs` | Tokens with the chosen primary, the looks' layout table, type, 9-patch boxes, header/footer, fades |
| `source/lib/appearance.brs` | Look and colour: parsing, registry format, theme colours, font coverage (unit-tested) |
| `images/`, `tools/make-images.js` | Channel icons, splash and the tintable UI bitmaps (glows, rings, mark, 9-patches), all generated |
| `fonts/`, `tools/make-fonts.py` | DM Sans and JetBrains Mono cut from the Google Fonts sources (SIL OFL 1.1) |
| `test/` | `brs` suites and `run.js` |
