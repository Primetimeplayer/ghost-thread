# GhostThread

GhostThread captures unfinished thoughts and brings them back when the context fits. It runs locally on Android, iOS, desktop and as an installable web app.

## Capture and continue

Save text, a recording or a photo. Continue a thought by editing it or appending a timestamped note. Search with phrases such as “near the coffee shop last week,” “this morning,” and “when charging.” Name approximate places and save context modes in Settings. Pin, tag, archive and link related thoughts.

GhostThread learns locally from Continue, Kill, Snooze and dismissed or ignored suggestions. Foreground suggestions appear in the app. Optional background notifications respect quiet hours, per-thread backoff and daily limits. Android and iOS widgets offer quick capture and show private previews by default. See [desktop and mobile automation](docs/automation.md) and [watch setup](docs/watch.md).

## Privacy and offline use

- There are no accounts, application servers, analytics SDKs, CDN assets or app-managed model downloads. Search uses bundled signed hashing. The PWA needs one successful load from its origin to cache the app.
- Hive data and attachments are encrypted on-device. Native platforms keep the key in their credential store. On the web, IndexedDB holds a non-extractable WebCrypto wrapping key. The Hive key is unwrapped in app memory, so code running on the app's origin can access it. Use a dedicated secure origin. Clearing site data removes both records and key material.
- The first launch upgrades v1 storage in place. If the browser displays a storage message during the upgrade, close any other GhostThread tabs and reload.
- Android system and device-transfer backup exclude app data. iOS excludes private storage, exports and backups from iCloud backup. Location is off for new installations and requested from Settings. Phones store only six-character geohashes and cache fixes for 15 minutes. Browser location is unavailable.
- The microphone stores AAC/M4A on native platforms and WAV on the web. Android API 33 and later can transcribe a recording with an installed on-device recognizer. iOS uses on-device file recognition when the OS and language support it. Audio remains available when transcription is unavailable. Web capture records audio only. Imported photos are compressed and reconstructed from pixels to discard metadata.
- JSON and Markdown exports are readable when left unencrypted. Obsidian ZIPs contain one Markdown file per thought plus attachments. The passphrase option encrypts the ZIP with AES-256-GCM. Encrypted backups include recordings, photos and settings.
- Device sync is off until enabled. Pair your own devices with a five-minute QR invitation and an authenticated response. Transfer a `.ghostsync` file or explicitly start a same-network session from Settings → Sync. The Android release requests `INTERNET` because Android requires it for local TCP sockets. GhostThread opens LAN sockets only while a user-started session is active. Discovery uses DNS-SD on Android and Bonjour on Apple platforms. Direct private IPv4 address entry also works where multicast discovery is unavailable. Browser sync uses encrypted files.
- Private share files and QR codes are optional. Encrypt to a passphrase or a paired recipient. Large attachments use the encrypted file option.

## Build and test

Use Flutter 3.50.1 with Dart 3.14. Android builds need JDK 21, the Android SDK 37 platform and the NDK selected by Flutter. iOS and macOS require Xcode. Windows requires the Visual Studio C++ desktop toolchain. Linux requires Clang, CMake, Ninja, GTK 3, libsecret, GStreamer development libraries, AppIndicator and Keybinder.

On Linux, the private storage key requires a running Secret Service. The system-wide keyboard shortcut requires X11. macOS can include the last active app's name in device context.

```sh
flutter pub get
dart format --set-exit-if-changed .
flutter analyze
flutter test
flutter build apk --release
flutter build appbundle --release
flutter build web --release --no-web-resources-cdn
flutter build ios --release --no-codesign
flutter build macos --release
flutter build windows --release
flutter build linux --release
```

Serve the web build from a secure origin. Configure the Android release signer with the ignored `android/key.properties` file containing `storeFile`, `storePassword`, `keyAlias` and `keyPassword`. The build logs a warning and uses the debug key when that file is missing. For signed Apple builds, configure the App Group and companion targets in Xcode. The [v2 test plan](docs/v2-test-plan.md) records verification and device coverage.
