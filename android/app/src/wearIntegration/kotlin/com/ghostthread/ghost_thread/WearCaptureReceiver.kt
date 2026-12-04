package com.ghostthread.ghost_thread

import android.os.Handler
import android.os.Looper
import com.google.android.gms.tasks.Tasks
import com.google.android.gms.wearable.MessageEvent
import com.google.android.gms.wearable.Wearable
import com.google.android.gms.wearable.WearableListenerService
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import org.json.JSONObject

class WearCaptureReceiver : WearableListenerService() {
    override fun onMessageReceived(event: MessageEvent) {
        if (event.path != "/ghostthread/capture/v2" || event.data.size !in 1..16000) return
        val nearby = runCatching { Tasks.await(Wearable.getNodeClient(this).connectedNodes, 2, TimeUnit.SECONDS) }
            .getOrNull()?.any { it.id == event.sourceNodeId && it.isNearby } == true
        if (!nearby) return

        val data = runCatching { JSONObject(event.data.toString(Charsets.UTF_8)) }.getOrNull() ?: return
        val input = mapOf("id" to data.optString("id"), "text" to data.optString("text"))
        val main = Handler(Looper.getMainLooper())
        val done = CountDownLatch(1)
        main.post {
            val context = applicationContext
            val loader = FlutterInjector.instance().flutterLoader()
            loader.startInitialization(context)
            loader.ensureInitializationComplete(context, null)
            val engine = FlutterEngine(context)
            val inbox = MethodChannel(engine.dartExecutor.binaryMessenger, "ghostthread/watch_inbox")
            val close = Runnable { engine.destroy(); done.countDown() }
            inbox.setMethodCallHandler { call, result ->
                when (call.method) {
                    "delivery" -> result.success(input)
                    "finished" -> {
                        result.success(null)
                        main.removeCallbacks(close)
                        main.post(close)
                    }
                    else -> result.notImplemented()
                }
            }
            main.postDelayed(close, 15_000)
            engine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "watchInbox"))
        }
        done.await(15, TimeUnit.SECONDS)
    }
}
