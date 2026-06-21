import Foundation

public struct PerformanceSnapshot: Sendable {
    public let timestamp: Date
    public let cpuUsage: Double
    public let memoryUsageMB: Double
    public let memoryPeakMB: Double
    public let thermalState: String
    public let batteryLevel: Float
    public let batteryCharging: Bool
    public let uptime: TimeInterval

    public init(
        timestamp: Date = Date(),
        cpuUsage: Double = 0,
        memoryUsageMB: Double = 0,
        memoryPeakMB: Double = 0,
        thermalState: String = "nominal",
        batteryLevel: Float = -1,
        batteryCharging: Bool = false,
        uptime: TimeInterval = 0
    ) {
        self.timestamp = timestamp
        self.cpuUsage = cpuUsage
        self.memoryUsageMB = memoryUsageMB
        self.memoryPeakMB = memoryPeakMB
        self.thermalState = thermalState
        self.batteryLevel = batteryLevel
        self.batteryCharging = batteryCharging
        self.uptime = uptime
    }

    public var summary: String {
        "CPU: \(String(format: "%.1f%%", cpuUsage)), Memory: \(String(format: "%.1fMB", memoryUsageMB)), Thermal: \(thermalState), Battery: \(batteryLevel >= 0 ? "\(Int(batteryLevel * 100))%" : "N/A")"
    }
}

public struct ProfilingSession: Sendable {
    public let id: String
    public let name: String
    public let startedAt: Date
    public var snapshots: [PerformanceSnapshot]

    public init(id: String = UUID().uuidString, name: String, startedAt: Date = Date(), snapshots: [PerformanceSnapshot] = []) {
        self.id = id
        self.name = name
        self.startedAt = startedAt
        self.snapshots = snapshots
    }

    public var duration: TimeInterval { Date().timeIntervalSince(startedAt) }
    public var snapshotCount: Int { snapshots.count }

    public var averageCPU: Double {
        guard !snapshots.isEmpty else { return 0 }
        return snapshots.map(\.cpuUsage).reduce(0, +) / Double(snapshots.count)
    }

    public var peakMemoryMB: Double {
        snapshots.map(\.memoryUsageMB).max() ?? 0
    }

    public var averageMemoryMB: Double {
        guard !snapshots.isEmpty else { return 0 }
        return snapshots.map(\.memoryUsageMB).reduce(0, +) / Double(snapshots.count)
    }

    public var batteryDrain: Float {
        guard let first = snapshots.first, let last = snapshots.last,
              first.batteryLevel >= 0, last.batteryLevel >= 0 else { return 0 }
        return first.batteryLevel - last.batteryLevel
    }

    public var report: String {
        """
        Profiling Report: \(name)
        Duration: \(String(format: "%.1f", duration))s (\(snapshotCount) samples)
        CPU: avg \(String(format: "%.1f%%", averageCPU))
        Memory: avg \(String(format: "%.1fMB", averageMemoryMB)), peak \(String(format: "%.1fMB", peakMemoryMB))
        Battery drain: \(String(format: "%.1f%%", batteryDrain * 100))
        """
    }
}

public final class PerformanceProfiler: @unchecked Sendable {
    public private(set) var isRunning: Bool = false
    public private(set) var currentSession: ProfilingSession?
    public private(set) var sessionHistory: [ProfilingSession] = []

    public var onSnapshot: ((PerformanceSnapshot) -> Void)?

    private var timer: DispatchSourceTimer?
    private var startMemory: Double = 0
    private let queue = DispatchQueue(label: "com.relay.ios.profiler")
    private let sampleInterval: TimeInterval

    public init(sampleInterval: TimeInterval = 2.0) {
        self.sampleInterval = sampleInterval
    }

    public func startProfiling(name: String) {
        guard !isRunning else { return }
        isRunning = true
        startMemory = currentMemoryUsageMB()
        currentSession = ProfilingSession(name: name)

        #if os(iOS)
        UIDevice.current.isBatteryMonitoringEnabled = true
        #endif

        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: sampleInterval)
        timer.setEventHandler { [weak self] in
            self?.captureSnapshot()
        }
        timer.resume()
        self.timer = timer
    }

    public func stopProfiling() -> ProfilingSession? {
        guard isRunning else { return nil }
        timer?.cancel()
        timer = nil
        isRunning = false

        captureSnapshot()

        let session = currentSession
        if let session {
            sessionHistory.append(session)
        }
        currentSession = nil
        return session
    }

    public func captureSnapshot() -> PerformanceSnapshot {
        let snapshot = PerformanceSnapshot(
            cpuUsage: currentCPUUsage(),
            memoryUsageMB: currentMemoryUsageMB(),
            memoryPeakMB: peakMemoryUsageMB(),
            thermalState: currentThermalState(),
            batteryLevel: currentBatteryLevel(),
            batteryCharging: isBatteryCharging(),
            uptime: currentSession?.duration ?? 0
        )

        currentSession?.snapshots.append(snapshot)
        onSnapshot?(snapshot)
        return snapshot
    }

    public func clearHistory() {
        sessionHistory.removeAll()
    }

    // MARK: - System Metrics

    public func currentMemoryUsageMB() -> Double {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size) / 4
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        return Double(info.resident_size) / 1_048_576
    }

    public func peakMemoryUsageMB() -> Double {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size) / 4
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        return Double(info.resident_size_max) / 1_048_576
    }

    public func currentCPUUsage() -> Double {
        var threadList: thread_act_array_t?
        var threadCount: mach_msg_type_number_t = 0

        guard task_threads(mach_task_self_, &threadList, &threadCount) == KERN_SUCCESS,
              let threads = threadList else { return 0 }

        var totalUsage: Double = 0
        for i in 0..<Int(threadCount) {
            var info = thread_basic_info()
            var infoCount = mach_msg_type_number_t(MemoryLayout<thread_basic_info_data_t>.size / MemoryLayout<natural_t>.size)
            let result = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: integer_t.self, capacity: Int(infoCount)) {
                    thread_info(threads[i], thread_flavor_t(THREAD_BASIC_INFO), $0, &infoCount)
                }
            }
            if result == KERN_SUCCESS && info.flags & TH_FLAGS_IDLE == 0 {
                totalUsage += Double(info.cpu_usage) / Double(TH_USAGE_SCALE) * 100
            }
        }

        vm_deallocate(mach_task_self_, vm_address_t(bitPattern: threads), vm_size_t(threadCount) * vm_size_t(MemoryLayout<thread_t>.size))
        return totalUsage
    }

    public func currentThermalState() -> String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return "nominal"
        case .fair: return "fair"
        case .serious: return "serious"
        case .critical: return "critical"
        @unknown default: return "unknown"
        }
    }

    public func currentBatteryLevel() -> Float {
        #if os(iOS)
        return UIDevice.current.batteryLevel
        #else
        return -1
        #endif
    }

    public func isBatteryCharging() -> Bool {
        #if os(iOS)
        let state = UIDevice.current.batteryState
        return state == .charging || state == .full
        #else
        return false
        #endif
    }
}
