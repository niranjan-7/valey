# Releasing Valey

Releases are built by GitHub Actions from a tagged commit, signed with the project's release key, and published with checksums. Building on CI also avoids the occasional Windows release-compiler crash (see [CONTRIBUTING.md](../CONTRIBUTING.md)).

## One-time setup

### 1. Create the release signing key

Do this once, on a trusted machine. **The key can never be replaced: Android only installs an update if it's signed with the same key. Lose it and existing users can't update.** Back it up somewhere safe and offline (and separately from the passwords).

```powershell
keytool -genkeypair -v -keystore valey-release.jks -alias valey -keyalg RSA -keysize 4096 -validity 36500
```

The project's key was created on 2026-11-28 and is kept outside the repo; the four GitHub secrets below are already set from it. Copy that folder somewhere offline. Certificate SHA-256: `BB:82:4E:5E:FD:E4:DC:D2:C6:C0:F6:63:5F:64:D6:A7:E9:C5:84:06:50:73:81:0E:A2:EA:2D:7C:C4:45:FD:74`.

Never commit the keystore or its passwords. (`.gitignore` already excludes `*.jks`, `*.keystore` and `android/key.properties`.)

### 2. Give CI the key

In the repository: **Settings → Secrets and variables → Actions**.

Secrets:

| Name | Value |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | the keystore, base64-encoded: `[Convert]::ToBase64String([IO.File]::ReadAllBytes("valey-release.jks"))` |
| `ANDROID_KEYSTORE_PASSWORD` | the store password |
| `ANDROID_KEY_ALIAS` | `valey` |
| `ANDROID_KEY_PASSWORD` | the key password |

Variable (not secret):

| Name | Value |
|---|---|
| `GOOGLE_SERVER_CLIENT_ID` | the Web client ID from [GOOGLE_DRIVE_SETUP.md](GOOGLE_DRIVE_SETUP.md) (leave empty for a build without Drive backup) |

### 3. Register the release key with Google

Get the release key's SHA-1 and add it to an **Android** OAuth client in your Google Cloud project (package `io.github.niranjan_7.valey`):

```powershell
keytool -list -v -keystore valey-release.jks -alias valey
```

## Making a release

1. Update `version:` in `pubspec.yaml` (for example `0.2.0+3`: the part after `+` is the build number and must go up with every release).
2. Make sure `main` is green in CI.
3. Tag and push:
   ```powershell
   git tag v0.2.0
   git push origin v0.2.0
   ```
4. The **Release** workflow builds the APK, signs it, writes `SHA256SUMS.txt`, and creates a GitHub Release with both attached. Check the run on the **Actions** tab.

## Checking a download

Anyone can check that the APK they downloaded is the one the workflow built:

```powershell
Get-FileHash .\valey-0.2.0.apk -Algorithm SHA256
```

and compare with `SHA256SUMS.txt` on the release page. The signing certificate fingerprint should match the one published in the release notes.

For automatic updates from GitHub without Google Play, users can use an app such as Obtainium pointed at this repository's releases.

## Not yet

- **Reproducible builds**, so anyone can rebuild an identical APK from the tag (needed for F-Droid to ship the same signature).
- **F-Droid and Play Store builds.** See [FDROID.md](FDROID.md) for exactly what blocks F-Droid and the plan for a `foss` flavor.
