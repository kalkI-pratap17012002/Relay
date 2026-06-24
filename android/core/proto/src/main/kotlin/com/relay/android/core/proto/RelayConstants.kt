package com.relay.android.core.proto

/**
 * Fixed, well-known TCP ports shared with the macOS/iOS RelayConstants.swift equivalent.
 * Discovery (NSD/mDNS) only resolves a device's current IP; pairing and transfer always
 * dial these constant ports, never a port advertised via the service registration.
 */
object RelayConstants {
    const val SERVICE_TYPE = "_relay._tcp."
    const val PROTOCOL_VERSION = "1.0.0"
    const val CHUNK_SIZE = 1_048_576 // 1 MB

    /** Pairing handshake listener port. Always bound while the app/discovery is running. */
    const val PAIRING_PORT = 47890

    /** File-transfer listener port. Server rejects any certificate not already in TrustStore. */
    const val TRANSFER_PORT = 47891
}
