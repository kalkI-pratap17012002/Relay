import Foundation

struct BuildInfo: Sendable {
    static let appName = "Relay"
    static let bundleId = "com.relay.macos"
    static let version = "1.0.0"
    static let build = "1"
    static let minimumOS = "macOS 13.0"
    static let supportedArchitectures = ["arm64", "x86_64"]

    static var isDebug: Bool {
        #if DEBUG
        return true
        #else
        return false
        #endif
    }

    static var isRelease: Bool { !isDebug }

    static var fullVersion: String { "\(version) (\(build))" }

    static var userAgent: String { "\(appName)/\(version) (macOS; \(deviceModel))" }

    static var deviceModel: String {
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

struct EntitlementsConfig: Sendable {
    static let appGroups = ["group.com.relay.macos"]
    static let keychainAccessGroups = ["com.relay.macos"]

    struct RequiredEntitlements: Sendable {
        static let networkClient = "com.apple.security.network.client"
        static let networkServer = "com.apple.security.network.server"
        static let appGroups = "com.apple.security.application-groups"
        static let screenCapture = "com.apple.security.temporary-exception.screen-capture"
    }

    struct PrivacyKeys: Sendable {
        static let localNetwork = "NSLocalNetworkUsageDescription"
        static let microphone = "NSMicrophoneUsageDescription"
        static let speechRecognition = "NSSpeechRecognitionUsageDescription"
        static let screenCapture = "NSScreenCaptureUsageDescription"
    }

    static let privacyDescriptions: [String: String] = [
        PrivacyKeys.localNetwork: "Relay needs local network access to discover and connect to nearby devices.",
        PrivacyKeys.microphone: "Relay uses the microphone for live speech-to-text subtitle generation.",
        PrivacyKeys.speechRecognition: "Relay uses speech recognition to generate live subtitles.",
        PrivacyKeys.screenCapture: "Relay captures your screen to cast it to other devices.",
    ]
}

struct ProvisioningInfo: Sendable {
    let teamId: String
    let profileType: ProfileType
    let expirationDate: Date?
    let appIdPrefix: String

    enum ProfileType: String, Sendable {
        case development
        case developerID = "developer-id"
        case appStore = "app-store"
    }

    init(teamId: String, profileType: ProfileType, expirationDate: Date? = nil, appIdPrefix: String = "") {
        self.teamId = teamId
        self.profileType = profileType
        self.expirationDate = expirationDate
        self.appIdPrefix = appIdPrefix
    }

    var isExpired: Bool {
        guard let exp = expirationDate else { return false }
        return exp < Date()
    }
}

struct DeviceCompatibility: Sendable {
    struct DeviceTest: Sendable {
        let deviceName: String
        let osVersion: String
        let result: TestResult
        let notes: String

        enum TestResult: String, Sendable {
            case passed
            case passedWithWarnings = "passed_with_warnings"
            case failed
            case notTested = "not_tested"
        }

        init(deviceName: String, osVersion: String, result: TestResult, notes: String = "") {
            self.deviceName = deviceName
            self.osVersion = osVersion
            self.result = result
            self.notes = notes
        }
    }

    var tests: [DeviceTest]

    init(tests: [DeviceTest] = []) { self.tests = tests }

    var passedCount: Int { tests.filter { $0.result == .passed || $0.result == .passedWithWarnings }.count }
    var failedCount: Int { tests.filter { $0.result == .failed }.count }
    var totalCount: Int { tests.count }

    static let requiredDevices: [String] = [
        "MacBook Air M1 — entry-level Apple Silicon",
        "MacBook Pro 14\" M3 Pro — mid-range",
        "Mac Mini M2 — desktop baseline",
        "iMac 24\" — large display",
        "Mac Pro — high-end Intel/AS",
    ]

    mutating func addTest(_ test: DeviceTest) { tests.append(test) }

    var report: String {
        var lines = ["Device Compatibility Report", ""]
        for test in tests {
            lines.append("[\(test.result.rawValue.uppercased())] \(test.deviceName) (macOS \(test.osVersion)) \(test.notes)")
        }
        lines.append("")
        lines.append("Total: \(totalCount), Passed: \(passedCount), Failed: \(failedCount)")
        return lines.joined(separator: "\n")
    }
}
