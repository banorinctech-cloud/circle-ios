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
    @AppStorage("circle.displayName") private var displayName = "You"

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environmentObject(supabase)
                .task {
                    supabase.configure(container: container)
                    await supabase.start(displayName: displayName)
                }
                .onOpenURL { url in
                    Task { await supabase.handleInviteURL(url) }
                }
        }
        .modelContainer(container)
    }
}
