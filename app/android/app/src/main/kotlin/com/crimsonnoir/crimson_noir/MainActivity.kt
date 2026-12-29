package com.crimsonnoir.crimson_noir

import android.app.ActivityManager
import android.content.Context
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
        // Device tier for the Dart side (lib/core/device_tier.dart): API level, RAM, low-RAM flag, ABIs.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "crimson_noir/device").setMethodCallHandler { call, result ->
            when (call.method) {
                "info" -> {
                    val am = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
                    val mi = ActivityManager.MemoryInfo()
                    am.getMemoryInfo(mi)
                    result.success(
                        mapOf(
                            "sdkInt" to Build.VERSION.SDK_INT,
                            "totalMemMb" to (mi.totalMem / (1024L * 1024L)).toInt(),
                            "lowRam" to am.isLowRamDevice,
                            "abis" to Build.SUPPORTED_ABIS.toList(),
                            "cores" to Runtime.getRuntime().availableProcessors(),
                        )
                    )
                }
                else -> result.notImplemented()
            }
        }
        // Flashcard review reminder: only when the system already allows this app's notifications (no new permission).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "crimson_noir/reminder").setMethodCallHandler { call, result ->
            when (call.method) {
                "enabled" -> result.success(ReviewReminderReceiver.enabled(this))
                "schedule" -> {
                    if (ReviewReminderReceiver.enabled(this)) {
                        val at = (call.argument<Number>("at") ?: 0).toLong()
                        ReviewReminderReceiver.schedule(this, at, call.argument<String>("title") ?: "", call.argument<String>("body") ?: "")
                    }
                    result.success(null)
                }
                "cancel" -> {
                    ReviewReminderReceiver.cancel(this)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        // Pronunciation lab: recognise a recorded WAV with the phone's recognizer (Android 13+; FileSpeech.kt).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "crimson_noir/stt_file").setMethodCallHandler { call, result ->
            when (call.method) {
                "recognize" -> FileSpeech.recognize(this, call.argument<String>("path") ?: "", call.argument<String>("lang") ?: "ja-JP", result)
                else -> result.notImplemented()
            }
        }
        // Memory pressure (onTrimMemory) reaches Dart through Flutter's own system channel
        // (WidgetsBindingObserver.didHaveMemoryPressure → lib/core/memory_guard.dart).
    }
}
