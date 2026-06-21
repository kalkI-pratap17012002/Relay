import SwiftUI
import RelayShared

@MainActor
final class AppState: ObservableObject {
    let discoveryManager = DiscoveryManager()
    let trustStore = TrustStore()
    let transferManager = TransferManager()
    let screenCapture = ScreenCapture()
    let speechTranscriber = SpeechTranscriber()
    let notificationManager = NotificationManager()
    lazy var encodePipeline = EncodePipeline(screenCapture: screenCapture)
    lazy var lifecycleManager = AppLifecycleManager(discoveryManager: discoveryManager)

    func setup() async {
        await notificationManager.requestAuthorization()
    }
}

@main
struct RelayApp: App {
    @StateObject private var appState = AppState()
    @AppStorage("showMenuBarExtra") private var showMenuBarExtra = true

    var body: some Scene {
        WindowGroup {
            ContentView(
                discoveryManager: appState.discoveryManager,
                trustStore: appState.trustStore,
                transferManager: appState.transferManager,
                screenCapture: appState.screenCapture,
                encodePipeline: appState.encodePipeline,
                speechTranscriber: appState.speechTranscriber
            )
            .frame(minWidth: 500, minHeight: 400)
            .task {
                await appState.setup()
            }
        }
        .windowStyle(.titleBar)
        .commands {
            KeyboardShortcutCommands(discoveryManager: appState.discoveryManager)
        }

        Settings {
            SettingsView()
        }

        MenuBarExtra("Relay", systemImage: "antenna.radiowaves.left.and.right", isInserted: $showMenuBarExtra) {
            RelayMenuBarExtra(
                discoveryManager: appState.discoveryManager,
                transferManager: appState.transferManager,
                screenCapture: appState.screenCapture,
                encodePipeline: appState.encodePipeline
            )
        }
        .menuBarExtraStyle(.window)
    }
}
