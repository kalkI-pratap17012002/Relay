import Foundation
import UserNotifications

@MainActor
final class NotificationManager: ObservableObject {
    @Published private(set) var isAuthorized = false

    static let transferCategory = "TRANSFER"
    static let castCategory = "CAST"
    static let acceptAction = "ACCEPT"
    static let rejectAction = "REJECT"

    func requestAuthorization() async {
        do {
            let granted = try await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound, .badge])
            isAuthorized = granted
            if granted {
                registerCategories()
            }
        } catch {
            isAuthorized = false
        }
    }

    func checkAuthorization() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        isAuthorized = settings.authorizationStatus == .authorized
    }

    func notifyIncomingTransfer(from deviceName: String, fileName: String, fileSize: String) {
        guard isAuthorized else { return }

        let content = UNMutableNotificationContent()
        content.title = "Incoming File"
        content.body = "\(deviceName) wants to send \(fileName) (\(fileSize))"
        content.sound = .default
        content.categoryIdentifier = Self.transferCategory

        let request = UNNotificationRequest(
            identifier: "transfer-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    func notifyTransferComplete(fileName: String, direction: String) {
        guard isAuthorized else { return }

        let content = UNMutableNotificationContent()
        content.title = "Transfer Complete"
        content.body = direction == "sending"
            ? "\(fileName) sent successfully"
            : "\(fileName) received successfully"
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "transfer-done-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    func notifyIncomingCast(from deviceName: String) {
        guard isAuthorized else { return }

        let content = UNMutableNotificationContent()
        content.title = "Cast Invitation"
        content.body = "\(deviceName) wants to cast their screen"
        content.sound = .default
        content.categoryIdentifier = Self.castCategory

        let request = UNNotificationRequest(
            identifier: "cast-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    func notifyCastEnded(deviceName: String) {
        guard isAuthorized else { return }

        let content = UNMutableNotificationContent()
        content.title = "Cast Ended"
        content.body = "Cast from \(deviceName) has ended"
        content.sound = nil

        let request = UNNotificationRequest(
            identifier: "cast-end-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    private func registerCategories() {
        let acceptAction = UNNotificationAction(
            identifier: Self.acceptAction,
            title: "Accept",
            options: [.foreground]
        )
        let rejectAction = UNNotificationAction(
            identifier: Self.rejectAction,
            title: "Reject",
            options: [.destructive]
        )

        let transferCategory = UNNotificationCategory(
            identifier: Self.transferCategory,
            actions: [acceptAction, rejectAction],
            intentIdentifiers: []
        )
        let castCategory = UNNotificationCategory(
            identifier: Self.castCategory,
            actions: [acceptAction, rejectAction],
            intentIdentifiers: []
        )

        UNUserNotificationCenter.current().setNotificationCategories([transferCategory, castCategory])
    }
}
