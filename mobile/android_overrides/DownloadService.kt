package com.reelvault.reelvault

import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.IBinder
import android.os.PowerManager

/**
 * Shows download progress and keeps the app process alive while Flutter downloads.
 * The download itself runs in Dart, so this service holds no download logic.
 * Links shared from other apps are saved by [QuickSaveService] instead.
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
            DownloadSupport.startForeground(this, NOTIFICATION_ID, notification(this))
            isRunning = true
            if (wakeLock == null) wakeLock = DownloadSupport.acquireWakeLock(this)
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

    companion object {
        private const val NOTIFICATION_ID = 1001
        private const val ACTION_CANCEL = "com.reelvault.action.CANCEL_DOWNLOAD"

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
                DownloadSupport.notifications(context).notify(NOTIFICATION_ID, notification(context))
            } else {
                // A plain start is allowed because downloads begin from a tap in the app.
                context.startService(Intent(context, DownloadService::class.java))
            }
        }

        fun stop(context: Context) {
            isRunning = false
            context.stopService(Intent(context, DownloadService::class.java))
        }

        private fun notification(context: Context) = DownloadSupport.progressNotification(
            context,
            title,
            text,
            progress,
            PendingIntent.getService(
                context,
                0,
                Intent(context, DownloadService::class.java).setAction(ACTION_CANCEL),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            )
        )
    }
}
