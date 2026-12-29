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
 * change. Alarms are inexact (AlarmManager.set → no exact-alarm permission); each fire posts and arms the next day.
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
        val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        am.set(AlarmManager.RTC_WAKEUP, nextAt(it.optInt("hour", 19), it.optInt("minute", 0)), pending(ctx, it.optInt("id")))
    }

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
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (!nm.areNotificationsEnabled()) return
        val texts = it.optJSONArray("texts") ?: return
        if (texts.length() == 0) return
        val day = (now / 86_400_000L).toInt()
        val t = texts.getJSONObject(Math.floorMod(day, texts.length()))
        val channel = "cn_" + it.optString("section", "daily")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            nm.createNotificationChannel(NotificationChannel(channel, it.optString("channel", "Crimson Noir"), NotificationManager.IMPORTANCE_DEFAULT))
        }
        val open = PendingIntent.getActivity(
            ctx, 8000 + id,
            Intent(ctx, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                .putExtra(EXTRA_ROUTE, it.optString("route", "/")),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val b = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) Notification.Builder(ctx, channel) else @Suppress("DEPRECATION") Notification.Builder(ctx)
        b.setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(t.optString("title"))
            .setContentText(t.optString("body"))
            .setStyle(Notification.BigTextStyle().bigText(t.optString("body")))
            .setAutoCancel(true)
            .setContentIntent(open)
        nm.notify(9000 + id, b.build())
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
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED, Intent.ACTION_TIME_CHANGED, Intent.ACTION_TIMEZONE_CHANGED, "android.intent.action.QUICKBOOT_POWERON" ->
                SectionNotify.armAll(context)
        }
    }
}
