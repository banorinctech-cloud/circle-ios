import Foundation
import SwiftData

/// One circle invited to one event.
@Model
final class EventInvite {
    @Attribute(.unique) var id: UUID
    var invitedAt: Date
    var event: Event?
    var circleGroup: CircleGroup?

    init(
        id: UUID = UUID(),
        invitedAt: Date = Date(),
        event: Event? = nil,
        circleGroup: CircleGroup? = nil
    ) {
        self.id = id
        self.invitedAt = invitedAt
        self.event = event
        self.circleGroup = circleGroup
    }
}
