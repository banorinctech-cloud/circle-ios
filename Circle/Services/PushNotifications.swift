import UIKit
import UserNotifications

/// APNs registration and device-token upload for push notifications.
/// The backend relay sends pushes via Apple's servers; this class gets the
/// device token to the `device_tokens` table so the relay knows where to send.
final class PushNotifications: NSObject, UNUserNotificationCenterDelegate {
    static let shared = PushNotifications()

    /// The most recent APNs token, kept so it can be re-registered after
    /// the identity changes (sign-out, Apple restore) without a relaunch.
    private(set) var lastToken: String?

    /// Requests notification permission, then registers with APNs.
    /// Call once the user is onboarded (needs a Supabase session so the
    /// token can be tied to their user id).
    func requestAuthorization() {
        UNUserNotificationCenter.current().delegate = self
        UNUserNotificationCenter.current().requestAuthorization(
            options: [.alert, .sound, .badge]
        ) { granted, _ in
            guard granted else { return }
            DispatchQueue.main.async {
                UIApplication.shared.registerForRemoteNotifications()
            }
        }
    }

    /// Forwards the APNs device token to the backend.
    func didRegister(deviceToken: Data) {
        let token = deviceToken.map { String(format: "%02.2hhx", $0) }.joined()
        lastToken = token
        Task { await SupabaseService.shared.registerDeviceToken(token) }
    }

    /// Human-readable notification permission, for the Profile screen.
    func permissionText() async -> String {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .authorized: return "Allowed"
        case .denied: return "Off — enable in Settings"
        case .notDetermined: return "Not asked yet"
        case .provisional: return "Quiet delivery"
        case .ephemeral: return "Temporary"
        @unknown default: return "Unknown"
        }
    }

    // MARK: - UNUserNotificationCenterDelegate

    /// Show pushes as banners even when the app is in the foreground.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .badge]
    }

    /// The user tapped a notification: hand its event/circle ids to the app.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let info = response.notification.request.content.userInfo
        let circleId = info["circle_id"] as? String
        let eventId = info["event_id"] as? String
        await SupabaseService.shared.handlePushTap(circleId: circleId, eventId: eventId)
    }
}
