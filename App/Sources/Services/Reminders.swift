import AppKit
import UserNotifications

/// The optional daily reminder. Notification permission is asked for only when the person turns it on.
@MainActor
enum Reminders {
    private static let identifier = "com.macloving.dayleaf.daily"

    enum Status { case notAsked, allowed, denied }

    static func status() async -> Status {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: return .allowed
        case .denied: return .denied
        default: return .notAsked
        }
    }

    /// Asks for permission if needed and schedules the reminder. Returns whether it is scheduled.
    static func enable(minutes: Int) async -> Bool {
        let center = UNUserNotificationCenter.current()
        if await status() == .notAsked {
            let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            guard granted else { return false }
        }
        guard await status() == .allowed else { return false }
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        let content = UNMutableNotificationContent()
        content.title = "Dayleaf"
        content.body = "A few lines about today?"
        content.sound = nil
        var components = DateComponents()
        components.hour = minutes / 60
        components.minute = minutes % 60
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
        do {
            try await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
            return true
        } catch {
            return false
        }
    }

    static func disable() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier])
    }

    static func openSystemSettings() {
        let id = Bundle.main.bundleIdentifier ?? "com.macloving.dayleaf"
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)") {
            NSWorkspace.shared.open(url)
        }
    }
}
