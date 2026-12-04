import SwiftData
import SwiftUI
import UIKit
import UserNotifications

/// Forwards APNs lifecycle events to PushNotifications.
final class CircleAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // Must be set before launch finishes so a tap that cold-starts the
        // app is delivered to didReceive.
        UNUserNotificationCenter.current().delegate = PushNotifications.shared
        return true
    }

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        PushNotifications.shared.didRegister(deviceToken: deviceToken)
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        // Push unavailable (e.g. simulator) — not fatal, app works without it.
    }
}

@main
struct CircleApp: App {
    @UIApplicationDelegateAdaptor(CircleAppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    let container: ModelContainer = {
        let schema = Schema([
            CircleGroup.self,
            CircleMember.self,
            Event.self,
            EventInvite.self,
            RSVP.self,
            Attendee.self,
            ChatMessage.self,
            EventPhoto.self,
            Expense.self,
        ])
        return try! ModelContainer(for: schema)
    }()

    @StateObject private var supabase: SupabaseService =
        MainActor.assumeIsolated { SupabaseService.shared }
    @AppStorage("circle.displayName") private var displayName = ""
    /// Launch splash; the real UI loads underneath it from the first frame.
    @State private var showSplash = true

    /// True until the user has set a real name: fresh installs, plus the
    /// legacy "You" default from before name onboarding existed.
    private var needsName: Bool {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed == "You"
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if needsName {
                    OnboardingView()
                        .environmentObject(supabase)
                } else {
                    MainTabView()
                        .environmentObject(supabase)
                        .task {
                            supabase.configure(container: container)
                            await supabase.start(displayName: displayName)
                            PushNotifications.shared.requestAuthorization()
                        }
                }
            }
            .overlay {
                if showSplash {
                    SplashView()
                        .transition(.opacity)
                        .zIndex(1)
                }
            }
            .task {
                try? await Task.sleep(for: .seconds(1.8))
                withAnimation(.easeOut(duration: 0.4)) { showSplash = false }
            }
            .onOpenURL { url in
                // Works during onboarding too: the invite is held and
                // drained once start() finishes after the name is set.
                Task { await supabase.handleInviteURL(url) }
            }
            .onChange(of: scenePhase) { _, phase in
                // Pushes set the badge to 1; clear it when the app is opened.
                if phase == .active {
                    Task { try? await UNUserNotificationCenter.current().setBadgeCount(0) }
                }
            }
        }
        .modelContainer(container)
    }
}
