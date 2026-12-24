package com.reelvault.reelvault

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

/**
 * Shows download progress and keeps the app process alive while Flutter downloads.
 * The download itself runs in Dart, so this service holds no download logic.
 */
class DownloadService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_CANCEL) {
            onCancelRequested?.invoke()
            if (!isRunning) stopSelf()
            return START_NOT_STICKY
        }

        try {
            val notification = buildNotification(this)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            isRunning = true
            acquireWakeLock()
        } catch (e: RuntimeException) {
            // Android can refuse a foreground service. The download carries on without it.
            stopSelf()
        }
        return START_NOT_STICKY
    }

    /** Android 15+ limits how long this kind of service may run. */
    override fun onTimeout(startId: Int, fgsType: Int) {
        stopSelf()
    }

    override fun onDestroy() {
        isRunning = false
        wakeLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
        super.onDestroy()
    }

    private fun acquireWakeLock() {
        if (wakeLock != null) return
        val powerManager = getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock = powerManager
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "ReelVault:download")
            .apply {
                setReferenceCounted(false)
                acquire(WAKE_LOCK_TIMEOUT_MS)
            }
    }

    companion object {
        private const val CHANNEL_ID = "downloads"
        private const val NOTIFICATION_ID = 1001
        private const val ACTION_CANCEL = "com.reelvault.action.CANCEL_DOWNLOAD"
        private const val WAKE_LOCK_TIMEOUT_MS = 60L * 60L * 1000L

        // Only touched on the main thread.
        private var isRunning = false
        private var title = "ReelVault"
        private var text = ""
        private var progress = -1

        var onCancelRequested: (() -> Unit)? = null

        fun show(context: Context, title: String, text: String, progress: Int) {
            this.title = title
            this.text = text
            this.progress = progress
            if (isRunning) {
                notificationManager(context).notify(NOTIFICATION_ID, buildNotification(context))
            } else {
                // A plain start is allowed because downloads begin from a tap in the app.
                context.startService(Intent(context, DownloadService::class.java))
            }
        }

        fun stop(context: Context) {
            isRunning = false
            context.stopService(Intent(context, DownloadService::class.java))
        }

        private fun notificationManager(context: Context): NotificationManager =
            context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        private fun buildNotification(context: Context): Notification {
            val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                notificationManager(context).createNotificationChannel(
                    NotificationChannel(CHANNEL_ID, "Downloads", NotificationManager.IMPORTANCE_LOW)
                )
                Notification.Builder(context, CHANNEL_ID)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(context)
            }

            val cancelIntent = PendingIntent.getService(
                context,
                0,
                Intent(context, DownloadService::class.java).setAction(ACTION_CANCEL),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            )
            context.packageManager.getLaunchIntentForPackage(context.packageName)?.let {
                builder.setContentIntent(
                    PendingIntent.getActivity(context, 0, it, PendingIntent.FLAG_IMMUTABLE)
                )
            }

            return builder
                .setSmallIcon(android.R.drawable.stat_sys_download)
                .setContentTitle(title)
                .setContentText(text)
                .setProgress(100, progress.coerceAtLeast(0), progress < 0)
                .setOnlyAlertOnce(true)
                .setOngoing(true)
                .addAction(
                    Notification.Action.Builder(null as Icon?, "Cancel", cancelIntent).build()
                )
                .build()
        }
    }
}
