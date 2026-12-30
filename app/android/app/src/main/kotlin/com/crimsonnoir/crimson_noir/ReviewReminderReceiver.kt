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
 * Flashcard review reminder (lib/features/study/review_reminder.dart): «N cards due» when the next SRS card falls
 * due. Posts only when the app's notifications are allowed ([enabled]; the notifications screen asks for
 * POST_NOTIFICATIONS on Android 13+). Exact alarm when allowed, else the Doze-safe inexact fallback
 * (SectionNotify.armAt). Tapping opens the review (/study).
 */
class ReviewReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (!nm.areNotificationsEnabled()) return
        val title = intent.getStringExtra("title") ?: return
        val body = intent.getStringExtra("body") ?: ""
        val channelName = intent.getStringExtra("channel") ?: "Crimson Noir"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            nm.createNotificationChannel(NotificationChannel(CHANNEL, channelName, NotificationManager.IMPORTANCE_DEFAULT))
        }
        // tapping opens the flashcard review (same route handling as the section notifications)
        val open = PendingIntent.getActivity(
            context, 0,
            Intent(context, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                .putExtra(SectionNotify.EXTRA_ROUTE, intent.getStringExtra("route") ?: "/study"),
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

        private fun pending(context: Context, title: String?, body: String?, channel: String? = null, route: String? = null): PendingIntent {
            val i = Intent(context, ReviewReminderReceiver::class.java)
            if (title != null) i.putExtra("title", title)
            if (body != null) i.putExtra("body", body)
            if (channel != null) i.putExtra("channel", channel)
            if (route != null) i.putExtra("route", route)
            return PendingIntent.getBroadcast(context, ID, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        }

        fun schedule(context: Context, at: Long, title: String, body: String, channel: String? = null, route: String? = null) {
            SectionNotify.armAt(context, at, pending(context, title, body, channel, route))
        }

        fun cancel(context: Context) {
            val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            am.cancel(pending(context, null, null))
        }
    }
}
