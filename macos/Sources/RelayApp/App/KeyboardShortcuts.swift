import SwiftUI
import AppKit

struct KeyboardShortcutCommands: Commands {
    @ObservedObject var discoveryManager: DiscoveryManager

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("Refresh Devices") {
                Task { @MainActor in
                    discoveryManager.refresh()
                }
            }
            .keyboardShortcut("r", modifiers: [.command])
        }

        CommandMenu("Cast") {
            Button("Start/Stop Capture") {
                NotificationCenter.default.post(name: .toggleCapture, object: nil)
            }
            .keyboardShortcut("k", modifiers: [.command, .shift])

            Button("Request Key Frame") {
                NotificationCenter.default.post(name: .requestKeyFrame, object: nil)
            }
            .keyboardShortcut("f", modifiers: [.command, .shift])
        }

        CommandMenu("Transfer") {
            Button("Send File...") {
                NotificationCenter.default.post(name: .sendFile, object: nil)
            }
            .keyboardShortcut("u", modifiers: [.command])
        }
    }
}

extension Notification.Name {
    static let toggleCapture = Notification.Name("relay.toggleCapture")
    static let requestKeyFrame = Notification.Name("relay.requestKeyFrame")
    static let sendFile = Notification.Name("relay.sendFile")
}
