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
}
