package com.relay.android.feature.cast

/** Lifecycle state for a cast session, observed by Compose UI. */
sealed interface CastSessionState {
    data object Idle : CastSessionState
    data class Connecting(val targetDeviceId: String) : CastSessionState
    data class Connected(val targetDeviceId: String) : CastSessionState
    data class Failed(val reason: String) : CastSessionState
    data object Disconnected : CastSessionState
}
