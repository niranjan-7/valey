# F-Droid readiness check

Checked on 2026-11-28 against the current dependencies. **The app as it stands can't go into F-Droid's main repository**, but the gap is small and well understood.

## What blocks it

| Dependency | Why it blocks | Used for |
|---|---|---|
| `google_mlkit_text_recognition` | Google ML Kit is proprietary and closed-source (also pulls Google Play services components), and it sends Google usage metrics. F-Droid requires everything to be built from free source. | Live card scanning |
| `google_sign_in` | Depends on Google Play services (proprietary). | Drive backup sign-in |
| `biometric_storage` (6.0.0-dev.9) | Pre-release pin. Free software, but F-Droid builds from source and reviewers dislike dev-version pins. Needs a stable release or a vendored copy. | Fingerprint key storage |

Everything else (Flutter, `local_auth`, `camera`, `flutter_secure_storage`, `cryptography`, `sqflite`, `http`, `connectivity_plus`, notifications) is free software and F-Droid compatible. None of these is an analytics, ad or tracking library.

## The plan: a `foss` flavor

1. Add Gradle/Dart flavors `play` (today's build) and `foss`.
2. In `foss`, leave out `google_mlkit_text_recognition` and `google_sign_in`. The code is already written for this: card scanning goes through the `CardTextRecognizer` interface (a "no scanner" implementation means typing or photo-less entry), and backup goes through the `BackupStorage` interface.
3. Add a free backup target for `foss`: a user-chosen folder or file (Android's Storage Access Framework), still encrypted before it is written, so any sync app (Syncthing, Nextcloud) can carry it.
4. Remove the `INTERNET` permission from the `foss` build, which then needs no network at all.
5. Resolve `biometric_storage`: move to a stable release, or vendor the audited fork under `third_party/`.
6. Add the F-Droid metadata (a `fdroiddata` merge request with `io.github.niranjan_7.valey.yml`, plus `fastlane/metadata/android/en-US/` with title, descriptions, icon and screenshots).
7. Make the build reproducible (pinned Flutter version, no timestamps), so F-Droid can ship the same signature, or accept F-Droid signing it.

## Things F-Droid will ask about

- **Anti-features:** with the `foss` flavor, likely none. The `play` flavor would be flagged `NonFreeNet`/`NonFreeDep`, which is why it stays out of F-Droid.
- **License:** GPL-3.0 is fine.
- **Source tag:** F-Droid builds from a git tag (`v0.2.0`) that must match `pubspec.yaml`. The Release workflow already enforces that.

## Until then

Distribute the signed APK from GitHub Releases, and let users update through Obtainium. See [RELEASING.md](RELEASING.md).
