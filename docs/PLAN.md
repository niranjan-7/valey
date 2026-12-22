# Valey – Hardening & Roadmap Plan

Status: **draft for discussion. No code changes until agreed.**
Last updated: 2026-11-25. Branch with completed work: `security-hardening` (local, unpushed).

---

## 1. Decisions

| # | Topic | Decision |
|---|-------|----------|
| D1 | Existing data | **None. Go clean.** Remove all legacy and compatibility code. Fresh schema. |
| D2 | Platforms | **Android only.** iOS is dropped; the `ios/` folder isn't maintained. |
| D3 | Native code | Allowed for Android: the hardware biometric key and the sensitive clipboard flag. Try a plugin first. |
| D4 | Card scanning | **Live camera OCR is primary, picking an image is the fallback.** |
| D5 | Backup | **Automatic encrypted backup to Google Drive. Restore on a new phone through Google sign-in.** Details in §6. |
| D6 | Failed unlocks | 5 tries, then growing cooldowns. Wipe is opt-in and only allowed once a backup exists. Details in §5. |
| D7 | Recovery | **24-word recovery code** shown at setup. |
| D8 | License | **GPL-3.0.** Reasoning in §8. |
| D9 | F-Droid | **Later.** A separate build flavor or release once the app is complete (§8). |
| D10 | Phone-to-phone transfer | **Deferred.** Drive restore covers moving to a new phone. Revisit only if users ask. |
| D11 | Restore | Google sign-in finds the backup; **the Valey passcode or recovery code decrypts it.** Agreed. |
| D12 | Minimum Android | **Android 11 (API 30)**, target the latest SDK. Lets us use `setUserAuthenticationParameters` and modern BiometricPrompt with no legacy branches. |
| D13 | Distribution | **GitHub Releases is the main channel** (full build: ML Kit + Drive). **F-Droid** gets the FOSS flavor. **Google Play is on hold** while you explore it. A developer account is likely later, because you plan more apps. |
| D14 | Package name | **`io.github.niranjan_7.valey`**, confirmed 2026-11-25. Repo: `github.com/niranjan-7/valey`. Applied in Phase 0. |

---

## 2. Phase 0 – Clean slate

**Status: done on branch `phase-0-clean-slate` (2026-11-25).** It differs from the original list in two ways:
- **Deletes:** instead of a `deleted_at` column, rows are hard-deleted and their ids go into a `tombstones` table (`table_name`, `row_id`, `deleted_at`). Deleted secrets don't linger, even encrypted, and queries need no "not deleted" filter. Backup merging gets the same information.
- **Extra fix:** deleting a card now also deletes its attached document files (`DocumentStore.deleteCardWithDocuments`). Before, they were left orphaned on disk.

- Remove the legacy paths: the 100k KDF fallback, plaintext-row reads and `migrateLegacyPlaintext`, and the v1 export container.
- New schema v1:
  - `updated_at` and `deleted_at` (tombstone) on every table. These are needed for backup merging.
  - `PRAGMA foreign_keys = ON`.
  - Real update and insert in place of `ConflictAlgorithm.replace`. Once foreign keys are on, `replace` would cascade-delete a bank's cards.
  - An `onUpgrade` migration setup with a test per migration.
- DB encryption tests with `sqflite_common_ffi`.
- Drop the tracking leftovers `billing_cycle_day` and `gift_card_balance` (product principle, §10). Keep expiry tracking and the Radar tab.
- Add `institutions.catalog_id`, which links a saved bank to the bank catalog (Phase 8).
- Android only: drop the iOS-only code (`IOSOptions`, Darwin notification settings).
- Raise `minSdk` to 30 (Android 11) and set the new package name (D14).

---

## 3. Phase 1 – Key architecture

**Status: built on branch `phase-0-clean-slate` (2026-11-25), pending real-phone checks.** Notes on what was done:
- **Biometric slot:** uses the `biometric_storage` plugin (pinned at 6.0.0-dev.9, a pre-release). I audited its Android code: it creates the Keystore key with `setUserAuthenticationParameters(0, AUTH_BIOMETRIC_STRONG)`, uses StrongBox where available and binds each read to a BiometricPrompt CryptoObject, so no custom Kotlin was needed.
- **Passcode key derivation** runs natively on Android through `cryptography_flutter` (`PBKDF2WithHmacSHA256`). Pure Dart is the fallback, used by tests.
- **Fingerprint bug fixed** (`FlutterFragmentActivity`), and every fingerprint failure now shows a reason.
- **Still to do on a real phone:** fingerprint unlock, CVV and PIN reveal, recovery-code restore, and the unlock speed at 600k iterations.
- **Build note (probable cause: stale build cache):** during Phase 1, release (and debug) builds kept crashing Flutter 3.47.9's compilers (`gen_snapshot` and the kernel compiler, varying Windows error codes), even for a bare "hello" app, with plugins removed, and with different CPU targets. After `flutter clean`, six consecutive full-app release builds succeeded (30–53 s each, CPU cap on and off alike), so the cause was most likely a corrupted incremental build cache. **If it recurs, run `flutter clean` first.** Ruled out: Valey's code, the new plugins, Git Bash vs PowerShell, and a CPU power cap. A CPU instability theory (Intel 14900K) was raised during diagnosis but isn't supported by the evidence. Caveat: this is a small sample, and the exact trigger wasn't identified.

```
DEK          = random 256-bit key. Encrypts all data. Never changes.
Passcode slot = DEK wrapped by KDF(passcode)
Biometric slot = DEK wrapped by an Android Keystore key that needs a real biometric (BiometricPrompt + CryptoObject)
Recovery slot = DEK wrapped by a key from the 24-word recovery code
```
- **Change passcode or raise KDF cost:** re-wrap one slot. No re-encryption needed.
- **Biometric:** Keystore key with `setUserAuthenticationRequired(true)` and `setInvalidatedByBiometricEnrollment(true)`. The secure hardware won't decrypt without a real match, and enrolling a new fingerprint disables biometric unlock until the passcode is entered. Try the `biometric_storage` plugin first; fall back to about 150 lines of Kotlin.
- **KDF:** benchmark Argon2id against accelerated PBKDF2 on a mid-range phone. Target 0.5–1s, always off the UI thread.
- **Wipe:** delete all slots first (crypto-shred), then the files.

### Known bug to fix in this phase: fingerprint never works (found 2026-11-25)
- **Symptom:** on a real phone, only the master passcode works. Tapping the fingerprint button does nothing, with no message. Revealing a card's CVV or ATM PIN in the card drawer also does nothing.
- **Cause:**
  - `local_auth` on Android requires the activity to be a `FlutterFragmentActivity`. `MainActivity.kt` extends `FlutterActivity`, so every `authenticate()` call throws a `PlatformException`.
  - `BiometricGateway` catches that exception and returns `false`, which hides the error.
- **Fix:**
  - Change `MainActivity` to `FlutterFragmentActivity` (or the equivalent for the plugin chosen above). Keep the `FLAG_SECURE` code.
  - Never swallow biometric errors silently: map each failure (not enrolled, not available, locked out, cancelled, error) to a clear on-screen message.
  - Add a biometrics on/off switch in onboarding and Settings, so users can see whether it's enabled.
- **Check (on a real Android 11+ phone, part of v0.1 sign-off):**
  - fingerprint unlock works
  - CVV reveal works
  - PIN reveal works
  - a clear message appears when no fingerprint is enrolled

### Recovery code flow
1. Setup: create passcode → shown 24 words → **confirm 3 random words** → done.
2. Settings → "Regenerate recovery code" (needs the passcode). The old code stops working immediately.
3. Unlock screen → "Forgot passcode?" → enter the 24 words → set a new passcode.

---

## 4. Phase 2 – Leak fixes

**Status: built on branch `phase-0-clean-slate` (2026-11-25), pending real-phone checks.** What was done, including three changes from the original list:
- **Attachments:** picked files are read into memory, checked by their real content (PDF/PNG/JPEG, not just the file name), limited to 25 MB, and the file picker's plaintext cache copy is deleted straight away. The cache is also swept at app start and after unlocking.
- **Found along the way, fixed:** when the vault auto-locked, screens already open on top of the home screen (card details, documents, dialogs) stayed visible, because only the home screen was swapped for the unlock screen. Locking now closes every open screen.
- **Notifications:** the app manifest was missing the notification plugin's receivers, so scheduled reminders could never have fired or survived a reboot. Added them, plus the reboot permission, and removed the unneeded exact-alarm permission. Reminders are now actually scheduled (30 days, 7 days and the day of expiry, at 9 am), are marked secret, and say only "a card in your vault expires…", with no names or digits.
- **Clipboard (changed from the plan):** copies are flagged sensitive (Android 13+ hides the preview; keyboards are asked not to store them) and tagged as Valey's, so only Valey's own copy is ever cleared, even from the background. **Not done: wiping the clipboard the moment the app goes to the background.** Copying a card number to paste it into another app is the main use, so that would break it. The 30-second timer still applies, and a wipe that fell due while the app slept happens on return.
- **Document viewer (approach differs from the plan):** images and PDFs open in an in-app viewer. For PDFs, the `pdfx` package writes the decrypted PDF to a plain file in the cache, and `pdfrx` downloads PDFium binaries at build time (not allowed on F-Droid). So `SecurePdf.kt` uses Android's built-in PDF renderer: the PDF goes into anonymous shared memory, with a fallback file that is deleted the instant it is opened. Tested on the emulator (Android 17): both pages of a test PDF rendered with no errors. **Still to check on a real phone:** PDFs with embedded fonts (text in my test PDF didn't draw, probably because its built-in font wasn't embedded; unconfirmed), and which path the phone takes (a debug log line says "shared memory" or "deleted-file fallback").

**Emulator smoke test (2026-11-25) – results and fixes**
- **Worked:** weak-passcode rule; setup in about 2.3 s (native key derivation 1.4 s at 600k iterations); recovery code screen and wrong-word error; encrypted card survives reinstall; fingerprint unlock on, lock, unlock by fingerprint alone (hardware-bound key); CVV reveal by fingerprint; auto-lock closes an open document; picker cache copy deleted; Android shows exactly the three expected reminder alarms.
- **Fixed after testing:**
  - **Clipboard wipe didn't recognise Valey's own clip.** Android honours the sensitive flag but strips any custom tag from the clip, so the wipe now recognises the clip by the exact timestamp Android gave it. Verified: the wipe then worked.
  - **Auto-lock cut off slow file browsing.** The 20 s background grace is now 3 minutes while the file picker or share sheet is open (`AutoLockGuard`), and the normal 20 s everywhere else.
  - **"Fingerprints changed" explanation could be lost.** Adding a fingerprint to the phone invalidates the key, and Valey switches fingerprint unlock off, which is the safe outcome. But the explanation was only shown in memory, so if it happened while the app was in the background, nobody ever saw it. The reason is now stored until the user has seen it on the unlock screen. Covered by unit tests; not re-checked on the emulator.
- **Noticed, for Phase 7 copy:** the passcode screen still says "there is no cloud recovery", which is no longer true now that there's a recovery code; the notification permission prompt and app name show "valey" in lowercase.

| Issue | Fix |
|-------|-----|
| File picker leaves an **unencrypted copy** of attachments in the cache | `FilePicker.clearTemporaryFiles()` after saving. 25 MB limit. Never write decrypted bytes to disk. |
| Expiry notification shows card name and last 4 **on the lock screen**, and is never scheduled | Generic text, `visibility: secret`. Schedule it for real. |
| Clipboard preview popup and keyboard history (Android 13+) | `EXTRA_IS_SENSITIVE` through about 20 lines of Kotlin. Wipe when the app is backgrounded. |
| Documents can't be viewed | In-memory image/PDF viewer, no temp files. |

---

## 5. Phase 3 – Failed-unlock policy

**Status: built on branch `phase-0-clean-slate` (2026-11-27), tested on the emulator.** How the table below was interpreted:
- **Batches of 5.** You get 5 wrong tries, then a wait starts. The waits are 1 h after the 5th wrong try, 3 h after the 10th, 6 h after the 15th, 12 h after the 20th and 24 h after the 25th. At the 30th it's the erase (if switched on) or 48 h, then 96 h, then the 7-day maximum. "Keeps doubling" is capped at 7 days, because an uncapped wait would soon last months.
- **What still works during a wait:** fingerprint unlock and the recovery code (it's a 256-bit secret, so it can't be guessed). Only passcode tries are blocked and not counted.
- **Clock tampering:** the wait is timed with the phone's boot clock (`DeviceClock.kt`), which the user can't change. After a restart that clock starts over, so the wall clock is used, but never counted backwards. Checked on the emulator: moving the date 3 days ahead left the wait at 58:48.
- **Erase after 30 wrong tries:** built, but **can't be switched on yet**, because it needs a backup and the backup comes in Phase 4. The switch in Security settings shows why. The key erase happens first, then the database and documents.
- **On screen:** the unlock screen says how many tries are left and how long the next wait is, shows a live countdown banner (with the field and button disabled), and warns when the erase is within 10 tries.
- **Emulator checks:** 5 wrong passcodes → 1 h wait with the countdown; the wait survived killing the app; the native clock reported real boot values.
- **Not checked on a device:** the erase itself (covered by unit tests only), and a phone restart during a wait.

| Failed passcodes (total) | Result |
|--------------------------|--------|
| 1–5 | Allowed |
| 6th fail onwards | 1h cooldown after each further batch of 5 fails: 1h → 3h → 6h → 12h → 24h → 48h (keeps doubling) |
| 30 fails | **Wipe**, only if the user turned it on. Otherwise cooldowns continue. |

- **Biometric unlock works during a cooldown.** It's hardware-gated, so the owner can't lock themselves out with typos.
- Any successful unlock resets everything.
- Wipe is opt-in, can only be turned on once a Drive backup exists, and comes with a clear warning.
- Clock tampering: the cooldown is stored as *remaining time*, and moving the clock backwards keeps the lock.
- Limit: this stops guessing on the phone itself. Against storage copied off a rooted phone, the protection is the KDF plus the hardware key.

---

## 6. Phase 4 – Google Drive backup & restore

**Status: built and tested on branch `phase-0-clean-slate` (2026-11-27). Needs your Google Cloud setup before it can be tried with a real account: see [GOOGLE_DRIVE_SETUP.md](GOOGLE_DRIVE_SETUP.md).**

**What exists**
- **Backup format:** `valey-manifest-<time>.json` (vault data encrypted with the data key, plus the passcode and recovery slots; only counts and the date are readable) and one `doc-<id>.enc` per document, already encrypted. The last 7 manifests are kept, and document files no kept version uses are removed. Tests confirm no card number, bank name, login or label appears in the clear.
- **Restore on a new phone:** passcode or recovery code opens the slots, then data and documents are restored and the vault is unlocked. Fingerprint unlock isn't carried over and must be turned on again.
- **Merge** into the vault already on the phone (Settings → Security → Backup): newer item wins, deletions are respected, children of a deleted bank go with it.
- **Scheduling:** a backup 1 minute after the last change, a catch-up when unlocking if the last one is over a day old, hourly check while open, Wi-Fi only by default, retries every 15 minutes after a failure, a warning after 3 days without a good backup.
- **Screens:** Security → Backup (switch, status, back up now, Wi-Fi only, merge, delete backups from Drive), "Restore from Google Drive" on the first onboarding screen, and a "Back up to Google Drive?" step at the end of setup. All three are hidden or explained in builds without a Google client ID.
- **Erase after 30 wrong passcodes** can now be switched on once a backup has worked.
- **Internet permission** is new (and `ACCESS_NETWORK_STATE`). Only the backup code uses the network, and it only talks to Google Drive. (Correction 2026-12-22: ML Kit also sends Google usage and performance metrics; see the threat model.)

**Deviations and decisions**
- **Backups run while Valey is open and unlocked.** The data can only be read and sealed with its key, so there's no background upload when the app is closed. Changes made while it can't back up are remembered and sent next time.
- **The passcode slot is in the cloud**, so someone with the backup files can try passcodes offline (slowed by 600k key-derivation rounds). A long passcode matters; this is explained in the setup guide. Argon2id would harden it further.
- **Libraries:** `google_sign_in` 7.2 (sign-in), plain `http` for the Drive calls instead of the large `googleapis` package, `connectivity_plus` (Wi-Fi check).
- **Merge ends with a lock**, so every screen reloads from the merged data.

**Tested:** 18 engine tests (two simulated phones sharing only the backup), 12 merge-rule tests, 13 Drive tests against a fake Drive (request shapes, paging, large uploads, errors), 12 scheduling tests, 4 screen tests. On the emulator: the screens render, and tapping "Sign in with Google" hands off to Google's account flow (with a dummy client ID; I did not sign in to any account).

**Not tested (needs your Google project):** real sign-in, real uploads and downloads against Drive, restoring on a second real phone, token expiry. Also not run on a device: Wi-Fi-only behaviour.

### Workflow
**First setup**
1. Create passcode → recovery code.
2. "Back up to Google Drive?" → Google sign-in → done. You can skip and turn it on later in Settings.

**Daily use (automatic)**
- After any change, wait about 1 minute (so a burst of edits becomes one upload), then upload. Also check once a day.
- Keep the **last 7 versions** in Drive, so a bad edit or a corrupted file can be rolled back.
- Settings shows "Last backup: 2 hours ago ✓", or a warning if a backup failed or none has run for 3 days.
- Upload only on Wi-Fi by default, with a toggle to allow mobile data.

**New phone / reinstall**
1. Install Valey → "Restore from Google Drive" → Google sign-in.
2. Valey finds the backup and shows the date and number of cards.
3. **Enter your Valey passcode** (or the recovery code if you forgot it).
4. Done. Then set up biometrics again on the new phone.

### Why step 3 is needed (important)
Google sign-in only **downloads the encrypted file**. If Google sign-in alone could decrypt it, Google (or anyone who takes over your Google account) could read your cards and bank passwords. That breaks the zero-knowledge promise. The passcode is what turns the file back into data. Most password managers that use cloud backup work the same way.

### Technical choices
- **Drive scope `drive.appdata`:** a hidden folder only Valey can read. It doesn't clutter the user's Drive, can't be opened or deleted by accident, and doesn't count against Drive's file list. Google treats it as a lower-risk permission than full Drive access.
- **Backup file:** vault data encrypted with the DEK, plus the passcode and recovery slots. The biometric slot isn't included, because it's tied to the old phone's hardware.
- **Restore modes:** "Replace" (new phone) or "Merge" (match by `id`, newer `updated_at` wins, tombstones respected).
- **Cost of this choice:** the app needs the `INTERNET` permission. Valey's own network code is isolated in one backup module that only talks to Google APIs, which keeps it easy to audit in an open-source repo. ML Kit's metrics are separate from it.
- **Setup needed:**
  - a Google Cloud project with an Android OAuth client (package name + SHA-1 of the signing key)
  - an OAuth consent screen
  - people who fork the app use their own client ID
- **F-Droid flavor (later):** Google sign-in needs Play Services, so that build backs up to a user-picked folder instead (Nextcloud, Syncthing, local), using the same file format.

---

## 7. Phase 5 – Card scanning

**Status: built on branch `phase-0-clean-slate` (2026-11-27). Covered by unit and widget tests only; not run on a camera or device, and the release build wasn't confirmed (see below).**

**What exists**
- **Live scanner** (`CardScannerScreen`): back camera preview with a card-shaped frame, a checklist (Number, Expiry, Name), torch, "Choose a photo" and "Type it in". Frames go to ML Kit's on-device text model (the Latin model **bundled** in the app; images and text stay on the phone, though ML Kit sends usage metrics) and are thrown away; nothing is saved or sent.
- **Trust rule:** a number is accepted only after the *same* checksum-valid number is read in 3 separate frames; the expiry needs 2 sightings (a date next to "VALID THRU" counts double over e.g. a "member since" date). After the number is confirmed it waits up to 5 s for the expiry, then finishes without it.
- **Number checks:** Luhn checksum, network from the first digits (Visa, Mastercard incl. 2-series, Amex, RuPay incl. 508/353/356, Discover, Diners) and the right length for that network. Look-alike characters (O for 0, l/I for 1) and odd spacing are tolerated. A test confirms every single-digit misread of a valid number is caught.
- **Photo fallback:** pick a photo, read it with the same engine and parser, then delete the file picker's copy. It's one image, so the review screen is where the user checks it.
- **The CVV is never scanned.** The old placeholder scanner (which inserted made-up card details and tried to read the CVV from the back) and its parser are gone. The CVV is typed on the review screen.
- **Add-card form:** digits are grouped as you type (4-6-5 for Amex), the network is guessed from the number until you choose one, a live warning appears if the check digit is wrong, and saving such a number asks first (some prepaid and store cards don't pass).
- **Engine seam:** `CardTextRecognizer` is a small interface, so a store build that can't include Google's closed-source ML Kit (F-Droid, later) can use another engine, or none and type the card in.
- **Manifest:** the camera is marked optional, so phones without one can still install Valey.

**Not verified**
- **Real scanning on a camera** (focus, glare, different card designs, speed) and ML Kit reading real card text.
- **Release build:** it failed with the same Windows compiler crash (`gen_snapshot`, exit -1073740791) seen in earlier phases. A bare app with neither new library also crashed, so it isn't caused by the scanner code or the libraries. The debug build path has been reliable. Expect the release APK to grow by roughly the bundled ML Kit model (several MB).
- **Product note:** my tests of the check digit use test-card numbers only; no real card numbers were involved.

- **Primary:**
  - `camera` plugin streaming frames into on-device ML Kit text recognition, using the **bundled** model.
  - Accept a number only after it passes the Luhn check **in several frames**.
  - Then read the expiry and name. Frames are never saved.
- **Fallback:** pick an image → same recognizer → existing `card_ocr_parser`.
- **Always:** an editable review screen with a live card preview and the network detected from the first digits. The CVV is always typed, never scanned.

---

## 8. Phase 6 – Open-source readiness

**Status: done on branch `phase-0-clean-slate` (2026-11-27), except the F-Droid flavor and reproducible builds, which stay for later.**

**What exists**
- `LICENSE`: the official GPL-3.0 text (fetched from gnu.org; 35,149 bytes).
- `README.md` rewritten to match what the app really does (the old one still promised "no cloud sync", Argon2id and a dual-camera scanner), with honest status and limits.
- `SECURITY.md` (private reporting through GitHub, scope, safe harbour, no personal contact details), `CONTRIBUTING.md`, a pull request template.
- `docs/THREAT_MODEL.md`: assets, nine adversaries, the defences in the code today, and an explicit **"does not protect against"** list. Notable admissions: bank names, card nicknames, expiry month/year and document titles are **not encrypted in the local database** (only sensitive columns are); a weak passcode is exposed to offline guessing by anyone who gets the backup files; no independent audit yet.
- **CI** (`.github/workflows/ci.yml`): `flutter analyze` and `flutter test` on every push and pull request, plus an APK build job. Because the Windows release-compiler crash is a local problem, CI on Linux is the dependable way to get a release build.
- **Release workflow** (`release.yml`): on a tag like `v0.2.0` it checks the tag matches `pubspec.yaml`, builds per-ABI APKs signed with the project key, writes `SHA256SUMS.txt`, records the signing-certificate fingerprint and publishes a GitHub pre-release. `docs/RELEASING.md` covers creating and backing up the key and setting the secrets.
- **Gradle** signs release builds with `android/key.properties` when present (CI creates it from secrets) and falls back to the debug key for ordinary developer builds. `.gitignore` now excludes keystores and `key.properties`.
- Dependabot for pub, GitHub Actions and Gradle; `.gitattributes` for consistent line endings.
- **Cleanup:** the last 5 analyzer findings fixed (the project is now at **zero**); a real `pubspec.yaml` description; version set to `0.2.0+1`.

**Decisions for you**
- The version number: I set `0.2.0+1` (matching the v0.2 milestone). Change it if you'd rather start at `0.1.0`.
- Whether to keep the first public release as a GitHub *pre-release* (the workflow marks it so) until after your own testing.

**Not done / not verified**
- The workflows haven't run: they run on GitHub once pushed to `main` or tagged. The first run may need small fixes (for example the SQLite install step or the Flutter version string).
- Actions are pinned by version tag rather than commit hash. Dependabot will keep them current; pinning by hash is a later hardening step.
- I haven't built a release APK locally because of the compiler crash. A debug build confirmed the Gradle changes parse.
- The F-Droid flavor, reproducible builds and an independent security review remain open.

- **License: GPL-3.0.**
  - Anyone can use, study and fork Valey, but forks that are distributed must stay open source.
  - That matters for a security app: nobody can ship a closed "Valey" variant with hidden changes.
  - It's accepted by F-Droid.
  - AGPL only adds rules for server software, and Valey has no server.
- `SECURITY.md`, `CONTRIBUTING.md`, `docs/THREAT_MODEL.md`.
- GitHub Actions CI running `flutter analyze` and `flutter test`.
- Signed releases with checksums. Reproducible builds later, for F-Droid.
- **F-Droid flavor (after the app is complete):** no ML Kit (image-only scanning, or Tesseract) and no Google sign-in (folder backup).
- Cleanup: fix the remaining lints, add `.gitattributes`, set a real `pubspec.yaml` description.

---

## 9. Phase 7 – UI/UX

- **Logo and brand (new):**
  - Design a real Valey logo; today it's Flutter's default icon.
  - Android adaptive icon: separate foreground and background layers, plus a monochrome layer for Android 13+ themed icons.
  - Splash screen through the Android 12+ SplashScreen API.
  - The same mark is used in-app: the unlock screen, onboarding and the About screen.
  - The `android:label` changes from `valey` to `Valey`.
  - Generate all sizes with `flutter_launcher_icons`.
  - Keep the source artwork as SVG in `assets/brand/`.
  - Do this early in Phase 7, because the logo sets the colour and shape direction for the design tokens.
- **Tokens:** a `ThemeData` text theme and a `ThemeExtension<ValeyColors>` replacing 131 inline styles. A `ValeyMotion` set (150/220/320/450ms, 2 curves) replacing about 12 ad-hoc durations.
- **Transitions:**
  - Hero / container transform from a card into its detail sheet.
  - Fade-through between tabs.
  - Predictive back (Android 14+) and edge-to-edge layout.
  - Material 3 `NavigationBar`.
- **Perceived speed:**
  - Skeleton loaders instead of spinners.
  - No spinner flash on refresh.
  - Tabs refresh when data changes.
  - Unlock dial animates while the KDF runs off-thread.
- **Interaction:**
  - Hold to reveal the CVV, re-masking automatically after about 10s.
  - Swipe to copy.
  - Long-press for quick actions.
  - A consistent haptic vocabulary.
- **Card entry:** live preview, auto-detected network, Luhn check.
- **Performance:**
  - `RepaintBoundary` on cards and the shader.
  - Throttled sensor updates.
  - Profile on a 120Hz phone.
- **Accessibility:**
  - Screen-reader labels for masked numbers.
  - Layouts that hold up at large text sizes.
  - Keep the reduced-motion support.

---

### Status: built (lean pass, not checked on a device)

Done:
- **Logo:** a sky-blue shield with a keyhole on navy. Adaptive icon with a monochrome layer for themed icons, navy splash (Android 12+ splash theme and older launch background), app name now `Valey`. The same geometry is a Dart widget (`ValeyLogo`) used on the startup screen, onboarding, the home bar and About. Drawn as vectors, so no `flutter_launcher_icons` was needed.
- **Theme and tokens:** `lib/core/theme/valey_theme.dart` (colours, spacing, durations, one `ThemeData`); Android predictive back enabled.
- **Navigation:** Material 3 `NavigationBar` (tab renamed "Banks"), tabs cross-fade and only the visible tab animates; screens refresh silently instead of flashing a spinner.
- **Perceived speed:** pulsing skeleton rows replace spinners on the list screens.
- **Interaction:** revealed CVV/PIN hide again after 15 seconds; all haptics go through `ValeyHaptics`.
- **Copy and About:** the wrong "no cloud recovery" line is fixed; Security has an About tile (licenses, GPL, no tracking).

Not done / unverified: nothing here was looked at on a device or emulator, so spacing, colours and the splash need your eye. Left for later: full screen-reader labelling pass, large-text audit, reduced-motion audit beyond the skeleton and reveal widgets, shared-element card transitions, a haptics setting.

## 10. Phase 8 – Features

**Product principle:** Valey is a **vault, not a spend or bill tracker** (not "another CRED"). Features should protect, organise or help you act on what's stored, not track money live.

1. **Settings:** change passcode, recovery code, auto-lock timeout, biometrics, Drive backup, wipe policy.
2. **Lost-wallet mode (low priority):**
   - One screen listing every card with a tap-to-call button for that bank's card-block helpline. Uses `ACTION_DIAL`, so the number opens in the dialer and no call permission is needed.
   - The helpline comes from the bank's `support_phone`. A card with no bank gets its own helpline field.
   - Reachable in one tap from the home screen, and still requires unlock.
3. Search, tags, pinned cards, sorting.
4. **Bank house catalog (new):**
   - **Problem today:** onboarding copies the first 4 banks from a hard-coded 9-bank list straight into the vault, so users get banks they may not use and can't easily find others.
   - **Change:** a bundled, offline catalog of all major credit-card issuers per region, stored as a JSON asset. It's updated through app releases, never fetched from the internet, so Valey stays offline.
   - **Picker:** "Add bank house" opens a searchable list.
     - The **top 6 issuers are pinned at the top**; the rest follow alphabetically.
     - It always ends with "Add a bank that isn't listed".
     - Onboarding no longer pre-adds banks; you pick yours there or later.
   - **Each catalog entry holds:** an id, display name, short name, brand colours and the main card networks it issues. There are **no helpline numbers**, per the lost-wallet decision, so users enter those themselves.
   - **Logos:** use initials on the bank's brand colour, not real bank logos. Bank logos are trademarks, and shipping them in an open-source repo is a legal risk.
   - **Schema (Phase 0):** add a `catalog_id` column on `institutions`, so a saved bank links to its catalog entry and can pick up name or colour fixes.
   - **India top 6 (draft; verify against RBI's latest "cards outstanding" data before building):** HDFC Bank, SBI Card, ICICI Bank, Axis Bank, Kotak Mahindra Bank, IndusInd Bank, with RBL Bank as an alternative for the 6th slot.
   - **India others (draft):** American Express, IDFC FIRST Bank, RBL Bank, Yes Bank, AU Small Finance Bank, BOBCARD (Bank of Baroda), Standard Chartered, HSBC, Federal Bank, DBS Bank, Punjab National Bank, Canara Bank, Union Bank of India, IDBI Bank, Bank of India, Indian Bank, South Indian Bank, Karur Vysya Bank.
     - Citibank's Indian card business moved to Axis Bank, so it's listed only as a note.
     - Fintech cards (OneCard, Scapia, Jupiter and similar) are linked to their partner bank, not listed as separate banks.
   - **Other regions** (US, UK, EU): same structure, filled in after India.

### Status: partly built (lean pass, not checked on a device)

Done:
- **Bank house catalog:** bundled offline `assets/banks/catalog.json` (India full draft list, shorter US, UK and EU lists), top 6 per region pinned first and the rest A to Z, searchable picker, "Add a bank that isn't listed" for custom banks. Saved banks keep `catalog_id`. Onboarding no longer pre-adds banks. Initials on the brand colour instead of logos; no helpline numbers.
- **Cards:** search (name, holder, last 4), sort (newest, expiring soonest, name), and pinned cards. Pin by long-pressing a card in list view. Database schema is now v2 (`is_pinned`), with a tested migration from v1.

Added afterwards: **lost-wallet mode** (SOS button on the home bar; every card with a tap-to-dial using the phone's dialer, helpline from the card or its bank, no numbers shipped; no call permission), **tags** (set when adding a card; searchable, with filter chips), **auto-lock delay** (20 s, 1 min or 5 min) and a **vibration switch** in Security, the logo on the unlock screen, and screen-reader labels on list cards. Schema is now v3 (`tags`, `helpline`), with tested migrations.

Also done: tags and helpline can be edited on any card, and pin/unpin works from the card's detail sheet (so also from the wallet-stack view). Still open: a real large-text and TalkBack pass on a device.

---

## 10b. Future ideas (after Phases 0–8)

- **Card ↔ subscription map:** which card pays for which service (Netflix, Amazon, insurance, SIPs). When a card expires, is blocked or replaced, show what to update.
- **Vault health check (offline):** reused or weak netbanking passwords, passwords older than a year, backup age, expired cards still stored.
- **Best card for a purchase:** suggests a card by category, using reward rates the user enters.
- **Credit limit and utilisation %:** balances entered by hand. *Check against the product principle before building.*
- **Rewards and lounge tracker:** point expiry, milestones, lounge visits. *Check against the product principle before building.*
- **Share payment details safely:** account number + IFSC only, or a UPI QR code generated offline.
- **Quick hide:** face-down gesture via `sensors_plus`, plus an Android Quick Settings tile to lock Valey.
- **Import:** CSV and Bitwarden JSON.
- **Android Autofill service.**

## 10c. Very low priority (logged only)

- Family emergency kit (printable recovery sheet and restore steps).
- Decoy passcode that opens a harmless fake vault.
- Other IDs and documents: PAN, passport, insurance, FDs, nominee details. Store Aadhaar masked only.
- Breached-password check (opt-in, needs internet; uses the k-anonymity hash-prefix method).

## 10d. Out of scope for now

- Annual-fee and waiver tracking, due-date and payment reminders, "interest-free days" view. Decided 2026-11-25: Valey isn't a bill tracker.

---

## 11. Order & release milestones

Phase 0 → 1 → 2 → 3 → 4 → 5 → 7 → 8. Phase 6 runs alongside from the start.

| Release | Contents | Audience |
|---------|----------|----------|
| **v0.1** | Phases 0–3 (security core), current UI | You and a few testers |
| **v0.2** | + Phase 4 (Drive backup) and Phase 5 (camera scanning) | First version safe for strangers |
| **v1.0** | + Phase 7 (UI polish) and Phase 8 (features) | Public release |

- Real-device testing (Android 11+ with a fingerprint sensor) is required for Phases 1–3. You'll handle it.
- **Repo visibility:** stays private or local until all features are done. Decide on going public then.

## 11b. Launch checklist (reminder for v1.0)

- [ ] Decide whether the repo goes public, and add the license, `SECURITY.md` and README screenshots.
- [ ] **Advertise on Reddit:** pick subreddits that fit the audience, such as privacy, FOSS Android, Android apps and Indian credit-card communities. Read each subreddit's self-promotion rules first; many allow it only in specific threads or days.
- [ ] **Advertise on X:** launch post with a short screen recording of the card motion and unlock dial.
- [ ] GitHub Release with signed APK and checksums. Submit to F-Droid once the FOSS flavor exists.

## 11c. Final phase: v0.2 beta launch checklist (yours to do)

The code, the landing page (`website/`) and the CI are done. What's left needs a real phone, your accounts or your decisions. Tick them off as you go.

### A. Phone tests (Android 11+ with a fingerprint sensor, release or debug build)
- [ ] **Fingerprint unlock:** turn it on, lock, unlock by fingerprint alone.
- [ ] **No fingerprint enrolled:** a clear message appears, not silence.
- [ ] **Fingerprint added to the phone:** biometric unlock switches off and the unlock screen explains why. Passcode still works.
- [ ] **CVV and ATM PIN reveal** by fingerprint; both hide again after 15 seconds.
- [ ] **Unlock speed** with the 600k-round passcode key. Should feel under about 2 seconds on your phone.
- [ ] **Wrong passcodes:** 5 wrong tries start the 1 hour wait with a live countdown. Fingerprint still works during it. Restart the phone during a wait; the wait must survive.
- [ ] **Erase after 30 wrong tries** (turn it on in Security only with a throwaway vault that has a backup).
- [ ] **Recovery code:** set up, confirm 3 words, then "Forgot passcode?" with the 24 words sets a new passcode.
- [ ] **Card scanning:** scan 3 or 4 real cards (glare, dark cards, different networks). Check the number, expiry and name. Try "Choose a photo" too. The CVV must never be scanned.
- [ ] **Add and edit a card** with a bank from the catalog and a custom bank; tags and helpline save.
- [ ] **Attachments:** add a PDF and an image, open both. Check a PDF with embedded fonts draws its text. Confirm nothing is left in Downloads or the gallery.
- [ ] **Expiry reminders:** schedule one for a card expiring soon and wait for it. The lock screen text must name no card and no digits. Check after a phone restart. (Do this before merging the `flutter_local_notifications` and `timezone` updates.)
- [ ] **Clipboard:** copy a card number, confirm Android 13+ hides the preview, and the clipboard clears after 30 seconds.
- [ ] **Auto-lock:** leave the app for 20 seconds; every open screen (card, document, dialog) closes.
- [ ] **Release build** blocks screenshots and screen recording.
- [ ] **Backup file:** save a `.valeybackup`, reinstall (or use a second phone), import with the passcode and with the recovery code. Wrong passcode must be refused.
- [ ] **Google Drive backup** (needs `docs/GOOGLE_DRIVE_SETUP.md` done first): sign in, back up, restore on a second phone, Wi-Fi-only switch. **Moved to the next release (v0.3):** v0.2.0 ships without a Google client ID, so the app and the site say Drive backup is coming next.
- [ ] **Lost-wallet mode:** every card listed, tapping a helpline opens the dialer.
- [ ] **TalkBack and large text** quick pass on the main screens.

### B. Dependency PRs on GitHub
- [ ] Comment `@dependabot rebase` on the Android toolchain PRs (Android Gradle plugin, Kotlin, Gradle wrapper). If the build still fails, try them together in one branch with a local release build, or close them for now.
- [ ] Merge the `timezone` PR only after the reminder test above passes.

### C. Landing-page screenshots (use a debug build, because release builds block screenshots)
Use dummy data only, with test card numbers like `4111 1111 1111 1111`. PNG, portrait, native resolution, clean status bar.
- [ ] `01-card-stack`: wallet-stack view with 4 to 6 coloured cards
- [ ] `02-card-list`: list view with search and tags
- [ ] `03-card-detail`: detail sheet with the CVV hidden
- [ ] `04-scan`: live scanner with the frame and checklist
- [ ] `05-add-card`: review screen with the live card preview
- [ ] `06-banks`: Banks tab with the bank picker
- [ ] `07-proofs`: a card with attached documents
- [ ] `08-expiry`: Expiry radar tab
- [ ] `09-unlock`: unlock screen with the logo and dial
- [ ] `10-recovery`: 24-word screen (throwaway vault)
- [ ] `11-lost-wallet`: SOS screen
- [ ] Short recordings (10 to 15 s): card scan, fingerprint unlock, hold-to-reveal CVV. Record with `adb shell screenrecord`.
- [ ] Swap the HTML phone mockups in `website/components/Phone.tsx` for the real screenshots.

### D. Release
- [ ] Pick the version (`pubspec.yaml` is `0.2.0+1`).
- [ ] Create and back up the signing key and set the GitHub secrets, per `docs/RELEASING.md`.
- [ ] Tag `v0.2.0`; the Release workflow builds the signed APKs and `SHA256SUMS.txt` and publishes a pre-release.
- [ ] Install the released APK on a clean phone and run the short version of section A.
- [ ] Note the signing-certificate fingerprint somewhere safe.

### E. Site (`website/`)
- [ ] **Decide the repo and licence story.** The repo is GPL-3.0 and the page deliberately says nothing about open source. If the source stays private, decide what to do about `LICENSE` and the README, and where the signed APK is hosted (a public releases-only repo, or your own storage).
- [x] Fill the placeholders in `website/lib/site.ts`: download and checksums point to the latest GitHub Release, developer is langris, vulnerability reports go to GitHub private advisories, feedback to GitHub issues, Limits to the on-page section. (These GitHub links only work once the repo is public.)
- [ ] Decide where "Limits" and "Report a vulnerability" link (the `docs/THREAT_MODEL.md` and `SECURITY.md` pages, or a copy on the site).
- [ ] Add a share image (Open Graph) once you have screenshots.
- [ ] Deploy: Vercel (root directory `website`, Next.js preset, default output directory) or Cloudflare Pages (same root, build `npm run build`, output `out`). Add a domain if you have one.
- [ ] Open the live page on your phone: hero cards, download button, FAQ, no horizontal scroll.

### F. After launch (from 11b)
- [ ] Post on Reddit and X, following each community's self-promotion rules.
- [ ] Plan the independent security review and Google Play closed test.

## 11d. Landing page: offline vault, many features, no hassle

**Goal:** a visitor understands in one screen that Valey is an offline vault, sees how much it does, and believes it is easy to start.

**Message:** "The offline vault for your cards, banks and proofs." No account, nothing to sign up for, works with the internet off.

| # | Section | Job |
|---|---|---|
| 1 | Hero (3D cards) | Offline vault headline, download button |
| 2 | Strip | Five quick facts |
| 3 | Setup in three steps | Hassle-free: passcode and 24 words, scan, fingerprint |
| 4 | Scattered details | The problem (unchanged) |
| 5 | Four feature stories | Scan, proofs, expiry, banks (unchanged) |
| 6 | Everything else | Grid of the everyday features |
| 7 | Offline | What stays on the phone, and the one honest exception |
| 8 | Security, limits, FAQ, download | Trust (mostly unchanged) |

**Claim rules**
- Only features in the code today. Drive backup is "coming in the next release".
- No "secure", "audited" or "open source" claims.
- No "never uses the internet" or "no tracking": Google's ML Kit (card scanning) sends usage and performance metrics to Google. Card images and text stay on the phone. Say exactly that.

**Before launch:** the download, checksum, feedback and vulnerability links point to a private repo, so visitors get "not found". Real screenshots are still to replace the drawn phone screens.

## 12. Release & distribution notes

- **Google Cloud project (for Drive backup):**
  - Free, and no billing account or card is needed. The Drive API has no usage charge.
  - It's only used to register Valey as an app allowed to ask users for Drive access. That needs the package name plus the SHA-1 fingerprint of the signing key.
  - Forks register their own project.
- **GitHub Releases:**
  - Signed APKs with checksums.
  - Recommend **Obtainium** to users for automatic updates, rather than building an update checker into the app. That keeps network code limited to backup.
- **F-Droid:**
  - F-Droid builds from source itself.
  - Aim for **reproducible builds**, so F-Droid can ship APKs with the same signature as GitHub. Without that, users can't switch between the two sources without reinstalling.
  - FOSS flavor: no ML Kit, no Google sign-in; it uses folder backup.
- **Google Play (optional):**
  - $25 one-time fee and identity verification.
  - New personal accounts must currently run a closed test (about a dozen testers for 14 days) before going public.
  - Free apps earn nothing from downloads.
- **Funding (optional):** GitHub Sponsors, Liberapay or Open Collective. F-Droid shows donate links on the app page. GPL also allows selling a paid "supporter" build on Play while it stays free elsewhere.

- **Google Play account notes (for when you decide):**
  - One $25 account covers **any number of apps**.
  - Choose personal or organization when you create it. Organization accounts need a free D-U-N-S number. As far as I know they skip the closed-test requirement that new personal accounts have, but check Google's current rules before paying.
  - The developer name, and for paid apps a contact address, are shown publicly.

## 13. Open questions

None. All decisions are made. Next step on approval: **Phase 0 (clean slate)**.
