# Android Release Signing

Pitaka release APKs must always use the same private signing key. Never sign a release with Android's debug key and never commit the private keystore or passwords.

## One-time key setup

1. Generate a long-lived Android release keystore on a trusted machine (for example, with `keytool -genkeypair -v -keystore pitaka-release.jks -alias pitaka-release -keyalg RSA -keysize 2048 -validity 10000`). Store a secure offline copy. Record the alias and passwords in a password manager.
2. Export the keystore as Base64 without adding line breaks (on Linux, `base64 -w 0 pitaka-release.jks`).
3. Get the SHA-256 certificate fingerprint from `keytool -list -v -keystore pitaka-release.jks -alias pitaka-release`.
4. Add these repository Actions secrets under **Settings → Secrets and variables → Actions**:

   - `ANDROID_KEYSTORE_BASE64` — Base64-encoded keystore file.
   - `ANDROID_KEYSTORE_PASSWORD` — keystore password.
   - `ANDROID_KEY_ALIAS` — key alias.
   - `ANDROID_KEY_PASSWORD` — private-key password.
   - `ANDROID_SIGNING_CERT_SHA256` — certificate SHA-256 fingerprint, with or without colons.

The release workflow verifies the APK fingerprint before publishing it. It fails closed if any secret is missing or the APK is signed with a different certificate. The temporary decoded key is removed after the workflow.

## User data transition

The app's **Manage → Backup** action creates an AES-GCM encrypted SQLite snapshot. Choose a passphrase of at least 12 characters and keep it separately from the backup file. On a clean install, use **Manage → Restore** and select the `.pitaka` backup. Restore validates the authenticated file, SQLite integrity, and supported schema before replacing local data.

This feature can only protect data from app versions that contain it. For an existing installation signed by a different, unrecoverable key, first investigate whether its original signing key can be recovered; otherwise do not uninstall until you have a separate, verified way to preserve that installation's local data.

## Existing installations

Android allows an in-place update only when the new APK is signed by a compatible key. Recover the exact private key used by the currently installed release before switching keys. A certificate fingerprint or the old APK alone cannot recreate that private key.

If the old private key cannot be recovered, the new signing key cannot update those installations in place. Users must export their local data from a compatible app version, uninstall the old app, install the newly signed APK, and restore the backup. Do not ask users to uninstall before confirming that the backup can be restored.

## Local release builds

A release build requires the same four environment variables used by Gradle: `ANDROID_KEYSTORE_PATH`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, and `ANDROID_KEY_PASSWORD`. Keep the keystore outside version control; `android/.gitignore` ignores `.jks` and `.keystore` files.
