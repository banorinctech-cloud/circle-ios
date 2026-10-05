import Foundation
import SwiftData

/// A guest's RSVP to an event. RSVP "going" means assumed attendance;
/// actual presence is verified separately via `Attendee`.
@Model
final class RSVP {
    @Attribute(.unique) var id: UUID
    var guestName: String
    var status: RSVPStatus
    var plusOneCount: Int
    /// Comma-separated plus-one names.
    var plusOneNames: String
    /// True once a host has vouched this guest (or plus-one) into a circle.
    var vouched: Bool
    /// The linked Supabase profile id when this RSVP belongs to a real app user.
    var userId: UUID?
    var respondedAt: Date
    var event: Event?

    init(
        id: UUID = UUID(),
        guestName: String,
        status: RSVPStatus = .none,
        plusOneCount: Int = 0,
        plusOneNames: String = "",
        vouched: Bool = false,
        userId: UUID? = nil,
        respondedAt: Date = Date(),
        event: Event? = nil
    ) {
        self.id = id
        self.guestName = guestName
        self.status = status
        self.plusOneCount = plusOneCount
        self.plusOneNames = plusOneNames
        self.vouched = vouched
        self.userId = userId
        self.respondedAt = respondedAt
        self.event = event
    }
}
