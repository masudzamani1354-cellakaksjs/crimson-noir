package com.crimsonnoir.crimson_noir

import android.graphics.Rect
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Keeps the writing canvas clear of Android's back / home gestures: the Dart side sends the canvas
 * rectangle (physical pixels) and we register it as a system-gesture exclusion area (Android 10+).
 */
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "crimson_noir/gestures").setMethodCallHandler { call, result ->
            when (call.method) {
                "setExclusion" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        val list = (call.arguments as? List<*>)?.mapNotNull { r ->
                            (r as? List<*>)?.let {
                                Rect((it[0] as Number).toInt(), (it[1] as Number).toInt(), (it[2] as Number).toInt(), (it[3] as Number).toInt())
                            }
                        } ?: emptyList()
                        window.decorView.systemGestureExclusionRects = list
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }
}
