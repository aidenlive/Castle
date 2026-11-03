# Castle

Universal casting: find the TVs on your network from an Android phone or an iPhone, and play photos, videos and streams on Roku, Google Cast, AirPlay and DLNA receivers. No account, no ads, nothing leaves your home network.

![Castle landing page](docs/screenshot.png)

## Start

Node 20+ for everything below; JDK 21 + Android SDK for Android; Xcode 16 + XcodeGen for iOS.

```sh
make setup      # install Node packages from lockfiles
make validate   # tokens, site, links, Roku, contracts, sim, Android core
make sim        # reference receiver on :47630 to cast to
```

Then open [`public/index.html`](public/index.html), or read [local development](docs/guides/local-development.md) and the [Android](docs/guides/android.md), [iOS](docs/guides/ios.md) and [Roku](docs/guides/roku.md) guides.

## Layout

```
castle/
├── README.md · AGENTS.md · ROADMAP.md · CHANGELOG.md · LICENSE · SECURITY.md · CONTRIBUTORS.md
├── station.json          the manifest
├── index.html            "Get Castle" resource page (generated)
├── .station/             STATUS.md and job records
├── .github/              CI per platform, issue and PR templates
├── apps/
│   ├── android/          Kotlin · Compose · :core (pure Kotlin, tested) + :app
│   ├── ios/              Swift · SwiftUI · CastleKit package + XcodeGen app and share extension
│   └── roku/             BrightScript · SceneGraph receiver channel with the CRP server
├── packages/
│   ├── contracts/        CRP v1 JSON Schema, fixtures, signing vectors: the source of truth
│   ├── design/           tokens.json: Neue 2.0.0 with Castle overrides
│   └── sim/              reference CRP receiver and conformance runner
├── docs/                 spec, architecture, protocol, research, guides, support, decisions/
├── public/               the website and docs site (static, built by tools/site)
├── tools/                tokens.mjs, site/, logins/
├── deploy/               static hosting description
└── Makefile              setup · dev · build · test · validate · up · down · site · roku · dist
```

## Links

[Specification](docs/product/spec.md) · [Architecture](docs/architecture.md) · [CRP v1](docs/protocol/crp-v1.md) · [Design kit](public/design/index.html) · [System graph](public/system/index.html) · [Decisions](docs/decisions/) · [Hardware testing](docs/guides/hardware-testing.md) · [Status](.station/STATUS.md) · [Roadmap](ROADMAP.md) · [Changelog](CHANGELOG.md) · [Security](SECURITY.md) · [llm.txt](public/llm.txt)

## Sponsor

No sponsor is recorded. This slot is open.
