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

/**
 * Flashcard review reminder (lib/features/learn/review_reminder.dart). No new permission: the app declares no
 * POST_NOTIFICATIONS, so on Android 13+ this posts only if the user already allowed the app's notifications in the
 * system settings; [enabled] lets Dart skip scheduling otherwise. The alarm is inexact (AlarmManager.set), which
 * needs no exact-alarm permission.
 */
class ReviewReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (!nm.areNotificationsEnabled()) return
        val title = intent.getStringExtra("title") ?: return
        val body = intent.getStringExtra("body") ?: ""
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            nm.createNotificationChannel(NotificationChannel(CHANNEL, "مرور واژه‌ها", NotificationManager.IMPORTANCE_DEFAULT))
        }
        val open = PendingIntent.getActivity(
            context, 0,
            Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val b = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) Notification.Builder(context, CHANNEL) else @Suppress("DEPRECATION") Notification.Builder(context)
        b.setSmallIcon(R.mipmap.ic_launcher).setContentTitle(title).setContentText(body).setAutoCancel(true).setContentIntent(open)
        nm.notify(ID, b.build())
    }

    companion object {
        const val CHANNEL = "srs_review"
        const val ID = 4207

        fun enabled(context: Context): Boolean =
            (context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).areNotificationsEnabled()

        private fun pending(context: Context, title: String?, body: String?): PendingIntent {
            val i = Intent(context, ReviewReminderReceiver::class.java)
            if (title != null) i.putExtra("title", title)
            if (body != null) i.putExtra("body", body)
            return PendingIntent.getBroadcast(context, ID, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        }

        fun schedule(context: Context, at: Long, title: String, body: String) {
            val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            am.set(AlarmManager.RTC_WAKEUP, at, pending(context, title, body))
        }

        fun cancel(context: Context) {
            val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            am.cancel(pending(context, null, null))
        }
    }
}
