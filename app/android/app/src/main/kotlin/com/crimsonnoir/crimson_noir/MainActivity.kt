package com.crimsonnoir.crimson_noir

import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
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
    private var notifyChannel: MethodChannel? = null
    private var mediaChannel: MethodChannel? = null
    private var launchRoute: String? = null
    private var permResult: MethodChannel.Result? = null

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        intent.getStringExtra(SectionNotify.EXTRA_ROUTE)?.let { notifyChannel?.invokeMethod("open", it) }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 7101) {
            permResult?.success(grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED)
            permResult = null
        }
    }

    override fun onDestroy() {
        CnMedia.sink = null
        CnMedia.clear(this)
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        launchRoute = intent?.getStringExtra(SectionNotify.EXTRA_ROUTE)
        // Local notifications of every section (SectionNotify.kt, lib/core/notify/section_notify.dart).
        notifyChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "crimson_noir/notify").also { ch ->
            ch.setMethodCallHandler { call, result ->
                when (call.method) {
                    "status" -> result.success(mapOf("enabled" to SectionNotify.enabled(this), "sdk" to Build.VERSION.SDK_INT, "exact" to SectionNotify.exactAllowed(this)))
                    "show" -> {
                        SectionNotify.show(
                            this,
                            call.argument<Int>("id") ?: 0,
                            call.argument<String>("section") ?: "daily",
                            call.argument<String>("channel") ?: "Crimson Noir",
                            call.argument<String>("title") ?: "",
                            call.argument<String>("body") ?: "",
                            call.argument<String>("route") ?: "/",
                        )
                        result.success(null)
                    }
                    "requestExact" -> {
                        // Android 12+: the «Alarms & reminders» page for this app; below 12 exact alarms need nothing
                        if (Build.VERSION.SDK_INT >= 31 && !SectionNotify.exactAllowed(this)) {
                            try {
                                startActivity(Intent("android.settings.REQUEST_SCHEDULE_EXACT_ALARM", android.net.Uri.parse("package:$packageName")))
                            } catch (_: Exception) {}
                            result.success(false)
                        } else {
                            result.success(true)
                        }
                    }
                    "request" -> {
                        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission("android.permission.POST_NOTIFICATIONS") != PackageManager.PERMISSION_GRANTED) {
                            permResult?.success(false)
                            permResult = result
                            requestPermissions(arrayOf("android.permission.POST_NOTIFICATIONS"), 7101)
                        } else {
                            result.success(SectionNotify.enabled(this))
                        }
                    }
                    "setPlan" -> {
                        val previous = SectionNotify.plan(this)
                        SectionNotify.save(this, call.argument<String>("plan") ?: "[]")
                        SectionNotify.armAll(this, previous)
                        result.success(null)
                    }
                    "cancelAll" -> {
                        SectionNotify.cancelAll(this)
                        result.success(null)
                    }
                    "test" -> {
                        SectionNotify.fire(this, call.argument<Int>("id") ?: 0)
                        result.success(null)
                    }
                    "launchRoute" -> {
                        result.success(launchRoute)
                        launchRoute = null
                    }
                    else -> result.notImplemented()
                }
            }
        }
        // Media controls: notification, lock screen, headset buttons (CnMedia.kt, lib/audio/media_controls.dart).
        // In-app updater (lib/features/update/app_update.dart): the phone's ABIs, and the verified APK → Android's
        // package installer through a FileProvider URI (same signing key → installs over this app, data kept).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "crimson_noir/update").setMethodCallHandler { call, result ->
            when (call.method) {
                "abis" -> result.success(Build.SUPPORTED_ABIS.toList())
                "canInstall" -> result.success(Build.VERSION.SDK_INT < 26 || packageManager.canRequestPackageInstalls())
                "install" -> {
                    val path = call.argument<String>("path")
                    if (path == null || !java.io.File(path).exists()) {
                        result.success("missing_file")
                    } else if (Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls()) {
                        try {
                            startActivity(Intent(android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, android.net.Uri.parse("package:$packageName")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        } catch (_: Exception) {}
                        result.success("need_permission")
                    } else {
                        try {
                            val uri = androidx.core.content.FileProvider.getUriForFile(this, "$packageName.updates", java.io.File(path))
                            val i = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(uri, "application/vnd.android.package-archive")
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(i)
                            result.success("started")
                        } catch (e: Exception) {
                            result.success(e.javaClass.simpleName)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
        mediaChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "crimson_noir/media").also { ch ->
            CnMedia.sink = { cmd -> runOnUiThread { ch.invokeMethod("command", cmd) } }
            ch.setMethodCallHandler { call, result ->
                when (call.method) {
                    "update" -> {
                        CnMedia.update(
                            this,
                            call.argument<String>("title") ?: "",
                            call.argument<String>("subtitle") ?: "",
                            call.argument<Boolean>("playing") ?: false,
                            (call.argument<Number>("posMs") ?: 0).toLong(),
                            (call.argument<Number>("durMs") ?: 0).toLong(),
                        )
                        result.success(null)
                    }
                    "clear" -> {
                        CnMedia.clear(this)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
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
                        ReviewReminderReceiver.schedule(
                            this, at, call.argument<String>("title") ?: "", call.argument<String>("body") ?: "",
                            call.argument<String>("channel"), call.argument<String>("route"),
                        )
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
