import Foundation

public struct BuildInfo: Sendable {
    public static let appName = "Relay"
    public static let bundleId = "com.relay.ios"
    public static let version = "1.0.0"
    public static let build = "1"
    public static let minimumOS = "iOS 16.0"
    public static let supportedArchitectures = ["arm64"]

    public static var isDebug: Bool {
        #if DEBUG
        return true
        #else
        return false
        #endif
    }

    public static var isRelease: Bool { !isDebug }

    public static var fullVersion: String {
        "\(version) (\(build))"
    }

    public static var userAgent: String {
        "\(appName)/\(version) (iOS; \(deviceModel))"
    }

    public static var deviceModel: String {
        var systemInfo = utsname()
        uname(&systemInfo)
        let machine = withUnsafePointer(to: &systemInfo.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) {
                String(validatingUTF8: $0) ?? "Unknown"
            }
        }
        return machine
    }
}

public struct EntitlementsConfig: Sendable {
    public static let appGroups = ["group.com.relay.ios"]
    public static let keychainAccessGroups = ["com.relay.ios"]

    public struct RequiredEntitlements: Sendable {
        public static let networkClient = "com.apple.security.network.client"
        public static let networkServer = "com.apple.security.network.server"
        public static let appGroups = "com.apple.security.application-groups"
    }

    public struct BackgroundModes: Sendable {
        public static let audio = "audio"
        public static let processing = "processing"
    }

    public struct PrivacyKeys: Sendable {
        public static let localNetwork = "NSLocalNetworkUsageDescription"
        public static let microphone = "NSMicrophoneUsageDescription"
        public static let speechRecognition = "NSSpeechRecognitionUsageDescription"
        public static let camera = "NSCameraUsageDescription"
    }

    public static let privacyDescriptions: [String: String] = [
        PrivacyKeys.localNetwork: "Relay needs local network access to discover and connect to nearby devices for file transfer and screen casting.",
        PrivacyKeys.microphone: "Relay uses the microphone for live speech-to-text subtitle generation during screen casting.",
        PrivacyKeys.speechRecognition: "Relay uses speech recognition to generate live subtitles during screen casting.",
    ]
}

public struct ProvisioningInfo: Sendable {
    public let teamId: String
    public let profileType: ProfileType
    public let expirationDate: Date?
    public let appIdPrefix: String

    public enum ProfileType: String, Sendable {
        case development
        case adHoc = "ad-hoc"
        case appStore = "app-store"
        case enterprise
    }

    public init(teamId: String, profileType: ProfileType, expirationDate: Date? = nil, appIdPrefix: String = "") {
        self.teamId = teamId
        self.profileType = profileType
        self.expirationDate = expirationDate
        self.appIdPrefix = appIdPrefix
    }

    public var isExpired: Bool {
        guard let exp = expirationDate else { return false }
        return exp < Date()
    }
}

public struct DeviceCompatibility: Sendable {
    public struct DeviceTest: Sendable {
        public let deviceName: String
        public let osVersion: String
        public let result: TestResult
        public let notes: String

        public enum TestResult: String, Sendable {
            case passed
            case passedWithWarnings = "passed_with_warnings"
            case failed
            case notTested = "not_tested"
        }

        public init(deviceName: String, osVersion: String, result: TestResult, notes: String = "") {
            self.deviceName = deviceName
            self.osVersion = osVersion
            self.result = result
            self.notes = notes
        }
    }

    public var tests: [DeviceTest]

    public init(tests: [DeviceTest] = []) {
        self.tests = tests
    }

    public var passedCount: Int { tests.filter { $0.result == .passed || $0.result == .passedWithWarnings }.count }
    public var failedCount: Int { tests.filter { $0.result == .failed }.count }
    public var totalCount: Int { tests.count }

    public static let requiredDevices: [String] = [
        "iPhone SE (3rd gen) — smallest screen",
        "iPhone 15 Pro — flagship",
        "iPhone 15 Pro Max — largest screen",
        "iPad Air — tablet baseline",
        "iPad Pro 12.9\" — largest iPad"
    ]

    public mutating func addTest(_ test: DeviceTest) {
        tests.append(test)
    }

    public var report: String {
        var lines = ["Device Compatibility Report", ""]
        for test in tests {
            let status = test.result.rawValue.uppercased()
            lines.append("[\(status)] \(test.deviceName) (iOS \(test.osVersion)) \(test.notes)")
        }
        lines.append("")
        lines.append("Total: \(totalCount), Passed: \(passedCount), Failed: \(failedCount)")
        return lines.joined(separator: "\n")
    }
}
