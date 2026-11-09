import Foundation
import SwiftData

@Model
final class Event {
    @Attribute(.unique) var id: UUID
    var title: String
    var details: String
    var startsAt: Date
    var endsAt: Date
    var locationName: String
    var latitude: Double
    var longitude: Double
    /// Geofence radius in meters used for location check-in.
    var geofenceRadius: Double
    var plusOnesAllowed: Bool
    /// Short code encoded in the admission QR.
    var admissionCode: String
    var recurrence: Recurrence
    /// The local user's RSVP.
    var myRSVP: RSVPStatus
    var createdAt: Date
    /// Server-side creator (events.created_by). Drives the client-side
    /// can-manage-event gate, mirroring can_manage_event: the creator may
    /// manage the event even when they own none of its circles. Nil for
    /// legacy local rows until the next pull fills it in.
    var createdBy: UUID? = nil

    @Relationship(deleteRule: .cascade, inverse: \EventInvite.event)
    var invites: [EventInvite] = []
    @Relationship(deleteRule: .cascade, inverse: \RSVP.event)
    var rsvps: [RSVP] = []
    @Relationship(deleteRule: .cascade, inverse: \Attendee.event)
    var attendees: [Attendee] = []
    @Relationship(deleteRule: .cascade, inverse: \ChatMessage.event)
    var messages: [ChatMessage] = []
    @Relationship(deleteRule: .cascade, inverse: \EventPhoto.event)
    var photos: [EventPhoto] = []
    @Relationship(deleteRule: .cascade, inverse: \Expense.event)
    var expenses: [Expense] = []

    init(
        id: UUID = UUID(),
        title: String,
        details: String = "",
        startsAt: Date = Date(),
        endsAt: Date = Date().addingTimeInterval(3600),
        locationName: String = "",
        latitude: Double = 0,
        longitude: Double = 0,
        geofenceRadius: Double = 100,
        plusOnesAllowed: Bool = true,
        admissionCode: String = String(UUID().uuidString.prefix(8)).uppercased(),
        recurrence: Recurrence = .none,
        myRSVP: RSVPStatus = .none,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.details = details
        self.startsAt = startsAt
        self.endsAt = endsAt
        self.locationName = locationName
        self.latitude = latitude
        self.longitude = longitude
        self.geofenceRadius = geofenceRadius
        self.plusOnesAllowed = plusOnesAllowed
        self.admissionCode = admissionCode
        self.recurrence = recurrence
        self.myRSVP = myRSVP
        self.createdAt = createdAt
    }

    var isPast: Bool { endsAt < Date() }

    var invitedCircleNames: String {
        invites.compactMap { $0.circleGroup?.name }.joined(separator: ", ")
    }

    var goingCount: Int {
        rsvps.filter { $0.status == .going }.count
    }
}
