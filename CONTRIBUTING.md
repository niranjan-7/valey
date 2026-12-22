# Contributing to Valey

Thanks for helping. Valey is a private, offline-first vault for cards, bank details and proof documents. It's open source (GPL-3.0) because people should be able to check what it does with their financial data.

## Ground rules

- **It's a vault, not a spending tracker.** Features should protect, organise or help you act on what's stored, not track money (no balances, bill reminders or spend analytics). See the product principle in [docs/PLAN.md](docs/PLAN.md).
- **No analytics, ads or tracking, ever.** Valey's own code goes online only for the optional Google Drive backup. The one exception is the usage and performance metrics that Google's ML Kit (card scanning) sends to Google. Adding another network call needs a very good reason and a discussion first.
- **Sensitive data stays encrypted.** Anything that is a secret (card number, CVV, PIN, passwords, document contents) must never be logged, written to a plain file, or put in a notification, the clipboard without the clipboard guard, or a URL.
- **Security-sensitive areas need extra care and tests:** `lib/core/security/`, `lib/core/backup/`, `lib/data/database/`, and the Android code in `android/app/src/main/kotlin/`. Please open an issue to talk it through before a large change there.

## Setting up

You need Flutter (the version in `.github/workflows/ci.yml`, currently 3.47.x), the Android SDK, and JDK 17.

```powershell
git clone https://github.com/niranjan-7/valey.git
cd valey
flutter pub get
flutter analyze
flutter test
flutter run
```

Valey is **Android only** (Android 11+). The `ios/` folder is unmaintained.

### Google Drive backup (optional)

Builds without a Google client ID work fine; the backup screens just say it isn't set up. To try backup you need your own free Google Cloud project: follow [docs/GOOGLE_DRIVE_SETUP.md](docs/GOOGLE_DRIVE_SETUP.md), then run with
`--dart-define=GOOGLE_SERVER_CLIENT_ID=<your web client id>`.

### If a release build crashes on Windows

On some Windows machines Flutter's release compiler (`gen_snapshot`) has crashed with exit code `-1073740791`, even for an empty app. Debug builds are unaffected. If it happens: run `flutter clean` and retry; if it persists, let CI build the release APK (see [docs/RELEASING.md](docs/RELEASING.md)).

## Making a change

1. Fork, then create a branch from `main`.
2. Keep changes focused; one topic per pull request.
3. Add or update tests. Pure logic (parsing, crypto, merge rules, scheduling) is tested with plain unit tests; look at `test/` for examples such as `lockout_test.dart` and `backup_engine_test.dart`.
4. Run `flutter analyze` and `flutter test`; both must pass. CI runs them on every pull request.
5. Open the pull request and fill in the template.

### Code style

- Follow the lints in `analysis_options.yaml` (`flutter_lints`); the project is kept at zero analyzer issues.
- Explain *why* in comments, not *what*. Security decisions deserve a sentence on the threat they address.
- Write user-facing text in plain words: say what happened and what to do next. No jargon in error messages.
- Don't add a dependency lightly. Check its license is compatible with GPL-3.0, that it's maintained, and that it doesn't download binaries at build time (that rules out F-Droid).

### Commit messages

A short summary line in the imperative ("Add lockout countdown"), then a paragraph on what and why if it isn't obvious.

## Reporting bugs and security problems

- Bugs and ideas: open an issue. Describe what you did, what you expected and what happened. **Don't paste real card or bank data.**
- Security problems: **don't open an issue.** See [SECURITY.md](SECURITY.md).

## License

By contributing you agree that your contribution is licensed under the GPL-3.0, the same as the rest of Valey.
