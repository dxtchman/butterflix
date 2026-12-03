package com.andy.butterflix

import android.app.UiModeManager
import android.content.Context
import android.content.res.Configuration
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Lets the Flutter side ask whether it is running on a TV (Android TV,
        // Google TV, Fire TV), to switch to remote-friendly player controls.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "butterflix/device").setMethodCallHandler { call, result ->
            when (call.method) {
                "isTv" -> {
                    val ui = getSystemService(Context.UI_MODE_SERVICE) as UiModeManager
                    result.success(ui.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION)
                }
                else -> result.notImplemented()
            }
        }
    }
}
