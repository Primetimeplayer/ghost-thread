package com.ghostthread.ghost_thread

import android.app.Activity
import android.content.Intent
import android.graphics.BitmapFactory
import android.os.Bundle
import com.google.zxing.BarcodeFormat
import com.google.zxing.BinaryBitmap
import com.google.zxing.DecodeHintType
import com.google.zxing.MultiFormatReader
import com.google.zxing.RGBLuminanceSource
import com.google.zxing.common.HybridBinarizer
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val pendingInputs = ArrayDeque<Map<String, String>>()
    private var automation: MethodChannel? = null
    private var automationReady = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) acceptIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        acceptIntent(intent)
    }

    private fun acceptIntent(intent: Intent?) {
        if (intent == null) return
        val input = when (intent.action) {
            Intent.ACTION_VIEW -> intent.dataString?.takeIf { it.length <= 20_000 }
                ?.let { mapOf("type" to "link", "value" to it) }
            Intent.ACTION_SEND, "com.ghostthread.ghost_thread.CAPTURE" ->
                intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()?.takeIf { it.length <= 4_000 }
                    ?.let { mapOf("type" to "share", "value" to it) }
            else -> null
        }
        if (input != null) {
            if (automationReady) automation?.invokeMethod("receive", input)
            else if (pendingInputs.size < 8) pendingInputs.addLast(input)
        }
    }

    private var fileReply: MethodChannel.Result? = null
    private var fileLimit = 0
    private val openDocument = 4371

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        automation = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ghostthread/automation")
        automation?.setMethodCallHandler { call, result ->
            if (call.method == "pending") {
                automationReady = true
                result.success(pendingInputs.toList())
                pendingInputs.clear()
            } else {
                result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ghostthread/qr")
            .setMethodCallHandler { call, result ->
                val data = call.arguments as? ByteArray
                if (call.method != "scan" || data == null || data.size > 8_000_000) {
                    result.notImplemented()
                } else {
                    Thread {
                        val decoded = runCatching {
                            val image = BitmapFactory.decodeByteArray(data, 0, data.size)
                                ?: return@runCatching null
                            if (image.width.toLong() * image.height > 4_000_000) {
                                image.recycle()
                                return@runCatching null
                            }
                            try {
                                val pixels = IntArray(image.width * image.height)
                                image.getPixels(pixels, 0, image.width, 0, 0, image.width, image.height)
                                val source = RGBLuminanceSource(image.width, image.height, pixels)
                                MultiFormatReader().decode(BinaryBitmap(HybridBinarizer(source)),
                                    mapOf(DecodeHintType.POSSIBLE_FORMATS to listOf(BarcodeFormat.QR_CODE))).text
                            } finally {
                                image.recycle()
                            }
                        }.getOrNull()
                        runOnUiThread { result.success(decoded) }
                    }.start()
                }
            }
        val lan = LanDiscovery(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ghostthread/lan_discovery")
            .setMethodCallHandler(lan::handle)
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
