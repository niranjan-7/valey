# Valey v0.2 beta: bug log (UI test pass 1)

Logged only, nothing fixed. Found by driving the debug build of `main` (`3a4d971`,
package `io.github.niranjan_7.valey`) on an Android 17 emulator (Pixel 10 Pro XL
profile, no fingerprint hardware). Severity is a first guess.

Each entry says "re-check on phone" where an emulator may behave differently.

## Fix status (branch `fix/v0.2-ui-bugs`)

Fixed in code; `flutter analyze` and `flutter test` pass. Not yet re-checked on an emulator or phone.

- **N8:** sign-in and attach errors in the card sheet now show in a dialog.
- **N1:** common words and straight runs ("password", "12345678") are rejected for new passcodes and export passwords.
- **N3:** delete, copy and add buttons are labelled; copy icons on logins are full-size buttons.
- **N7:** deleting a login or account asks first.
- **N10:** the export dialog shows why a password is refused (the old message was hidden behind the sheet), then progress and a result; the file keeps its `.cardvault` name.
- **N4, N5, N6:** helpline validated; T-PIN masked, empty fields show errors; singular counts.
- **N9:** clearer CVV error, required fields marked, network on its own row, a hand-picked colour is kept when linking a bank.
- **Info items:** not changed; they need a decision.

## High

**N8. Card sheet: Edit card, CVV and PIN reveal do nothing on a phone with no screen lock.**
The code does show a snackbar ("Set a screen lock...") but it renders behind the
modal bottom sheet, so the user sees a button that does nothing. With a device PIN
set, the system prompt appears and everything works.
Repro: remove the screen lock, open a card, tap Edit card, CVV, or the CVV chip.
Code: `lib/features/cards/widgets/card_detail_drawer.dart` (`_showAuthMessage`).

## Medium

**N1. Weak passcodes are accepted.** "password" passes; the rules only check length 8+ and repetition.
**N3. Bank detail: icon buttons have no accessible labels.** The "+" buttons, the
delete and copy icons on saved logins and accounts have empty content descriptions.
The copy icons are 42 px (about 15 dp), below the 48 dp minimum.
**N7. Deleting a saved netbanking login (and a bank account) has no confirmation and no undo.**
Deleting a card does confirm, so this is inconsistent.
**N10. Card export gives no feedback.** A 1-character password is accepted. An empty
password silently closes the dialog. After Export, no picker, share sheet, success or
error appeared. Re-check on phone.

## Low

- **N4.** Bank helpline accepts any text ("abc"); dialog helper text is truncated.
- **N5.** Netbanking login dialog: T-PIN is not masked while typing; the label is
  truncated ("(Opti..."); Save with empty username/password does nothing and shows no error.
- **N6.** "1 Logins" (no singular).
- **N9.** Add card: CVV error is just "3-4" and CVV is mandatory but unmarked; network
  dropdown truncates ("MASTER..."); a chosen card style is silently overridden by the
  bank colour when a bank is linked.

## Info

- **N2.** All 24 recovery words are readable through the accessibility tree even though
  screenshots are blocked on that screen.
- Card sheet shows the full card number with no extra confirmation (the list masks it).
  Probably intended; decide.
- Settings says "Open source, no tracking, licenses", while the landing page
  deliberately avoids "open source". Keep the two consistent.
- Pressing Android back twice from home locks the vault with no hint.

## Not yet tested (needs a real phone or a longer pass)

- Fingerprint enrol / unlock, key invalidation when fingerprints change.
- **Wrong-passcode lockout schedule** (5 tries then 1 h, ...). It could not be tested
  reliably here: PBKDF2 takes about 3 s on the emulator and my first attempt ran against
  an old package. Please verify on a phone, it is the main brute-force defence.
- Forgot-passcode recovery with the 24 words; Make a new recovery code (completion).
- Google Drive backup and restore; `.valeybackup` file export/import.
- Auto-lock delay options and actual lock after leaving the app.
- Proofs: attach PDF/image, open, delete; Radar with real expiring cards; notifications.
- Card scanning (camera / ML Kit); Lost wallet with cards; long-press quick actions;
  swipe actions; large font sizes; rotation; TalkBack end to end.
- Landing page is covered separately (see PLAN.md section 11c).

## Test notes

- An earlier part of this pass ran against a stale package (`com.valey.valey`) left on the
  emulator; those results were discarded. Everything above was re-confirmed on
  `io.github.niranjan_7.valey`.
- Several tap misses during testing were harness issues (keyboard moving fields), not app bugs.
