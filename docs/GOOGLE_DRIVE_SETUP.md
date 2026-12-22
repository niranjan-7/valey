# Setting up Google Drive backup

Valey's Google Drive backup needs a (free) Google Cloud project, so that Google knows which app is asking for access. **No billing account or card is needed.** Anyone who builds Valey themselves does this once with their own project. It takes about 15 minutes.

Valey asks for exactly one permission, `drive.appdata`: a hidden folder in the user's Drive that only Valey can see. It can't read any of their other files.

## 1. Create the project

1. Go to <https://console.cloud.google.com/> and sign in with the Google account you want to own the project.
2. Top bar → project picker → **New project**. Name it, for example, `Valey backup`. Create it and make sure it's selected.

## 2. Turn on the Drive API

**APIs & Services → Library →** search **Google Drive API → Enable**.

## 3. Set up the consent screen

This is the screen people see when they sign in.

1. **APIs & Services → OAuth consent screen** (shown as **Google Auth Platform** in newer consoles) → **Get started**.
2. App name: `Valey`. Support email: yours.
3. Audience: **External**.
4. Contact email: yours. Accept the policy and create.
5. **Data access → Add or remove scopes** → add `https://www.googleapis.com/auth/drive.appdata` → save.
6. **Audience → Test users** → add your own Google account (and anyone who'll test).

> **Testing vs. production.** While the app is in *Testing*, Google makes sign-ins expire after **7 days**, so backups would keep asking you to sign in again. Once you're happy, press **Publish app** on the Audience page. As far as I know, `drive.appdata` is a "non-sensitive" scope, which needs no Google review before publishing, but check the console's wording when you publish.

## 4. Create the Android client

This ties sign-in to the app's package name and signing key.

1. **APIs & Services → Credentials → Create credentials → OAuth client ID**.
2. Application type: **Android**.
3. Package name: `io.github.niranjan_7.valey`.
4. SHA-1 certificate fingerprint: the one for the key your build is signed with.
   - **Debug builds** (what `flutter run` makes). In PowerShell:
     ```powershell
     keytool -list -v -keystore "$env:USERPROFILE\.android\debug.keystore" -alias androiddebugkey -storepass android -keypass android
     ```
     Copy the `SHA1:` line.
   - **Release builds**: the SHA-1 of your release key. Create a separate Android client for it, because debug and release keys differ. (If you publish through Google Play with Play App Signing, also add the SHA-1 shown in Play Console → App integrity.)
5. Create.

## 5. Create the Web client

Android sign-in needs a **Web application** client too. Its ID is what the app is built with.

1. **Create credentials → OAuth client ID → Application type: Web application**. Name it `Valey server`.
2. No redirect URIs are needed. Create.
3. Copy the **Client ID** (it ends in `.apps.googleusercontent.com`). The client secret isn't needed and must never be put in the app.

## 6. Build Valey with it

Give the Web client ID to the build:

```powershell
flutter run --dart-define=GOOGLE_SERVER_CLIENT_ID=1234567890-abcdefg.apps.googleusercontent.com
flutter build apk --release --dart-define=GOOGLE_SERVER_CLIENT_ID=1234567890-abcdefg.apps.googleusercontent.com
```

Without it, Valey still works; the Backup screen just says that Google backup isn't set up in this build, and "Restore from Google Drive" is hidden.

## If sign-in fails

| What you see | Usual cause |
|---|---|
| "Google sign-in isn't set up correctly for this build" | The Android client's package name or SHA-1 doesn't match the key the app was signed with, or the Web client ID is missing or wrong. |
| Sign-in works for a week, then asks again | The consent screen is still in *Testing*. Publish it. |
| "Google didn't allow Valey to use Drive" | The Drive API isn't enabled, or the `drive.appdata` scope wasn't added to the consent screen. |
| Account isn't allowed to sign in | While in *Testing*, only listed test users can sign in. |

## What is stored in Drive

Per backup, a few files in the hidden app-data folder:

- `valey-manifest-<time>.json`: your vault data **encrypted** with your vault key, plus two wrapped copies of that key: one that your passcode opens, and one that your 24-word recovery code opens. Only counts and the date are readable without a key. The last 7 are kept.
- `doc-<id>.enc`: each attached document, already encrypted on your phone.

Valey never sends your passcode or recovery code anywhere.

### One thing to know about the passcode

Anyone who gets hold of the backup files (for example by taking over your Google account) can try passcodes against them offline, at their own speed. Valey slows that down with a deliberately expensive key derivation (600,000 rounds), but a short or common passcode is still weak. **Use a long, unique passcode.** The recovery code can't be guessed (it's 256 random bits), but treat it like a password too.
