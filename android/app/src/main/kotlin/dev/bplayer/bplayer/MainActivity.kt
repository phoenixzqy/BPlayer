package dev.bplayer.bplayer

import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : AudioServiceActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        if (!flutterEngine.plugins.has(MediaRoutePlugin::class.java)) {
            flutterEngine.plugins.add(MediaRoutePlugin())
        }
        if (!flutterEngine.plugins.has(PlaybackNetworkPlugin::class.java)) {
            flutterEngine.plugins.add(PlaybackNetworkPlugin())
        }
    }
}
