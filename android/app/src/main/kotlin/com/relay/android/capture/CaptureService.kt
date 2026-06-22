package com.relay.android.capture

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import dagger.hilt.android.AndroidEntryPoint

private const val CHANNEL_ID = "relay_capture"
private const val NOTIFICATION_ID = 1002

/**
 * Foreground service that keeps the MediaProjection session alive while the app is backgrounded.
 * Required on API 29+ for MediaProjection to keep capturing once the user leaves the app, and
 * the service must declare foregroundServiceType="mediaProjection" (API 34+ requirement) —
 * distinct from TransferService's "dataSync" type. Mirrors TransferService's
 * ref-counted start/stop so multiple callers can request capture without prematurely tearing
 * down the foreground state.
 */
@AndroidEntryPoint
class CaptureService : Service() {
    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        startForeground(NOTIFICATION_ID, buildNotification())
        return START_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun buildNotification(): Notification {
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("Relay")
            .setContentText("Screen capture active")
            .setSmallIcon(android.R.drawable.ic_menu_camera)
            .setOngoing(true)
            .build()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(CHANNEL_ID, "Screen Capture", NotificationManager.IMPORTANCE_LOW)
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }
    }

    companion object {
        private val activeCaptureCount = java.util.concurrent.atomic.AtomicInteger(0)

        fun start(context: Context) {
            if (activeCaptureCount.getAndIncrement() == 0) {
                context.startForegroundService(Intent(context, CaptureService::class.java))
            }
        }

        fun stop(context: Context) {
            if (activeCaptureCount.decrementAndGet() <= 0) {
                activeCaptureCount.set(0)
                context.stopService(Intent(context, CaptureService::class.java))
            }
        }
    }
}
