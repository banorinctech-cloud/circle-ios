import Foundation
import SwiftData

/// In-memory container for SwiftUI previews.
enum PreviewHelper {
    @MainActor
    static func container() -> ModelContainer {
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
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try! ModelContainer(for: schema, configurations: [configuration])
        SeedData.seed(container.mainContext)
        return container
    }
}
