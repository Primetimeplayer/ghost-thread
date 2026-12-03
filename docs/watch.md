# Watch quick capture

Accept paired-watch captures in GhostThread Settings. The phone writes each incoming thought using its watch-generated ID, so a duplicate delivery cannot create a second thought.

## Apple Watch

Open `ios/Runner.xcworkspace` in Xcode. Select a development team for Runner, GhostThreadWidget, GhostThreadWatch and GhostThreadWatchWidget. Register the `group.com.ghostthread.ghostThread` App Group and enable it for Runner and the phone widget. For local builds under a different organization, change the bundle identifiers, App Group and companion bundle identifier together.

Run the Runner scheme with a connected iPhone and paired Apple Watch. Install the watch app from the Watch app if auto-install is disabled, then add the Capture thought complication. Send a quick text and record voice. WatchConnectivity can queue transfers while the phone is unavailable. The phone saves audio before attempting a transcript with its on-device speech recognizer. Grant phone speech permission through an explicit phone voice capture for watch transcription. A watch recording is limited to one minute.

## Wear OS

Build with JDK 21, Flutter 3.50.1, Android SDK 37 and a signed phone/watch pair with the same application ID and signing key. Wear support is an optional Android build. Run one Android build with Flutter to generate the Gradle wrapper, then run:

```sh
cd android
./gradlew -PwithWear=true :app:assembleDebug :wear:assembleDebug
```

Install the phone APK on Android and the Wear APK on the watch. Add the Capture thought Tile. The watch uses the Wearable Data Layer with a nearby-node check on both devices. Dictation requires Android API 31+ and an installed on-device recognizer. If recognition is unavailable, the text entry remains available.

Record platform build and device checks in the v2 test plan.
