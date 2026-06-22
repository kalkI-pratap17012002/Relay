package com.relay.android.notifications

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Most of Phase 9 (theming, tile service, widget, accessibility) is UI/system-integration code
 * that's hard to meaningfully unit test in plain JVM tests — consistent with this codebase's
 * established pattern (see e.g. CastReceiverScreen's doc on AndroidView/EGL not being testable
 * outside a real device), so this test focuses on the one genuinely pure-logic invariant here:
 * the channel ID constants must be distinct, non-empty strings (catches typos/duplicates that
 * would otherwise silently merge two channels at notification-channel-creation time).
 */
class RelayNotificationChannelsTest {

    @Test
    fun `channel ids are non-empty`() {
        val ids = listOf(
            RelayNotificationChannels.TRANSFERS,
            RelayNotificationChannels.CAPTURE,
            RelayNotificationChannels.CAST_INVITATIONS,
            RelayNotificationChannels.SYSTEM_STATUS
        )
        ids.forEach { assertTrue(it.isNotBlank()) }
    }

    @Test
    fun `channel ids are distinct`() {
        val ids = listOf(
            RelayNotificationChannels.TRANSFERS,
            RelayNotificationChannels.CAPTURE,
            RelayNotificationChannels.CAST_INVITATIONS,
            RelayNotificationChannels.SYSTEM_STATUS
        )
        assertEquals(ids.size, ids.toSet().size)
    }

    @Test
    fun `existing channel ids unchanged for backward compatibility`() {
        // TransferService/CaptureService originally hardcoded these strings; Phase 9
        // centralizes them but must not change the actual channel IDs — Android scopes
        // notification channels by ID, so renaming would silently orphan any channel the user
        // has already customized (e.g. muted) on a real device.
        assertEquals("relay_transfers", RelayNotificationChannels.TRANSFERS)
        assertEquals("relay_capture", RelayNotificationChannels.CAPTURE)
    }
}
