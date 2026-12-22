# Valey

**A private, offline-first vault for your cards, bank details and proof documents.** Android, open source (GPL-3.0).

> **Status: pre-1.0.** The core is built and tested, but it hasn't had an independent security review and shouldn't yet be trusted with data you can't afford to lose. See the [threat model](docs/THREAT_MODEL.md) for exactly what it does and doesn't protect.

## Download

**[Download the latest APK](https://github.com/niranjan-7/valey/releases)** (Android 11 or newer). Most phones need the `arm64-v8a` file. Check it against `SHA256SUMS.txt` from the same release.

Website: [valey-sable.vercel.app](https://valey-sable.vercel.app)

## What it does

- **Cards:** credit, debit, gift and forex cards, shown as colourful cards. Scan the front with the camera (the number is accepted only after several frames agree and pass the card check digit), pick a photo, or type it in. The CVV is always typed, never scanned.
- **Bank houses:** group accounts, netbanking logins and cards by bank, with region-aware fields (IFSC/UPI, routing/ACH, sort code, IBAN).
- **Proofs:** attach PDFs and images (application forms, lifetime-free approval emails, fee waivers) to a card and view them inside the app.
- **Expiry radar:** private reminders before a card expires, with no card details on the lock screen.
- **Encrypted backup (optional):** save everything to one encrypted `.valeybackup` file you keep wherever you like, or back up to a hidden folder in your own Google Drive. Restoring or importing always asks for the passcode (or recovery code) the backup was made with.

## How your data is protected

- **Zero knowledge.** There's no Valey server and no account. Everything is encrypted on your phone with a random 256-bit key (AES-256-GCM).
- **Three ways to open the key:** your passcode (slow key derivation), a 24-word recovery code, and optionally your fingerprint through the phone's secure hardware. Lose both the passcode and the recovery code and nobody, including the developer, can recover your data.
- **Guessing is throttled.** Five wrong passcodes start a wait of 1 hour, growing to days. Changing the phone's date doesn't shorten it. You can optionally have the vault erase itself after 30 wrong tries.
- **Locks itself.** 20 seconds after you leave the app, and it closes every open screen.
- **No screenshots, careful clipboard.** Release builds block screenshots and screen recording; copied card numbers are flagged sensitive and wiped after 30 seconds.
- **No ads, and no analytics of Valey's own.** Your vault only goes online if you back it up. One exception: the card scanner is Google's ML Kit, which reads cards on the phone but sends Google usage and performance metrics (such as phone model, speed and an identifier for the installation), never the card image or text.

Read [docs/THREAT_MODEL.md](docs/THREAT_MODEL.md) for the limits, such as a compromised phone, weak passcodes, and metadata that isn't encrypted on the device yet.

## Building from source

You need [Flutter](https://flutter.dev) (see `.github/workflows/ci.yml` for the exact version), the Android SDK and JDK 17. Android 11 or newer.

```powershell
git clone https://github.com/niranjan-7/valey.git
cd valey
flutter pub get
flutter analyze
flutter test
flutter run
```

Backup to Google Drive needs your own free Google Cloud project: see [docs/GOOGLE_DRIVE_SETUP.md](docs/GOOGLE_DRIVE_SETUP.md). Without it Valey works fully; the backup screens just say it isn't set up.

## Project documents

| | |
|---|---|
| [docs/THREAT_MODEL.md](docs/THREAT_MODEL.md) | what's protected, from whom, and the limits |
| [SECURITY.md](SECURITY.md) | how to report a vulnerability |
| [CONTRIBUTING.md](CONTRIBUTING.md) | how to help |
| [docs/GOOGLE_DRIVE_SETUP.md](docs/GOOGLE_DRIVE_SETUP.md) | setting up Drive backup for a build |
| [docs/RELEASING.md](docs/RELEASING.md) | building, signing and publishing releases |
| [docs/PLAN.md](docs/PLAN.md) | design decisions and roadmap |

## License

Valey is free software under the **GNU General Public License v3.0**: see [LICENSE](LICENSE). You can use, study, change and share it, and if you distribute a modified version it must stay open source under the same license. It comes with no warranty.

Valey includes third-party software under its own licenses (Flutter and the packages in `pubspec.yaml`). Google's ML Kit, used for on-device card text recognition, is distributed under Google's terms rather than an open-source license, which is why a store build without it is planned.
