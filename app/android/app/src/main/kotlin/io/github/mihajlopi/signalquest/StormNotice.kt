// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

package io.github.mihajlopi.signalquest

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent

/** The notification about thunderstorms. */
object StormNotice {
    private const val LOUD = "storm_loud"
    private const val QUIET = "storm_quiet"
    private const val ID = 2

    /** Whether the microphone and the sound output may be in use by the modem. */
    @Volatile var isAppInUse = false

    /** Shows [args] of stormNotice() in storm_job.dart; null removes the notification. */
    fun show(context: Context, args: Map<String, Any>?) {
        val manager = context.getSystemService(NotificationManager::class.java)
        if (args == null) {
            manager.cancel(ID)
            return
        }
        val isUrgent = args["urgent"] == true
        val text = args["text"] as String
        manager.createNotificationChannel(
            NotificationChannel(LOUD, "Thunderstorm", NotificationManager.IMPORTANCE_HIGH).apply {
                enableVibration(true)
            }
        )
        // A sound could key a transmitter that is controlled by the sound.
        manager.createNotificationChannel(
            NotificationChannel(
                    QUIET,
                    "Thunderstorm, while SignalQuest is in use",
                    NotificationManager.IMPORTANCE_HIGH,
                )
                .apply {
                    enableVibration(true)
                    setSound(null, null)
                }
        )
        val open =
            PendingIntent.getActivity(
                context,
                0,
                Intent(context, MainActivity::class.java)
                    .setAction(Intent.ACTION_MAIN)
                    .addCategory(Intent.CATEGORY_LAUNCHER),
                PendingIntent.FLAG_IMMUTABLE,
            )
        val channel = if (isAppInUse || ReceptionService.isRunning) QUIET else LOUD
        val notification =
            Notification.Builder(context, channel)
                .setSmallIcon(R.drawable.ic_storm)
                .setContentTitle(
                    if (isUrgent) "Thunderstorm warning" else "Thunderstorm possible"
                )
                .setContentText(text)
                .setStyle(Notification.BigTextStyle().bigText(text))
                .setContentIntent(open)
                .setAutoCancel(true)
                .build()
        manager.cancel(ID) // so that it alerts again
        manager.notify(ID, notification)
    }
}
