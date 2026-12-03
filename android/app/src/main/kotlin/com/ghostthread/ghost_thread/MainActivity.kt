package com.ghostthread.ghost_thread

import android.app.Activity
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var fileReply: MethodChannel.Result? = null
    private var fileLimit = 0
    private val openDocument = 4371

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val speech = OfflineSpeech(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ghostthread/offline_speech")
            .setMethodCallHandler { call, result ->
                if (call.method == "transcribe") speech.transcribe(call.arguments as? String, result)
                else result.notImplemented()
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ghostthread/files")
            .setMethodCallHandler { call, result ->
                val limit = call.arguments as? Int
                if (call.method != "open" || limit == null) {
                    result.notImplemented()
                } else if (fileReply != null) {
                    result.error("busy", "A file picker is already open.", null)
                } else {
                    fileReply = result
                    fileLimit = limit.coerceIn(1, 96 * 1024 * 1024)
                    try {
                        startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                        }, openDocument)
                    } catch (_: Exception) {
                        fileReply = null
                        result.error("picker", "No document picker is available.", null)
                    }
                }
            }
    }

    @Deprecated("Document picker result is dispatched by Android.")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != openDocument) return
        val reply = fileReply ?: return
        val limit = fileLimit
        fileReply = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            reply.success(null)
            return
        }
        Thread {
            try {
                val bytes = contentResolver.openInputStream(uri)?.use { input ->
                    val output = java.io.ByteArrayOutputStream()
                    val buffer = ByteArray(32 * 1024)
                    while (true) {
                        val count = input.read(buffer)
                        if (count < 0) break
                        if (output.size() + count > limit) error("File too large")
                        output.write(buffer, 0, count)
                    }
                    output.toByteArray()
                }
                runOnUiThread { reply.success(bytes) }
            } catch (_: Exception) {
                runOnUiThread { reply.error("read", "Could not read the selected file.", null) }
            }
        }.start()
    }
}
