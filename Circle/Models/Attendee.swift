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
    }
}
