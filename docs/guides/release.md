# Release

A release ships the Android app, the iOS app and the Roku channel at the same version, and the website that describes them.

## Checklist

1. Version bumped everywhere: `station.json`, `CHANGELOG.md`, `apps/android/app/build.gradle.kts` (`versionName`, `versionCode`), `apps/ios/project.yml` (`MARKETING_VERSION`, `CURRENT_PROJECT_VERSION`), `apps/roku/manifest` (`major_version`, `minor_version`, `build_version`), the package.json files, and the receiver's `appVersion`.
2. `make validate` green locally and in CI on all workflows.
3. Hardware matrix in [hardware testing](hardware-testing.md) run and recorded in a job under `.station/jobs/`.
4. Conformance runner passes against the Roku build on two models.
5. `make site` re-run; `public/` and `index.html` committed; `docs/screenshot.png` retaken if the UI changed.
6. Tag `vX.Y.Z` on `main`.

## Store submissions

| Store | Needs | Owner action |
|---|---|---|
| Google Play | Signed AAB, Data safety form (no data collected), foreground service declaration (`mediaPlayback`), local network permission rationale | Play Console account |
| App Store | Archive, privacy nutrition label (no data collected), Local Network usage string, optional multicast entitlement | Apple Developer account |
| Roku Channel Store | Packaged channel signed with the developer key, certification checklist, deep link test | Roku developer account; confirm ECP policy (risk R1) first |

Store credentials and signing keys are never committed. They live in each store's console and in CI secrets named in the workflow files.
