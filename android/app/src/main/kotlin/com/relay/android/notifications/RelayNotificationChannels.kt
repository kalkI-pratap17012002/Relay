package com.relay.android.notifications

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.os.Build

/**
 * Centralized notification channel registry. Phases 4/5 created "relay_transfers"
 * (TransferService) and "relay_capture" (CaptureService) ad-hoc, each with its own
 * createNotificationChannel() call inside the owning Service.onCreate(). This object
 * consolidates those two channel IDs plus two forward-looking channels the Phase 9 spec calls
 * for ("cast invitations" and "system status") into a single registration point, called once
 * from [com.relay.android.RelayApplication.onCreate].
 *
 * TransferService/CaptureService still createNotificationChannel() in case a service starts
 * before Application.onCreate() runs (or in unit-test contexts that bypass RelayApplication) —
 * NotificationManager.createNotificationChannel(s) is idempotent (re-creating the same channel ID
 * is a harmless no-op/update), so the duplication is safe defense-in-depth, not a bug.
 */
object RelayNotificationChannels {
    const val TRANSFERS = "relay_transfers"
    const val CAPTURE = "relay_capture"
    const val CAST_INVITATIONS = "relay_cast_invitations"
    const val SYSTEM_STATUS = "relay_system_status"

    fun registerAll(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = context.getSystemService(NotificationManager::class.java)
        val channels = listOf(
            NotificationChannel(TRANSFERS, "File Transfers", NotificationManager.IMPORTANCE_LOW),
            NotificationChannel(CAPTURE, "Screen Capture", NotificationManager.IMPORTANCE_LOW),
            NotificationChannel(
                CAST_INVITATIONS,
                "Cast Invitations",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Notifies you when another device wants to cast to or receive from this device"
            },
            NotificationChannel(
                SYSTEM_STATUS,
                "System Status",
                NotificationManager.IMPORTANCE_DEFAULT
            ).apply {
                description = "Pairing confirmations, connection status, and general app notifications"
            }
        )
        nm.createNotificationChannels(channels)
    }
}
