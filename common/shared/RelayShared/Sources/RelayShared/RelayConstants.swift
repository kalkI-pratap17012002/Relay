import Foundation

public enum RelayConstants {
    public static let serviceType = "_relay._tcp"
    public static let protocolVersion = "1.0.0"
    public static let chunkSize: UInt32 = 1_048_576 // 1 MB
    public static let staleDeviceTimeout: TimeInterval = 30
    public static let discoveryRefreshInterval: TimeInterval = 5
    public static let subtitleDataChannelLabel = "relay-subtitles"
    public static let serviceNamePrefix = "Relay"
    public static let serviceNameSeparator: Character = "|"

    /// Fixed, well-known TCP port for the pairing handshake listener. Discovery only
    /// resolves a device's current IP; pairing always dials this constant port, never a
    /// port advertised via mDNS/NSD.
    public static let pairingPort: UInt16 = 47890

    /// Fixed, well-known TCP port for the file-transfer listener. Connecting to this port
    /// is only meaningful once the peer is in TrustStore — the server rejects untrusted
    /// certificates before reading any transfer data.
    public static let transferPort: UInt16 = 47891
}
