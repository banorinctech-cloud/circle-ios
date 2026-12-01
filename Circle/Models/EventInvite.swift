import Foundation
import SwiftData

/// One circle invited to one event.
@Model
final class EventInvite {
    @Attribute(.unique) var id: UUID
    var invitedAt: Date
    var event: Event?
    var circleGroup: CircleGroup?
    /// Stored copy of circleGroup?.id — see EventPhoto.eventId (Dec 1,
    /// 2026): filtering on the relationship was a block predicate that
    /// forced a full-table in-memory scan on the main thread (watchdog
    /// 0x8BADF00D). Equality on this plain attribute translates to SQL.
    /// Rows written before this column existed are repaired by
    /// backfillChildForeignKeys() in start().
    var circleId: UUID = UUID()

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
        self.circleId = circleGroup?.id ?? UUID()
    }
}
