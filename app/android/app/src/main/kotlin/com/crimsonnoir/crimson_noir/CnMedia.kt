package com.crimsonnoir.crimson_noir

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.view.KeyEvent

/**
 * Media controls for the app's voice (lib/audio/media_controls.dart): a MediaSession (lock screen, Bluetooth /
 * wired headset buttons, the system media panel) and a media-style notification with «repeat · play/pause · next
 * sentence». Every button goes back to Dart as one word: play, pause, toggle, next, previous, stop. Framework APIs
 * only (no extra library). Media-session notifications are exempt from POST_NOTIFICATIONS on Android 13+.
 */
object CnMedia {
    private const val CHANNEL = "cn_media"
    private const val ID = 4321
    const val ACTION = "com.crimsonnoir.media"
    var session: MediaSession? = null
    /** Set by MainActivity: forwards a command to Dart. */
    var sink: ((String) -> Unit)? = null

    private fun ensure(ctx: Context): MediaSession {
        session?.let { return it }
        val s = MediaSession(ctx, "CrimsonNoirVoice")
        @Suppress("DEPRECATION")
        s.setFlags(MediaSession.FLAG_HANDLES_MEDIA_BUTTONS or MediaSession.FLAG_HANDLES_TRANSPORT_CONTROLS)
        s.setCallback(object : MediaSession.Callback() {
            override fun onPlay() { sink?.invoke("play") }
            override fun onPause() { sink?.invoke("pause") }
            override fun onSkipToNext() { sink?.invoke("next") }
            override fun onSkipToPrevious() { sink?.invoke("previous") }
            override fun onStop() { sink?.invoke("stop") }
            override fun onMediaButtonEvent(mediaButtonIntent: Intent): Boolean {
                val ev = if (Build.VERSION.SDK_INT >= 33) mediaButtonIntent.getParcelableExtra(Intent.EXTRA_KEY_EVENT, KeyEvent::class.java)
                         else @Suppress("DEPRECATION") mediaButtonIntent.getParcelableExtra(Intent.EXTRA_KEY_EVENT)
                if (ev != null && ev.action == KeyEvent.ACTION_DOWN && ev.keyCode == KeyEvent.KEYCODE_HEADSETHOOK) {
                    sink?.invoke("toggle")
                    return true
                }
                return super.onMediaButtonEvent(mediaButtonIntent)
            }
        })
        session = s
        return s
    }

    fun update(ctx: Context, title: String, subtitle: String, playing: Boolean, posMs: Long, durMs: Long) {
        val s = ensure(ctx)
        s.setMetadata(
            MediaMetadata.Builder()
                .putString(MediaMetadata.METADATA_KEY_TITLE, title)
                .putString(MediaMetadata.METADATA_KEY_ARTIST, subtitle)
                .putLong(MediaMetadata.METADATA_KEY_DURATION, durMs)
                .build()
        )
        val actions = PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or PlaybackState.ACTION_PLAY_PAUSE or
            PlaybackState.ACTION_SKIP_TO_NEXT or PlaybackState.ACTION_SKIP_TO_PREVIOUS or PlaybackState.ACTION_STOP
        s.setPlaybackState(
            PlaybackState.Builder()
                .setActions(actions)
                .setState(if (playing) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED, posMs, if (playing) 1f else 0f)
                .build()
        )
        s.isActive = true
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            nm.createNotificationChannel(NotificationChannel(CHANNEL, "Crimson Noir — voice", NotificationManager.IMPORTANCE_LOW))
        }
        fun act(cmd: String, code: Int): PendingIntent =
            PendingIntent.getBroadcast(ctx, code, Intent(ctx, CnMediaReceiver::class.java).setAction(ACTION).putExtra("cmd", cmd), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val open = PendingIntent.getActivity(ctx, 4320, Intent(ctx, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val b = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) Notification.Builder(ctx, CHANNEL) else @Suppress("DEPRECATION") Notification.Builder(ctx)
        @Suppress("DEPRECATION")
        b.setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(subtitle)
            .setContentIntent(open)
            .setOngoing(playing)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setDeleteIntent(act("stop", 4325))
            .addAction(Notification.Action.Builder(android.R.drawable.ic_media_previous, "repeat", act("previous", 4322)).build())
            .addAction(
                if (playing) Notification.Action.Builder(android.R.drawable.ic_media_pause, "pause", act("pause", 4323)).build()
                else Notification.Action.Builder(android.R.drawable.ic_media_play, "play", act("play", 4323)).build()
            )
            .addAction(Notification.Action.Builder(android.R.drawable.ic_media_next, "next", act("next", 4324)).build())
            .setStyle(Notification.MediaStyle().setMediaSession(s.sessionToken).setShowActionsInCompactView(0, 1, 2))
        try {
            nm.notify(ID, b.build())
        } catch (_: SecurityException) {
            // no permission to post: the session (lock screen / headset) still works
        }
    }

    fun clear(ctx: Context) {
        (ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(ID)
        session?.let {
            it.isActive = false
            it.release()
        }
        session = null
    }
}

class CnMediaReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val cmd = intent.getStringExtra("cmd") ?: return
        CnMedia.sink?.invoke(cmd)
    }
}
