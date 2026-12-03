package com.ghostthread.ghost_thread

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val speech = OfflineSpeech(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ghostthread/offline_speech")
            .setMethodCallHandler { call, result ->
                if (call.method == "transcribe") speech.transcribe(call.arguments as? String, result)
                else result.notImplemented()
            }
    }
}
