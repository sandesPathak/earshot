import UserNotifications

/// Local notifications, so counts and alarms reach you while the phone is locked.
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()
    private static let urgentKey = "urgent"

    func requestAuthorization() async {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
    }

    /// `urgent` notifications also show while the app is open; routine ones only in the background.
    func post(title: String, body: String, urgent: Bool) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.userInfo = [Self.urgentKey: urgent]
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        let urgent = notification.request.content.userInfo[Self.urgentKey] as? Bool ?? false
        return urgent ? [.banner, .sound, .list] : []
    }
}
