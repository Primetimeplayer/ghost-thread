# Automating GhostThread

Automation opens a draft for you to review and save. GhostThread accepts up to 4,000 UTF-16 code units of text and up to 20 tags. It removes control characters and normalizes tags to lowercase.

## Deep links

Use `ghostthread://capture?text=Plan%20the%20trip&tags=travel%2Cplanning`. Percent-encode the text and comma-separated tags. `ghostthread://capture` opens an empty draft. Avoid putting private text in a URL passed through a third-party service or shared clipboard history.

## Android and Tasker

Select GhostThread in the Android text share sheet. In Tasker, use **Send Intent** with action `com.ghostthread.ghost_thread.CAPTURE`, category `android.intent.category.DEFAULT`, package `com.ghostthread.ghost_thread`, class `com.ghostthread.ghost_thread.MainActivity`, target **Activity**, and a string extra named `android.intent.extra.TEXT`.

```sh
adb shell am start -n com.ghostthread.ghost_thread/.MainActivity \
  -a com.ghostthread.ghost_thread.CAPTURE \
  --es android.intent.extra.TEXT 'Remember this'
```

## iOS Shortcuts

In Shortcuts, look under **GhostThread** for **Capture thought** and **Show relevant thoughts**. The first opens a draft with the supplied text. The second runs the local relevance check immediately.

## Desktop quick capture

Click the tray icon or use Ctrl+Shift+G on Windows or X11 Linux, and Cmd+Shift+G on macOS. The shortcut can be disabled in Settings. On Linux, tray visibility depends on the desktop shell. The global shortcut needs X11.
