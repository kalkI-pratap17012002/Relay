package com.relay.android.transfer

import android.app.Notification
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.IBinder
import androidx.core.app.NotificationCompat
import com.relay.android.notifications.RelayNotificationChannels
import dagger.hilt.android.AndroidEntryPoint

private val CHANNEL_ID = RelayNotificationChannels.TRANSFERS
private const val NOTIFICATION_ID = 1001

@AndroidEntryPoint
class TransferService : Service() {
    override fun onCreate() {
        super.onCreate()
        // RelayApplication.onCreate() already registers this channel; this call is harmless
        // defense-in-depth (createNotificationChannel(s) is idempotent) for the case this
        // service starts in a context where Application.onCreate() didn't run first (e.g. some
        // test harnesses), see RelayNotificationChannels' class doc.
        RelayNotificationChannels.registerAll(this)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val notification = buildNotification("Transferring files…", 0)
        startForeground(NOTIFICATION_ID, notification)
        return START_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    fun updateProgress(text: String, progressPercent: Int) {
        val nm = getSystemService(NotificationManager::class.java)
        nm.notify(NOTIFICATION_ID, buildNotification(text, progressPercent))
    }

    private fun buildNotification(text: String, progress: Int): Notification {
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("Relay")
            .setContentText(text)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setProgress(100, progress, false)
            .setOngoing(true)
            .build()
    }

    companion object {
        private val activeTransferCount = java.util.concurrent.atomic.AtomicInteger(0)

        fun start(context: Context) {
            if (activeTransferCount.getAndIncrement() == 0) {
                context.startForegroundService(Intent(context, TransferService::class.java))
            }
        }

        fun stop(context: Context) {
            if (activeTransferCount.decrementAndGet() <= 0) {
                activeTransferCount.set(0)
                context.stopService(Intent(context, TransferService::class.java))
            }
        }
    }
}
