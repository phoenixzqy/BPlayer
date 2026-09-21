package dev.bplayer.bplayer

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.os.Build
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodChannel

/** Engine-owned: querying continues after the Activity moves to the background. */
class MediaRoutePlugin : FlutterPlugin {
    private var channel: MethodChannel? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val manager = binding.applicationContext
            .getSystemService(Context.AUDIO_SERVICE) as AudioManager
        channel = MethodChannel(binding.binaryMessenger, "dev.bplayer/media_route").also {
            it.setMethodCallHandler { call, result ->
                if (call.method != "mediaRoute") {
                    result.notImplemented()
                } else if (Build.VERSION.SDK_INT < 33) {
                    result.success(null)
                } else {
                    try {
                        // This is anticipated USAGE_MEDIA routing, not the connected
                        // device inventory. Check both content types because libmpv's
                        // AudioTrack and our speech focus request can differ.
                        fun route(content: Int): Set<String> {
                            val attributes = AudioAttributes.Builder()
                                .setUsage(AudioAttributes.USAGE_MEDIA)
                                .setContentType(content)
                                .build()
                            val devices = manager.getAudioDevicesForAttributes(attributes)
                            if (devices.size != 1) return emptySet()
                            return devices.map { device ->
                                    val address = device.address
                                    val identity = when (device.type) {
                                        AudioDeviceInfo.TYPE_WIRED_HEADSET,
                                        AudioDeviceInfo.TYPE_WIRED_HEADPHONES -> "jack"
                                        else -> address.ifEmpty { "id:${device.id}" }
                                    }
                                    "${device.type}:$identity"
                                }.toSet()
                        }
                        val music = route(AudioAttributes.CONTENT_TYPE_MUSIC)
                        val speech = route(AudioAttributes.CONTENT_TYPE_SPEECH)
                        // Different/duplicated/unknown routes are never resume evidence.
                        val routes = if (music == speech) music else emptySet()
                        val externalTypes = setOf(
                            AudioDeviceInfo.TYPE_WIRED_HEADSET,
                            AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
                            AudioDeviceInfo.TYPE_BLUETOOTH_A2DP,
                            AudioDeviceInfo.TYPE_BLUETOOTH_SCO,
                            AudioDeviceInfo.TYPE_BLE_HEADSET,
                            AudioDeviceInfo.TYPE_BLE_SPEAKER,
                            AudioDeviceInfo.TYPE_USB_HEADSET,
                            AudioDeviceInfo.TYPE_USB_DEVICE,
                            AudioDeviceInfo.TYPE_HEARING_AID,
                        )
                        result.success(routes.filter {
                            it.substringBefore(':').toInt() in externalTypes
                        })
                    } catch (error: Exception) {
                        result.error("route_query_failed", "Media route query failed", null)
                    }
                }
            }
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
    }
}
