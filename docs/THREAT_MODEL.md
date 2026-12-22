# Valey threat model

What Valey protects, from whom, how, and where its protection ends. Written so that users and reviewers can judge it, not to sell it. It describes the code as it is today (pre-1.0); it has **not** had an independent security audit.

## What is protected

| Asset | Where it lives |
|---|---|
| Card numbers, CVVs, ATM PINs, cardholder names | local database, encrypted per field |
| Bank account numbers, IFSC/routing codes, UPI IDs | local database, encrypted per field |
| Netbanking usernames, passwords, transaction PINs, security notes | local database, encrypted per field |
| Attached documents (PDFs, images) and their notes | encrypted files on the phone |
| The master passcode and the 24-word recovery code | never stored; only derived keys / wrapped copies of the data key are |
| The data key | only in wrapped form on disk; in memory only while unlocked |

## Who we defend against

| # | Adversary | What they can do |
|---|---|---|
| A | A thief or finder with a **locked** phone | has the device, not the screen lock |
| B | Someone with a few minutes on an **unlocked** phone | can open apps |
| C | A shoulder surfer, screen recorder or screenshot tool | sees the screen |
| D | Another app on the phone | can try to read the clipboard, notifications, shared storage |
| E | An attacker with a copy of Valey's stored data (backup of the phone, forensic image) but not the unlocked phone | can attack offline |
| F | Someone with access to the **Google Drive backup files** (for example by taking over the Google account) | can attack offline |
| G | A malicious or corrupted backup, document or photo | feeds crafted input to the app |
| H | A network attacker | watches or alters traffic |
| I | A compromised dependency or build | supply chain |

## How Valey defends

### Keys and encryption
- One random 256-bit **data key** encrypts everything (AES-256-GCM, a fresh random nonce each time). It never changes, so changing the passcode doesn't re-encrypt data.
- The data key is stored only **wrapped**, in three independent slots:
  - **passcode slot**: wrapped by PBKDF2-HMAC-SHA256 (600,000 rounds, random 32-byte salt) of the passcode, computed natively on Android;
  - **recovery slot**: wrapped by a key derived (HKDF) from the 24-word recovery code, which is 256 random bits and can't be guessed;
  - **biometric slot**: held in the Android **Keystore** (StrongBox where available), usable only after a real strong biometric match; adding a fingerprint to the phone invalidates it, and Valey then turns fingerprint unlock off and says why.
- Wrapped slots are kept in `flutter_secure_storage` (Android Keystore backed). Android auto-backup is turned off.

### Local storage
- Sensitive **columns** in the SQLite database are encrypted individually (see the limitation below). Documents are separate encrypted files. Database rows carry no plaintext secrets.
- Deleting data removes rows and records a tombstone (an id and a time, nothing else). Deleting a card also deletes its document files.
- The file picker's cache copies and share-sheet staging files are deleted straight after use and swept at start and unlock.

### Locking and guessing (adversaries A, B)
- The vault locks automatically 20 seconds after Valey leaves the foreground (up to 3 minutes while the file picker or share sheet is open). Locking wipes the data key from memory and **closes every open screen, dialog and bottom sheet**, so nothing sensitive stays visible behind the unlock screen.
- Wrong passcodes are counted in batches of 5; each batch starts a longer wait (1 h, 3 h, 6 h, 12 h, 24 h, 48 h, up to 7 days). The wait is timed with the phone's boot clock, so changing the date doesn't shorten it. Fingerprint and recovery code still work during a wait.
- Optional: erase the vault after 30 wrong passcodes (only available once a backup exists).
- Passcodes must be at least 8 characters and not trivially repetitive.

### Screen and clipboard (adversaries C, D)
- Release builds set `FLAG_SECURE`, which blocks screenshots, screen recording and the app-switcher thumbnail. The app also covers its content when it goes inactive.
- CVV and PIN are hidden until revealed with biometric or device-credential confirmation.
- Copies go to the clipboard flagged as sensitive (hides the Android 13+ preview and asks keyboards not to keep it), and are wiped after 30 seconds, only if the clipboard still holds Valey's copy.
- Expiry reminder notifications say only "A card in your vault expires…". No names or digits, and they're hidden on the lock screen.

### Backup (adversaries E, F, H)
- **Backup file.** "Save a backup file" writes the same encrypted backup as the Drive one into a single `.valeybackup` file and hands it to Android's share sheet. Nothing is stored by Valey; where the file goes is the user's choice. It is only as strong as the passcode (anyone holding the file can guess passcodes offline), and importing it asks for that passcode even on an unlocked vault. The container is parsed defensively: unknown names, truncated or oversized files are refused.
- Backups are encrypted on the phone before upload. They go to the hidden **app-data folder** of the user's Google Drive, with the narrowest Drive permission (`drive.appdata`). Traffic uses TLS to Google.
- Signing in to Google only *downloads* the encrypted backup. It takes the passcode or recovery code to open it.
- Valey asks for the internet permission only for this, and its own code only talks to Google. The permission also lets ML Kit send metrics (see Supply chain).

### Hostile input (adversary G)
- Attachments are accepted by their real content (PDF, PNG, JPEG), not their name, and limited to 25 MB.
- File names from a backup are validated before touching disk; key-derivation settings from a backup are bounded; downloaded manifests are parsed defensively.

### Supply chain (adversary I)
- Valey adds no analytics or ad SDKs. Its own network libraries are limited to Google sign-in and plain HTTPS requests.
- The text-recognition model for card scanning is **bundled**, and recognition runs on the phone: card images and the text read from them are not sent anywhere. ML Kit is closed source and does send Google [usage and performance metrics](https://developers.google.com/ml-kit/android-data-disclosure) (device and app details, identifiers for the installation, timings, error codes). Valey doesn't switch this off.
- Releases are built by CI from tagged source and published with checksums (see [RELEASING.md](RELEASING.md)).

## What Valey does **not** protect against

Please read this part.

- **A compromised phone.** Root access with runtime hooking, malware with accessibility control, a malicious keyboard that logs the passcode, or a screen-reading overlay can see data while Valey is unlocked. Android's own security is the foundation.
- **Someone who knows or watches your passcode**, or can coerce you to unlock it.
- **A weak passcode.** The backup contains a copy of the data key wrapped under the passcode, so anyone with the backup files can guess passcodes offline (600,000 rounds per guess slows them but doesn't stop a short passcode). **Use a long, unique passcode.** The recovery code can't be guessed.
- **Losing both the passcode and the recovery code.** There is no reset and no back door, by design. Your data can't be recovered.
- **Metadata that isn't encrypted on the phone.** Only the sensitive columns are encrypted in the local database. These are stored in the clear, protected only by Android's app sandbox and file-based encryption: bank house names, card nicknames, tags and helpline numbers, colours, card type and network, expiry month and year, document titles and categories, and creation times. A phone image taken by a forensic tool with the user's screen lock defeated would show them. (The *backup* encrypts all of it; only counts and the date are readable in a backup.)
- **Memory remnants.** Decrypted data lives in app memory while unlocked. Dart doesn't let Valey reliably erase every copy, so a memory dump of a running, unlocked app may show recent secrets. The PDF viewer keeps the decrypted file in anonymous memory (or, as a fallback, a file deleted the instant it is opened).
- **Android versions before 13** don't offer the sensitive-clipboard flag, so a clipboard-history keyboard might keep a copied number for the 30 seconds it's there.
- **Debug builds** allow screenshots and are not for real data.
- **Backup metadata.** Someone with the backup files can see that a Valey backup exists, when it was made, how many cards/banks/documents it holds and the sizes of documents.
- **Google sees that you use Valey** (the hidden app-data folder exists in your Drive) and when you back up.

## Known gaps and planned improvements

- Encrypt the whole local database (for example with SQLCipher) so the metadata above is protected too.
- Argon2id instead of PBKDF2 for the passcode.
- An independent code and crypto review before a 1.0 release.
- A build for stores that don't allow Google's libraries (F-Droid), backing up to a user-chosen folder instead and typing cards in or using a different recognition engine.
- Reproducible builds, so anyone can check that a release matches the source.
