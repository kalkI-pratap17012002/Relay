import Foundation
import ScreenCaptureKit
import AppKit

@MainActor
final class WindowPicker: ObservableObject {
    @Published var windows: [WindowInfo] = []

    struct WindowInfo: Identifiable, Sendable {
        let id: CGWindowID
        let title: String
        let appName: String
        let scWindow: SCWindow

        var displayName: String {
            if title.isEmpty { return appName }
            return "\(appName) — \(title)"
        }
    }

    func refresh() async {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            windows = content.windows
                .filter { $0.isOnScreen && $0.frame.width > 100 && $0.frame.height > 100 }
                .compactMap { window in
                    WindowInfo(
                        id: window.windowID,
                        title: window.title ?? "",
                        appName: window.owningApplication?.applicationName ?? "Unknown",
                        scWindow: window
                    )
                }
                .sorted { $0.displayName < $1.displayName }
        } catch {
            windows = []
        }
    }
}
