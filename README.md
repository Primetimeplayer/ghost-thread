# GhostThread

GhostThread captures unfinished thoughts and brings them back when the context fits. It runs locally on Android, iOS and the web.

Capture text, search it, and continue a thought by editing or appending notes. On launch and resume, GhostThread can show a relevant thought with Continue, Snooze and Kill actions. It uses time, battery, device, optional approximate location and locally generated text embeddings. Set a focus in Settings or use recent captures and edits.

## Privacy

Hive data is encrypted on the device. Native installations keep the encryption key in the platform credential store. The web app keeps a non-extractable WebCrypto wrapping key in IndexedDB and unwraps the Hive key in memory. Someone who can run code on the app's origin can use that key. Use a dedicated secure origin and keep an explicit encrypted backup if you need to move your data. Clearing browser site data removes both the records and their key.

Android system backup and device transfer exclude app data. On iOS, GhostThread marks its private storage directories as excluded from iCloud backup. Location is optional and requested in Settings. Stored fixes are six-character geohashes. The app masks thought text in widgets and notifications by default.

GhostThread uses no accounts or hosted application services. Encrypted backups and shares require a passphrase. JSON export produces a readable file on the device. The installed PWA works offline after its first successful load.

## Build

Use Flutter 3.50.1 or later with Dart 3.14 and the target platform's SDK.

```sh
flutter pub get
dart format --set-exit-if-changed .
flutter analyze
flutter test
flutter build apk --release
flutter build appbundle --release
flutter build web --release --no-web-resources-cdn
flutter build ios --release --no-codesign
```

iOS builds require macOS and Xcode. For Android release signing, create the ignored `android/key.properties` with `storeFile`, `storePassword`, `keyAlias` and `keyPassword`. Without it, the release uses the debug key. Serve `build/web` from a secure origin.
