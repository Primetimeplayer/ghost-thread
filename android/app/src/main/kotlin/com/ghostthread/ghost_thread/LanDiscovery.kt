package com.ghostthread.ghost_thread

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

internal class LanDiscovery(context: Context) {
    private val manager = context.getSystemService(NsdManager::class.java)
    private val main = Handler(Looper.getMainLooper())
    private var publication: NsdManager.RegistrationListener? = null
    private var scan: NsdManager.DiscoveryListener? = null
    private var scanReply: MethodChannel.Result? = null
    private val queue = ArrayDeque<NsdServiceInfo>()
    private val addresses = mutableListOf<Map<String, Any>>()
    private var resolving = false
    private var generation = 0

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "publish" -> {
                val id = call.argument<String>("id")
                val port = call.argument<Int>("port")
                if (id == null || !Regex("^[A-Za-z0-9_-]{22}$").matches(id) ||
                    port == null || port !in 1..65535) {
                    result.error("input", "Invalid local discovery record.", null)
                    return
                }
                stop()
                val listener = object : NsdManager.RegistrationListener {
                    override fun onServiceRegistered(info: NsdServiceInfo) = Unit
                    override fun onServiceUnregistered(info: NsdServiceInfo) = Unit
                    override fun onRegistrationFailed(info: NsdServiceInfo, error: Int) = Unit
                    override fun onUnregistrationFailed(info: NsdServiceInfo, error: Int) = Unit
                }
                publication = listener
                val advert = NsdServiceInfo().apply {
                    serviceName = "gt-$id"
                    serviceType = TYPE
                    setPort(port)
                }
                runCatching { manager.registerService(advert, NsdManager.PROTOCOL_DNS_SD, listener) }
                result.success(null)
            }
            "discover" -> discover(result)
            "stop" -> { stop(); result.success(null) }
            else -> result.notImplemented()
        }
    }

    private fun discover(result: MethodChannel.Result) {
        finishScan()
        val attempt = ++generation
        scanReply = result
        val listener = object : NsdManager.DiscoveryListener {
            override fun onDiscoveryStarted(type: String) = Unit
            override fun onDiscoveryStopped(type: String) = Unit
            override fun onStopDiscoveryFailed(type: String, error: Int) = Unit
            override fun onStartDiscoveryFailed(type: String, error: Int) {
                main.post { if (attempt == generation) finishScan() }
            }
            override fun onServiceLost(info: NsdServiceInfo) = Unit
            override fun onServiceFound(info: NsdServiceInfo) {
                main.post {
                    if (attempt != generation || scan == null || queue.size >= 24 ||
                        !info.serviceName.startsWith("gt-")) return@post
                    queue.addLast(info)
                    resolveNext(attempt)
                }
            }
        }
        scan = listener
        runCatching { manager.discoverServices(TYPE, NsdManager.PROTOCOL_DNS_SD, listener) }
            .onFailure { finishScan() }
        main.postDelayed({ if (attempt == generation) finishScan() }, 3500)
    }

    @Suppress("DEPRECATION")
    private fun resolveNext(attempt: Int) {
        if (resolving || scan == null || queue.isEmpty()) return
        val candidate = queue.removeFirst()
        resolving = true
        val listener = object : NsdManager.ResolveListener {
            override fun onResolveFailed(info: NsdServiceInfo, error: Int) = done(null)
            override fun onServiceResolved(info: NsdServiceInfo) = done(info)
            private fun done(info: NsdServiceInfo?) {
                main.post {
                    if (attempt != generation || scan == null) return@post
                    info?.host?.hostAddress?.let { host ->
                        addresses.add(mapOf(
                            "id" to info.serviceName.removePrefix("gt-"),
                            "address" to host,
                            "port" to info.port,
                        ))
                    }
                    resolving = false
                    resolveNext(attempt)
                }
            }
        }
        runCatching { manager.resolveService(candidate, listener) }.onFailure {
            resolving = false
            resolveNext(attempt)
        }
    }

    private fun finishScan() {
        scan?.let { listener -> runCatching { manager.stopServiceDiscovery(listener) } }
        scan = null
        scanReply?.success(addresses.toList())
        scanReply = null
        queue.clear()
        addresses.clear()
        resolving = false
    }

    fun stop() {
        generation++
        finishScan()
        publication?.let { listener -> runCatching { manager.unregisterService(listener) } }
        publication = null
    }

    private companion object {
        const val TYPE = "_ghostthread._tcp."
    }
}
