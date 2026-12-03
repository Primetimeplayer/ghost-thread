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
