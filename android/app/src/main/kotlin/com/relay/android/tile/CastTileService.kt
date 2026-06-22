package com.relay.android.tile

import android.app.PendingIntent
import android.content.Intent
import android.graphics.drawable.Icon
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import com.relay.android.MainActivity
import com.relay.android.feature.capture.CaptureStatus
import com.relay.android.feature.capture.MediaProjectionCapture
import dagger.hilt.android.AndroidEntryPoint
import javax.inject.Inject

/**
 * Quick Settings tile to start/stop screen casting without opening the app first. Reads/drives
 * [MediaProjectionCapture] directly (it's a Hilt `@Singleton`, injectable here via
 * `@AndroidEntryPoint` the same way any other Hilt entry point works) rather than going through
 * [com.relay.android.feature.capture.CaptureViewModel], since a TileService has no ViewModelStore.
 */
@AndroidEntryPoint
class CastTileService : TileService() {

    @Inject lateinit var mediaProjectionCapture: MediaProjectionCapture

    override fun onStartListening() {
        super.onStartListening()
        if (!::mediaProjectionCapture.isInitialized) {
            android.util.Log.w(TAG, "onStartListening fired before Hilt injection completed — skipping tile update")
            return
        }
        updateTileState()
    }

    override fun onClick() {
        super.onClick()
        if (!::mediaProjectionCapture.isInitialized) {
            android.util.Log.w(TAG, "onClick fired before Hilt injection completed — ignoring")
            return
        }
        val status = mediaProjectionCapture.status.value
        if (status is CaptureStatus.Capturing) {
            mediaProjectionCapture.stop()
            com.relay.android.capture.CaptureService.stop(this)
        } else {
            // Quick Settings tiles cannot launch the MediaProjection consent dialog directly
            // (it requires an Activity context for the system permission UI) — opening the app
            // is the correct, Play-Store-legitimate pattern here, NOT a way to bypass consent.
            // MainActivity.onCreate/onNewIntent checks for relay_action == "start_capture" and
            // calls its existing requestScreenCapture() to surface the consent dialog immediately.
            val intent = Intent(this, MainActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                putExtra(EXTRA_ACTION, ACTION_START_CAPTURE)
            }
            val pendingIntent = PendingIntent.getActivity(
                this,
                0,
                intent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            )
            // startActivityAndCollapse(PendingIntent) is the non-deprecated overload required on
            // API 34+ (this app's targetSdk is 35); the Intent-only overload was deprecated
            // starting API 34.
            startActivityAndCollapse(pendingIntent)
        }
        updateTileState()
    }

    private fun updateTileState() {
        if (!::mediaProjectionCapture.isInitialized) return
        val status = mediaProjectionCapture.status.value
        val isCapturing = status is CaptureStatus.Capturing
        qsTile?.apply {
            state = if (isCapturing) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
            label = if (isCapturing) "Casting" else "Cast Screen"
            icon = Icon.createWithResource(this@CastTileService, android.R.drawable.ic_menu_share)
            updateTile()
        }
    }

    companion object {
        private const val TAG = "CastTileService"
        const val EXTRA_ACTION = "relay_action"
        const val ACTION_START_CAPTURE = "start_capture"
    }
}
