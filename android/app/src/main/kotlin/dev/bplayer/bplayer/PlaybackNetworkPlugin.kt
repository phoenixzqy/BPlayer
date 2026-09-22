package dev.bplayer.bplayer

import android.content.Context
import android.net.wifi.WifiManager
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodChannel

class PlaybackNetworkPlugin : FlutterPlugin {
    private var channel: MethodChannel? = null
    private var wifiLock: WifiManager.WifiLock? = null

    @Suppress("DEPRECATION")
    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val manager = binding.applicationContext
            .getSystemService(Context.WIFI_SERVICE) as WifiManager
        wifiLock = manager.createWifiLock(
            WifiManager.WIFI_MODE_FULL,
            "BPlayer:streaming",
        ).apply {
            setReferenceCounted(false)
        }
        channel = MethodChannel(
            binding.binaryMessenger,
            "dev.bplayer/playback_network",
        ).also { methodChannel ->
            methodChannel.setMethodCallHandler { call, result ->
                if (call.method != "setStreamingActive") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val active = call.arguments as? Boolean
                if (active == null) {
                    result.error("invalid_argument", "Streaming state must be boolean", null)
                    return@setMethodCallHandler
                }
                try {
                    val lock = wifiLock ?: error("Playback network lock is unavailable")
                    if (active && !lock.isHeld) {
                        lock.acquire()
                    } else if (!active && lock.isHeld) {
                        lock.release()
                    }
                    result.success(null)
                } catch (error: RuntimeException) {
                    result.error("wifi_lock_failed", "Unable to update streaming Wi-Fi lock", null)
                }
            }
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        wifiLock?.let { if (it.isHeld) it.release() }
        wifiLock = null
    }
}
