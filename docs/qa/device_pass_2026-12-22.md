# Valey v0.2.0 device pass, 2026-12-22

**Verdict: not ready for a public release yet.**

Device: OnePlus 15 (CPH2745). Build: release APK from `fix/backup-name-scan-tilt`,
debug-signed, installed on a fresh test vault. Driven over adb.

## Fixed in this pass

| Bug | What was wrong | Checked on the phone |
|---|---|---|
| Card scanning failed in release builds | R8 removed parts of ML Kit, so recognition threw a `NullPointerException` | A test card photo now fills number, expiry and name |
| Photo scan button stayed disabled (N11) | Only one error type was caught | A broken image shows a message and the buttons stay usable |
| Tilt sensor restarted in the background (N12) | Any state but `paused` or `inactive` restarted it | Sensor unregisters on Home and on exit, and stays off |
| Backup saved with a random `.bin` name (N14) | File name was not passed to the share sheet | Saves as `valey-backup-<date>.valeybackup` |
| Locked after 20 s in a picker or share sheet | The longer allowance was read after it had been given up | Restore screen survives 35 s in the picker (failed before the fix); backup screen survives 40 s in the share sheet |

## Passed

- Weak and mismatched passcodes rejected; wrong recovery word rejected.
- Backup, uninstall, restore round trip (one card): corrupt file and wrong passcode rejected, correct passcode restored the card.
- Card form: check digit, month range, helpline and required CVV are validated.
- Expired card flagged on Radar.
- Attachment: fake PDF rejected, real PDF attached.
- Card export: weak password rejected, `.cardvault` name correct, cancel reported.
- Auto-lock: still unlocked after 8 s on Home, locked after 26 s.
- One wrong passcode shows tries left; correct passcode then unlocks.
- App content captures as black in screenshots.
- A catalogue bank cannot be added twice.
- Netbanking login validates empty fields, saves, and masks password and T-PIN.

## Found in this pass, then fixed and rechecked

| Problem | Now |
|---|---|
| A one-digit expiry year was saved (`2` as 2002) | Year takes exactly two digits |
| A bank could be added twice by name (N17) | Refused, for custom and catalogue banks |
| No way to delete a bank (N17) | Delete on the bank page, with a confirmation; cards stay, unlinked |
| Empty custom bank name did nothing (N23) | Shows "Enter the bank name" |
| Android Back in Search left the app (N20) | Closes Search first |
| `RECORD_AUDIO` and `READ_EXTERNAL_STORAGE` declared (N29) | Removed from the app's manifest |

The live camera scan and a photo scan were not repeated after the permissions were removed.

## Not tested

- Fingerprint unlock, reveal and re-enrolment.
- Live camera scan of a physical card.
- A reminder actually firing, and reminders after reboot.
- Lockout countdown, and lockout across reboot (not repeated in this pass).
- TalkBack, large text, clipboard wipe.
- The CI-signed release APK.

## Before tagging v0.2.0

1. Merge the fixes above.
2. Run the untested items by hand.
3. Make the repository public, or host downloads elsewhere; the site's links 404 until then.
4. Tag, then install the CI-signed APK and smoke test it, including card scanning.
   It uses a different key from debug builds, so moving to it means uninstalling:
   save a backup file first.
