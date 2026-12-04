import Foundation
import UserNotifications
import GlassBridgeKit

/// Posts GlassBridge notifications and routes their taps: permission verdicts and pending phone actions.
@MainActor
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate {
    enum Category {
        static let permission = "PERMISSION"
        static let pendingAction = "PENDING_ACTION"
    }

    enum Choice {
        static let approve = "APPROVE"
        static let deny = "DENY"
    }

    /// Receives an Approve or Deny tap on a permission notification.
    var onVerdict: ((String, Bool) -> Void)?
    /// Receives the stored JSON of a pending phone action the user tapped.
    var onActionTapped: ((String) -> Void)?

    private let center = UNUserNotificationCenter.current()

    /// Registers categories, becomes the delegate, and asks for notification permission.
    func start() {
        let approve = UNNotificationAction(identifier: Choice.approve, title: "Approve", options: [.authenticationRequired])
        let deny = UNNotificationAction(identifier: Choice.deny, title: "Deny", options: [.destructive])
        let permission = UNNotificationCategory(identifier: Category.permission, actions: [approve, deny], intentIdentifiers: [])
        let pending = UNNotificationCategory(identifier: Category.pendingAction, actions: [], intentIdentifiers: [])
        center.setNotificationCategories([permission, pending])
        center.delegate = self
        Task { _ = try? await self.center.requestAuthorization(options: [.alert, .sound]) }
    }

    func postPermission(_ request: PermissionRequest) {
        let content = UNMutableNotificationContent()
        content.title = "Claude wants to…"
        content.body = promptSummary(request)
        content.categoryIdentifier = Category.permission
        content.userInfo = ["requestId": request.requestId]
        let notification = UNNotificationRequest(identifier: "perm-\(request.requestId)", content: content, trigger: nil)
        Task { try? await self.center.add(notification) }
    }

    func removePermission(_ requestId: String) {
        center.removeDeliveredNotifications(withIdentifiers: ["perm-\(requestId)"])
    }

    /// Returns false when iOS refused the notification, so the caller can report it.
    func postPendingAction(id: String, summary: String, actionJSON: String) async -> Bool {
        let content = UNMutableNotificationContent()
        content.body = "Tap to \(summary)"
        content.categoryIdentifier = Category.pendingAction
        content.userInfo = ["action": actionJSON]
        let notification = UNNotificationRequest(identifier: "act-\(id)", content: content, trigger: nil)
        do {
            try await center.add(notification)
            return true
        } catch {
            return false
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let content = response.notification.request.content
        await route(
            category: content.categoryIdentifier,
            choice: response.actionIdentifier,
            requestId: content.userInfo["requestId"] as? String,
            actionJSON: content.userInfo["action"] as? String
        )
    }

    private func route(category: String, choice: String, requestId: String?, actionJSON: String?) {
        if category == Category.permission, let requestId {
            switch choice {
            case Choice.approve: onVerdict?(requestId, true)
            case Choice.deny: onVerdict?(requestId, false)
            default: break
            }
        } else if category == Category.pendingAction, choice == UNNotificationDefaultActionIdentifier, let actionJSON {
            onActionTapped?(actionJSON)
        }
    }
}
