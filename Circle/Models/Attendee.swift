import Foundation
import SwiftData

/// Verified presence at an event (QR scan, geofence, or manual).
@Model
final class Attendee {
    @Attribute(.unique) var id: UUID
    var guestName: String
    var checkedInAt: Date
    var method: CheckInMethod
    var event: Event?
    /// Stored copy of event?.id — see EventPhoto.eventId (Dec 1, 2026):
    /// filtering on the relationship was a block predicate that forced a
    /// full-table in-memory scan on the main thread (watchdog 0x8BADF00D).
    var eventId: UUID = UUID()

    init(
        id: UUID = UUID(),
        guestName: String,
        checkedInAt: Date = Date(),
        method: CheckInMethod = .manual,
        event: Event? = nil
    ) {
        self.id = id
        self.guestName = guestName
        self.checkedInAt = checkedInAt
        self.method = method
        self.event = event
        self.eventId = event?.id ?? UUID()
    }
}
