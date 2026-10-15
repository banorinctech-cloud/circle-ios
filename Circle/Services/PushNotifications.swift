import UIKit
import UserNotifications

/// APNs registration and device-token upload for push notifications.
/// The backend relay sends pushes via Apple's servers; this class gets the
/// device token to the `device_tokens` table so the relay knows where to send.
final class PushNotifications: NSObject, UNUserNotificationCenterDelegate {
    static let shared = PushNotifications()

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
        Task { await SupabaseService.shared.registerDeviceToken(token) }
    }

    // MARK: - UNUserNotificationCenterDelegate

    /// Show pushes as banners even when the app is in the foreground.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .badge]
    }
}
