package com.reelvault.reelvault

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.os.Build
import android.os.PowerManager

/** Notification and wake-lock code shared by both download services. */
object DownloadSupport {
    private const val CHANNEL_ID = "downloads"
    private const val WAKE_LOCK_TIMEOUT_MS = 60L * 60L * 1000L

    fun notifications(context: Context): NotificationManager =
        context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    /** Throws a RuntimeException if Android refuses the foreground service. */
    fun startForeground(service: Service, id: Int, notification: Notification) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            service.startForeground(id, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        } else {
            service.startForeground(id, notification)
        }
    }

    fun acquireWakeLock(context: Context): PowerManager.WakeLock {
        val powerManager = context.getSystemService(Context.POWER_SERVICE) as PowerManager
        return powerManager
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "ReelVault:download")
            .apply {
                setReferenceCounted(false)
                acquire(WAKE_LOCK_TIMEOUT_MS)
            }
    }

    /** A negative [progress] shows a bar without a percentage. */
    fun progressNotification(
        context: Context,
        title: String,
        text: String,
        progress: Int,
        cancelIntent: PendingIntent
    ): Notification = builder(context, title, text, openAppIntent(context))
        .setSmallIcon(android.R.drawable.stat_sys_download)
        .setProgress(100, progress.coerceAtLeast(0), progress < 0)
        .setOnlyAlertOnce(true)
        .setOngoing(true)
        .addAction(Notification.Action.Builder(null as Icon?, "Cancel", cancelIntent).build())
        .build()

    fun resultNotification(
        context: Context,
        title: String,
        text: String,
        tapIntent: PendingIntent?
    ): Notification = builder(context, title, text, tapIntent)
        .setSmallIcon(android.R.drawable.stat_sys_download_done)
        .setAutoCancel(true)
        .build()

    private fun openAppIntent(context: Context): PendingIntent? =
        context.packageManager.getLaunchIntentForPackage(context.packageName)?.let {
            PendingIntent.getActivity(context, 0, it, PendingIntent.FLAG_IMMUTABLE)
        }

    private fun builder(
        context: Context,
        title: String,
        text: String,
        tapIntent: PendingIntent?
    ): Notification.Builder {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            notifications(context).createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "Downloads", NotificationManager.IMPORTANCE_LOW)
            )
            Notification.Builder(context, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        return builder.setContentTitle(title).setContentText(text).setContentIntent(tapIntent)
    }
}
