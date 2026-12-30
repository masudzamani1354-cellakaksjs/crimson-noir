package com.crimsonnoir.crimson_noir

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar

/**
 * Local notifications for every section (lib/core/notify/section_notify.dart). Dart sends the whole plan: one
 * daily item per enabled section (id, hour, minute, channel name, route, and a rotation of texts — one is shown per
 * day). The plan is kept in SharedPreferences, so [BootReceiver] re-arms it after a reboot, an app update or a time
 * change. Alarms are exact (setExactAndAllowWhileIdle) when the system lets the app schedule exact alarms (Android
 * 12+: «Alarms & reminders» / SCHEDULE_EXACT_ALARM, opened from the notifications screen), else the fallback is
 * setAndAllowWhileIdle (inexact, but still fires in Doze). Each fire posts and arms the next day.
 * An item may carry `skipIfDone`: a key of the app's SharedPreferences (FlutterSharedPreferences, "flutter." + key)
 * holding the local date (yyyy-MM-dd) the user last did that thing; the reminder is skipped on that day (daily
 * quest already done, already studied today …). [show] posts one notification at once (new content, app update).
 * Posting needs POST_NOTIFICATIONS on Android 13+ (asked from the app's notifications screen).
 */
object SectionNotify {
    private const val PREFS = "cn_notify"
    private const val KEY = "plan"
    const val EXTRA_ROUTE = "cn_route"

    fun save(ctx: Context, plan: String) {
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString(KEY, plan).apply()
    }

    fun plan(ctx: Context): JSONArray = try {
        JSONArray(ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(KEY, "[]"))
    } catch (_: Exception) {
        JSONArray()
    }

    private fun pending(ctx: Context, id: Int): PendingIntent {
        val i = Intent(ctx, SectionNotifyReceiver::class.java).putExtra("id", id)
        return PendingIntent.getBroadcast(ctx, 7000 + id, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    fun nextAt(hour: Int, minute: Int, now: Long = System.currentTimeMillis()): Long {
        val c = Calendar.getInstance()
        c.timeInMillis = now
        c.set(Calendar.HOUR_OF_DAY, hour)
        c.set(Calendar.MINUTE, minute)
        c.set(Calendar.SECOND, 0)
        c.set(Calendar.MILLISECOND, 0)
        if (c.timeInMillis <= now + 30_000) c.add(Calendar.DAY_OF_YEAR, 1)
        return c.timeInMillis
    }

    /** Cancels every alarm of the previous plan, then arms each item of [plan]. */
    fun armAll(ctx: Context, previous: JSONArray? = null) {
        val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val old = previous ?: plan(ctx)
        for (k in 0 until old.length()) am.cancel(pending(ctx, old.getJSONObject(k).optInt("id")))
        val p = plan(ctx)
        for (k in 0 until p.length()) arm(ctx, p.getJSONObject(k))
    }

    fun arm(ctx: Context, it: JSONObject) {
        armAt(ctx, nextAt(it.optInt("hour", 19), it.optInt("minute", 0)), pending(ctx, it.optInt("id")))
    }

    /** True when exact alarms are allowed (always below Android 12). */
    fun exactAllowed(ctx: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        return try { am.canScheduleExactAlarms() } catch (_: Exception) { false }
    }

    /** Exact when allowed, else inexact-but-Doze-safe; never throws (a SecurityException falls back to set). */
    fun armAt(ctx: Context, at: Long, pi: PendingIntent) {
        val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        try {
            if (exactAllowed(ctx)) {
                am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi)
            } else {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi)
            }
        } catch (_: Exception) {
            am.set(AlarmManager.RTC_WAKEUP, at, pi)
        }
    }

    fun today(now: Long = System.currentTimeMillis()): String {
        val c = Calendar.getInstance()
        c.timeInMillis = now
        return String.format(java.util.Locale.US, "%04d-%02d-%02d", c.get(Calendar.YEAR), c.get(Calendar.MONTH) + 1, c.get(Calendar.DAY_OF_MONTH))
    }

    /** The app marked [key] done today (shared_preferences stores strings as "flutter." + key). */
    fun doneToday(ctx: Context, key: String, now: Long = System.currentTimeMillis()): Boolean = try {
        ctx.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE).getString("flutter.$key", null) == today(now)
    } catch (_: Exception) {
        false
    }

    private fun post(ctx: Context, nid: Int, section: String, channelName: String, title: String, body: String, route: String) {
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (!nm.areNotificationsEnabled()) return
        val channel = "cn_$section"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            nm.createNotificationChannel(NotificationChannel(channel, channelName, NotificationManager.IMPORTANCE_DEFAULT))
        }
        val open = PendingIntent.getActivity(
            ctx, 8000 + nid,
            Intent(ctx, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                .putExtra(EXTRA_ROUTE, route),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val b = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) Notification.Builder(ctx, channel) else @Suppress("DEPRECATION") Notification.Builder(ctx)
        b.setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setAutoCancel(true)
            .setContentIntent(open)
        nm.notify(9000 + nid, b.build())
    }

    /** One notification now (new content / app update), on its section's channel. */
    fun show(ctx: Context, nid: Int, section: String, channelName: String, title: String, body: String, route: String) =
        post(ctx, nid, section, channelName, title, body, route)

    fun cancelAll(ctx: Context) {
        val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val p = plan(ctx)
        for (k in 0 until p.length()) am.cancel(pending(ctx, p.getJSONObject(k).optInt("id")))
        save(ctx, "[]")
    }

    fun enabled(ctx: Context): Boolean = (ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).areNotificationsEnabled()

    /** Posts item [id]'s text for today (rotation by day number) and arms tomorrow. */
    fun fire(ctx: Context, id: Int, now: Long = System.currentTimeMillis()) {
        val p = plan(ctx)
        var item: JSONObject? = null
        for (k in 0 until p.length()) if (p.getJSONObject(k).optInt("id") == id) item = p.getJSONObject(k)
        val it = item ?: return
        arm(ctx, it) // tomorrow, whatever happens below
        val skip = it.optString("skipIfDone", "")
        if (skip.isNotEmpty() && doneToday(ctx, skip, now)) return
        val texts = it.optJSONArray("texts") ?: return
        if (texts.length() == 0) return
        val day = (now / 86_400_000L).toInt()
        val t = texts.getJSONObject(Math.floorMod(day, texts.length()))
        var title = t.optString("title")
        var body = t.optString("body")
        // streak: «start again» texts when the last study day was not yesterday; {n} = the run length
        val last = it.optString("streakLast", "")
        if (last.isNotEmpty()) {
            val alt = it.optJSONArray("textsAlt")
            if (last != today(now - 86_400_000L) && alt != null && alt.length() > 0) {
                val a = alt.getJSONObject(Math.floorMod(day, alt.length()))
                title = a.optString("title")
                body = a.optString("body")
            }
            val n = it.optString("nText", "")
            title = title.replace("{n}", n)
            body = body.replace("{n}", n)
        }
        post(ctx, id, it.optString("section", "daily"), it.optString("channel", "Crimson Noir"), title, body, t.optString("route", it.optString("route", "/")))
    }
}

class SectionNotifyReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        SectionNotify.fire(context, intent.getIntExtra("id", -1))
    }
}

/** Re-arms the plan after a reboot, an app update or a clock / time-zone change. */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED, Intent.ACTION_TIME_CHANGED, Intent.ACTION_TIMEZONE_CHANGED, "android.intent.action.QUICKBOOT_POWERON",
            "android.app.action.SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED" ->
                SectionNotify.armAll(context)
        }
    }
}
