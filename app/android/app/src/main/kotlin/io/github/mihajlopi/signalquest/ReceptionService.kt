// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

package io.github.mihajlopi.signalquest

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.BitmapFactory
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.os.Process

/**
 * Lets the app keep receiving while it is not on the screen. Android requires a visible
 * notification for using the microphone then. The modem itself runs in the engine of the app; this
 * service only keeps the process, the microphone and the processor available to it.
 */
class ReceptionService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            onStopped?.invoke()
            stopSelf()
            return START_NOT_STICKY
        }
        isRunning = true
        createChannels(this)
        val notification = ongoing(this, intent?.getStringExtra(EXTRA_TEXT) ?: "")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            startForeground(ONGOING_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
        } else {
            startForeground(ONGOING_ID, notification)
        }
        if (wakeLock == null) {
            wakeLock =
                getSystemService(PowerManager::class.java)
                    .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "SignalQuest:reception")
                    .apply { acquire() }
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        isRunning = false
        wakeLock?.release()
        wakeLock = null
        super.onDestroy()
    }

    /** Swiping the app away ends it, so that the microphone cannot stay in use unnoticed. */
    override fun onTaskRemoved(rootIntent: Intent?) {
        stopSelf()
        Process.killProcess(Process.myPid())
    }

    companion object {
        private const val ACTION_STOP = "io.github.mihajlopi.signalquest.STOP"
        private const val EXTRA_TEXT = "text"
        private const val RECEPTION = "reception"
        private const val PICTURES = "pictures"
        private const val ONGOING_ID = 1
        private var nextPictureId = 100

        /** Whether the microphone is used in the background. */
        @Volatile var isRunning = false
            private set

        /** Called when the user stops reception with the notification. */
        var onStopped: (() -> Unit)? = null

        /** Android only allows this while the app is on the screen. */
        fun start(context: Context, text: String) {
            context.startForegroundService(
                Intent(context, ReceptionService::class.java).putExtra(EXTRA_TEXT, text)
            )
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, ReceptionService::class.java))
        }

        fun update(context: Context, text: String) =
            manager(context).notify(ONGOING_ID, ongoing(context, text))

        fun notifyPicture(context: Context, text: String, png: ByteArray) {
            createChannels(context)
            val picture = BitmapFactory.decodeByteArray(png, 0, png.size)
            val notification =
                Notification.Builder(context, PICTURES)
                    .setSmallIcon(R.drawable.ic_reception)
                    .setContentTitle("Picture received")
                    .setContentText(text)
                    .setLargeIcon(picture)
                    .setStyle(Notification.BigPictureStyle().bigPicture(picture))
                    .setContentIntent(openApp(context))
                    .setAutoCancel(true)
                    .build()
            manager(context).notify(nextPictureId++, notification)
        }

        private fun manager(context: Context) =
            context.getSystemService(NotificationManager::class.java)

        /**
         * Both are silent: a sound would be recorded by the microphone, and could key a
         * transmitter that is controlled by the sound.
         */
        private fun createChannels(context: Context) {
            for ((id, name) in listOf(RECEPTION to "Reception", PICTURES to "Received pictures")) {
                manager(context)
                    .createNotificationChannel(
                        NotificationChannel(id, name, NotificationManager.IMPORTANCE_LOW)
                    )
            }
        }

        private fun openApp(context: Context) =
            PendingIntent.getActivity(
                context,
                0,
                Intent(context, MainActivity::class.java)
                    .setAction(Intent.ACTION_MAIN)
                    .addCategory(Intent.CATEGORY_LAUNCHER),
                PendingIntent.FLAG_IMMUTABLE,
            )

        private fun ongoing(context: Context, text: String): Notification {
            val stop =
                PendingIntent.getService(
                    context,
                    0,
                    Intent(context, ReceptionService::class.java).setAction(ACTION_STOP),
                    PendingIntent.FLAG_IMMUTABLE,
                )
            return Notification.Builder(context, RECEPTION)
                .setSmallIcon(R.drawable.ic_reception)
                .setContentTitle("SignalQuest is receiving")
                .setContentText(text)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setContentIntent(openApp(context))
                .addAction(Notification.Action.Builder(null, "Stop", stop).build())
                .build()
        }
    }
}
