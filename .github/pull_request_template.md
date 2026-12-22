## What and why

<!-- A sentence or two. Link the issue if there is one. -->

## Checklist

- [ ] `flutter analyze` is clean and `flutter test` passes
- [ ] I added or updated tests for the behaviour I changed
- [ ] No real card, bank or personal data appears in code, tests, logs or screenshots
- [ ] Secrets (card numbers, CVV, PINs, passwords, document contents) are never logged, written to plain files, or put in notifications
- [ ] If this touches `lib/core/security/`, `lib/core/backup/`, the database or the Android code, I explained the security reasoning in the description
- [ ] No new network calls or tracking; any new dependency is GPL-compatible and doesn't download binaries at build time
