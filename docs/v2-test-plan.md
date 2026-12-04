# GhostThread v2 test plan

Use synthetic thoughts on an Android emulator or device, an iOS simulator or device, and a clean browser profile. Use the same application ID and signing key for the Android upgrade. Schedule background checks outside quiet hours and leave two hours between background notification tests, or use a new profile for an independent case.

| Check | How to verify |
| --- | --- |
| Text and edit history | Capture text and tap Continue. Edit the body, append a note and restart. Confirm the current text and timestamped history. |
| Voice | Record with an on-device recognizer installed. In airplane mode, verify the recording plays and any transcript appears. Repeat with recognition unavailable and verify that the recording is saved and the offline status appears. |
| Photo | Capture a camera photo and choose a gallery photo. Verify list and detail thumbnails. Inspect the exported JPEG for the absence of EXIF location. |
| Background | Enable notifications and leave the app. Run the WorkManager task or wait for the OS to run it. Check the daily limit, quiet hours and the absence of an OS notification during foreground resurfacing. |
| Notification actions | Close the app. Use Snooze and Kill from separate notifications. Verify the app remains closed and each outcome is persisted. Continue should open the correct editor. |
| Widgets | Place small, medium and large widgets. Capture and kill a thought. Confirm updates and test Continue, Kill and the microphone link. Turn preview privacy on and confirm the generic message. |
| Search and organization | Test “this morning,” “when charging,” and a named place with “last week.” Apply a tag, archive a thread and confirm a reciprocal link. Trigger a saved context mode. |
| Export | Export an Obsidian ZIP and inspect Markdown front matter, wikilinks and attachments. Encrypt another ZIP and unlock it with the original passphrase. |
| Sync | Pair two devices from Settings → Sync. Exchange a `.ghostsync` file. Start LAN sessions on both, find the peer, and repeat with conflicting edits, appended notes, a kill and a permanent deletion. Unpair and verify that a new transfer is rejected. |
| Shared thoughts | Import a passphrase share and a paired-key share. Scan the segments of a multi-QR share out of order. Verify the resulting thought and attachments. |
| Upgrade | Install v1, save several distinct thoughts, change settings, and install v2 over it. Verify the original IDs and text, inspect the encrypted Hive files and check that the legacy boxes have been removed. Restart and verify the data again. |
| PWA | Load from a fresh origin, wait for the service worker cache, create a thought, then reload with the browser offline. Confirm that browsing, search, capture and reopen work without external requests. |
| Desktop and watch | Test tray and global shortcut with another app focused. Exercise watch text, offline voice where available and the complication or Tile. Follow [watch setup](watch.md). |

## Android release checks

Check the merged release manifest and packaged APK for coarse location, `allowBackup="false"` and the LAN socket permission. Run `flutter pub deps` and look for SDKs that collect data. Inspect the web bundle for external URLs and verify its live requests from a fresh cache.

## v2.0.0 verification

The build host used Flutter 3.50.1, Dart 3.14.0, JDK 21, Android SDK 37 and Linux x64.

| Check | Result | Evidence |
| --- | --- | --- |
| `flutter pub get` | PASS | Dependencies resolved. |
| `dart format --set-exit-if-changed .` | PASS | 80 Dart files, zero changes. |
| `flutter analyze` | PASS | Zero issues. |
| `flutter test` | PASS | 60 new tests, including 27 context-search cases, encrypted migration and two local sync peers over a real loopback socket. |
| `flutter build apk --release` | PASS | APK version `2.0.0+2`, debug-signed because no release keystore was supplied. |
| `flutter build appbundle --release` | PASS | 62,865,501-byte App Bundle, validated as a ZIP archive. |
| `flutter build web --release --no-web-resources-cdn` | PASS | Production PWA. |
| `flutter build linux --release` | PASS | Linux x64 release bundle. |
| `./gradlew -PwithWear=true :wear:assembleDebug` | PASS | Wear OS debug APK with the capture Tile. |
| `./gradlew -PwithWear=true :app:compileReleaseKotlin` | PASS | Optional Wear capture receiver compiled in the Android phone app. |
| iOS, macOS, watchOS and Windows builds | NOT RUN (no toolchain) | This is a Linux host without Xcode or Visual Studio. |
| Source and dependency privacy | PASS | Only optional LAN sync uses Dart sockets. App source has no HTTP calls. `flutter pub deps` lists transitive `http` support in general-purpose libraries, with no telemetry SDKs identified. |
| Merged and packaged Android release manifest | PASS | Coarse location only, `allowBackup="false"`, and both sets of backup exclusions. `INTERNET` is required for opt-in LAN sockets. |
| Web origins and cache | PASS | The bundle contains inert framework and license URLs. Chromium observed zero external requests. It cached CanvasKit, fonts and the recorder worklet, then reloaded and saved a thought offline. |
| PWA capture, editing and export | PASS | New text, Continue, a timestamped note, context search, a simulated microphone recording and playback, and photo import. The exported Markdown ZIP contained JPEG and WAV attachments. |
| PWA pairing and file sync | PASS | Paired two isolated Chromium profiles with an invitation and response. Exported an encrypted `.ghostsync` file and imported it into the receiving profile. |
| v1 to v2 PWA upgrade | PASS | Created two thoughts in the served v1 build and upgraded the same origin. v2 preserved both IDs and texts, removed the plaintext stores, and persisted encrypted records across another reload. Verified the IndexedDB wrapping key could not be exported. |
| Android device upgrade, camera, background notifications and widgets | NOT RUN (no device or emulator) | ADB listed no devices and the host exposes no KVM. The native Hive migration passed with an on-disk v1 fixture. |
| Two-device mobile LAN discovery, notification actions and watch capture | NOT RUN (no device or simulator) | Protocol and loopback tests covered pairing, authenticated transfers, conflicted edits, notes and tombstones. Device discovery, notification actions and watch delivery require a device or simulator. |
| Desktop tray, global shortcut and OS notifications | NOT RUN (no desktop session) | The Linux release bundle built in the headless shell. |

The v1 comparison APK was 54,103,495 bytes (51.60 MiB). The v2 APK is 63,189,782 bytes (60.26 MiB), an increase of 9,086,287 bytes (8.67 MiB, 16.8%). To build the v1 comparison, the detached `4a940ac` checkout needed a local `compileSdk` change from 36 to 37 for its existing AndroidX dependencies.
