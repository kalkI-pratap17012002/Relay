import Foundation

struct PerformanceSnapshot: Sendable {
    let timestamp: Date
    let cpuUsage: Double
    let memoryUsageMB: Double
    let memoryPeakMB: Double
    let thermalState: String
    let uptime: TimeInterval

    init(
        timestamp: Date = Date(),
        cpuUsage: Double = 0,
        memoryUsageMB: Double = 0,
        memoryPeakMB: Double = 0,
        thermalState: String = "nominal",
        uptime: TimeInterval = 0
    ) {
        self.timestamp = timestamp
        self.cpuUsage = cpuUsage
        self.memoryUsageMB = memoryUsageMB
        self.memoryPeakMB = memoryPeakMB
        self.thermalState = thermalState
        self.uptime = uptime
    }

    var summary: String {
        "CPU: \(String(format: "%.1f%%", cpuUsage)), Memory: \(String(format: "%.1fMB", memoryUsageMB)), Thermal: \(thermalState)"
    }
}

struct ProfilingSession: Sendable {
    let id: String
    let name: String
    let startedAt: Date
    var snapshots: [PerformanceSnapshot]

    init(id: String = UUID().uuidString, name: String, startedAt: Date = Date(), snapshots: [PerformanceSnapshot] = []) {
        self.id = id
        self.name = name
        self.startedAt = startedAt
        self.snapshots = snapshots
    }

    var duration: TimeInterval { Date().timeIntervalSince(startedAt) }
    var snapshotCount: Int { snapshots.count }

    var averageCPU: Double {
        guard !snapshots.isEmpty else { return 0 }
        return snapshots.map(\.cpuUsage).reduce(0, +) / Double(snapshots.count)
    }

    var peakMemoryMB: Double { snapshots.map(\.memoryUsageMB).max() ?? 0 }

    var averageMemoryMB: Double {
        guard !snapshots.isEmpty else { return 0 }
        return snapshots.map(\.memoryUsageMB).reduce(0, +) / Double(snapshots.count)
    }

    var report: String {
        """
        Profiling Report: \(name)
        Duration: \(String(format: "%.1f", duration))s (\(snapshotCount) samples)
        CPU: avg \(String(format: "%.1f%%", averageCPU))
        Memory: avg \(String(format: "%.1fMB", averageMemoryMB)), peak \(String(format: "%.1fMB", peakMemoryMB))
        """
    }
}

@MainActor
final class PerformanceProfiler: ObservableObject {
    @Published private(set) var isRunning: Bool = false
    @Published private(set) var currentSession: ProfilingSession?
    @Published private(set) var sessionHistory: [ProfilingSession] = []

    private var timer: DispatchSourceTimer?
    private let queue = DispatchQueue(label: "com.relay.macos.profiler")
    private let sampleInterval: TimeInterval

    init(sampleInterval: TimeInterval = 2.0) {
        self.sampleInterval = sampleInterval
    }

    func startProfiling(name: String) {
        guard !isRunning else { return }
        isRunning = true
        currentSession = ProfilingSession(name: name)

        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: sampleInterval)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            let snapshot = self.captureSnapshotSync()
            Task { @MainActor in
                self.currentSession?.snapshots.append(snapshot)
            }
        }
        timer.resume()
        self.timer = timer
    }

    func stopProfiling() -> ProfilingSession? {
        guard isRunning else { return nil }
        timer?.cancel()
        timer = nil
        isRunning = false

        let snapshot = captureSnapshotSync()
        currentSession?.snapshots.append(snapshot)

        let session = currentSession
        if let session {
            sessionHistory.append(session)
        }
        currentSession = nil
        return session
    }

    func captureSnapshot() -> PerformanceSnapshot {
        captureSnapshotSync()
    }

    func clearHistory() {
        sessionHistory.removeAll()
    }

    // MARK: - System Metrics

    private func captureSnapshotSync() -> PerformanceSnapshot {
        PerformanceSnapshot(
            cpuUsage: currentCPUUsage(),
            memoryUsageMB: currentMemoryUsageMB(),
            memoryPeakMB: peakMemoryUsageMB(),
            thermalState: currentThermalState(),
            uptime: currentSession?.duration ?? 0
        )
    }

    func currentMemoryUsageMB() -> Double {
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

    func peakMemoryUsageMB() -> Double {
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

    func currentCPUUsage() -> Double {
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

    func currentThermalState() -> String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return "nominal"
        case .fair: return "fair"
        case .serious: return "serious"
        case .critical: return "critical"
        @unknown default: return "unknown"
        }
    }
}
