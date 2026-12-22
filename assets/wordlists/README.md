# bip39_english.txt

The standard BIP39 English wordlist (2048 words), used for Valey's 24-word
recovery code.

- Source: the BIP39 specification's `english.txt`, taken from the `bip39`
  Dart package (v1.0.6) rather than adding that package as a dependency.
- SHA-256 (newline-terminated, one word per line):
  `2f5eed53a4727b4bf8880d8f3f199efc90e58503646d9ff8eff3a2ed3b24dbda`
  This matches the published BIP39 `english.txt`. `test/recovery_code_test.dart`
  checks it, so an edited list fails the build.
