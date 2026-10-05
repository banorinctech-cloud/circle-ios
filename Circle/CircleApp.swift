import SwiftData
import SwiftUI

@main
struct CircleApp: App {
    var body: some Scene {
        WindowGroup {
            MainTabView()
        }
        .modelContainer(for: [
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
    }
}
