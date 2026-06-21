import Foundation
import AppKit
import ServiceManagement
import Combine

@MainActor
final class AppLifecycleManager: ObservableObject {
    @Published var launchAtLogin: Bool = false {
        didSet {
            updateLoginItem()
        }
    }
    @Published private(set) var isReconnecting = false

    private let discoveryManager: DiscoveryManager
    private var workspaceObservers: [NSObjectProtocol] = []

    init(discoveryManager: DiscoveryManager) {
        self.discoveryManager = discoveryManager
        loadLoginItemState()
        registerForWorkspaceNotifications()
    }

    deinit {
        for observer in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    private func registerForWorkspaceNotifications() {
        let center = NSWorkspace.shared.notificationCenter

        let sleepObserver = center.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleSleep()
            }
        }
        workspaceObservers.append(sleepObserver)

        let wakeObserver = center.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleWake()
            }
        }
        workspaceObservers.append(wakeObserver)

        let activeObserver = center.addObserver(
            forName: NSWorkspace.sessionDidBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleSessionActive()
            }
        }
        workspaceObservers.append(activeObserver)
    }

    private func handleSleep() {
        discoveryManager.stopDiscovery()
    }

    private func handleWake() {
        isReconnecting = true
        Task {
            try? await Task.sleep(for: .seconds(2))
            discoveryManager.refresh()
            isReconnecting = false
        }
    }

    private func handleSessionActive() {
        if !discoveryManager.isScanning {
            discoveryManager.startDiscovery()
        }
    }

    private func loadLoginItemState() {
        if #available(macOS 13.0, *) {
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    private func updateLoginItem() {
        if #available(macOS 13.0, *) {
            do {
                if launchAtLogin {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                print("Failed to update login item: \(error)")
            }
        }
    }
}
