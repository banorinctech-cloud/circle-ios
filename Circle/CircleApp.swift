import SwiftData
import SwiftUI

@main
struct CircleApp: App {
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
                } else {
                    MainTabView()
                        .environmentObject(supabase)
                        .task {
                            supabase.configure(container: container)
                            await supabase.start(displayName: displayName)
                        }
                }
            }
            .onOpenURL { url in
                // Works during onboarding too: the invite is held and
                // drained once start() finishes after the name is set.
                Task { await supabase.handleInviteURL(url) }
            }
        }
        .modelContainer(container)
    }
}
