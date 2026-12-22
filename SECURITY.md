# Security policy

Valey stores people's card numbers, bank details and passwords, so security reports are taken seriously and handled privately.

## Reporting a vulnerability

**Please don't open a public issue for a security problem.**

Use GitHub's private reporting: on the repository's **Security** tab choose **Report a vulnerability**
(<https://github.com/niranjan-7/valey/security/advisories/new>). That opens a private conversation with the maintainer.

Include, as far as you can:

- what the problem is and what an attacker could do with it,
- the steps to reproduce it (a short description or a test is ideal),
- the Valey version (Security screen or `pubspec.yaml`) and the Android version and phone model,
- whether it needs a rooted phone, an unlocked phone, or access to a Google account.

**Never include real card numbers, passwords or other real personal data in a report.** Test data is all that's needed.

## What to expect

This is a small open-source project run by one person, so these are goals, not guarantees:

- an acknowledgement within about 7 days,
- an assessment and a plan within about 30 days,
- a fix released as soon as it's ready, with credit to you in the release notes if you'd like it,
- coordinated disclosure: please give a reasonable time to fix before publishing details.

## Scope

In scope: the Valey app and its build and release files in this repository, for example:

- a way to read vault data without the passcode, recovery code or biometrics,
- weaknesses in the encryption, key handling, backup format, lock-out or auto-lock,
- data leaking to the clipboard, logs, notifications, screenshots, temporary files or backups,
- the Google Drive backup and restore code,
- a crafted backup, document or image that crashes or compromises the app.

Out of scope (see [the threat model](docs/THREAT_MODEL.md) for why):

- attacks that need a phone that is already compromised (root with runtime hooking, malware with accessibility control, a malicious keyboard),
- someone who knows your passcode, or who can watch you type it,
- weak passcodes chosen by the user,
- problems in Android, Google Play services or other software Valey depends on (report those upstream; do tell us if Valey should work around them),
- denial of service by filling the phone's storage.

## Supported versions

While Valey is pre-1.0, only the latest release gets security fixes.

## Safe harbour

If you act in good faith (you test only on your own devices and accounts, you don't access other people's data, and you report privately), we won't pursue action against you for your research.
