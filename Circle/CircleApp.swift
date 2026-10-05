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
        // CloudKit: private database syncs the user's data across their devices.
        // Shared circles (CKShare) build on this in the next phase.
        let configuration = ModelConfiguration(schema: schema, cloudKitDatabase: .automatic)
        do {
            return try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            // Fall back to a separate local-only store if CloudKit init fails.
            let localURL = URL.applicationSupportDirectory.appending(path: "CircleLocal.store")
            let local = ModelConfiguration(schema: schema, url: localURL, cloudKitDatabase: .none)
            return try! ModelContainer(for: schema, configurations: [local])
        }
    }()

    var body: some Scene {
        WindowGroup {
            MainTabView()
        }
        .modelContainer(container)
    }
}
