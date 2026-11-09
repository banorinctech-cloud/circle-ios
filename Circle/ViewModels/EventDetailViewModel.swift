import Foundation
import SwiftData

/// RSVP, check-in, and vouch logic for a single event.
@Observable
final class EventDetailViewModel {
    let event: Event
    var myName: String

    init(event: Event, myName: String = "You") {
        self.event = event
        self.myName = myName
    }

    var goingRSVPs: [RSVP] {
        event.rsvps.filter { $0.status == .going }
    }

    var maybeRSVPs: [RSVP] {
        event.rsvps.filter { $0.status == .maybe }
    }

    var declinedRSVPs: [RSVP] {
        event.rsvps.filter { $0.status == .declined }
    }

    var isCheckedIn: Bool {
        event.attendees.contains { $0.guestName == myName }
    }

    /// Records the local user's RSVP (RSVP = assumed attendance).
    func setRSVP(_ status: RSVPStatus, context: ModelContext) {
        event.myRSVP = status
        if let existing = event.rsvps.first(where: { $0.guestName == myName }) {
            existing.status = status
            existing.respondedAt = .now
        } else {
            let rsvp = RSVP(guestName: myName, status: status, event: event)
            context.insert(rsvp)
            event.rsvps.append(rsvp)
        }
        try? context.save()
    }

    /// Records verified presence via QR, geofence, or manual entry.
    func checkIn(method: CheckInMethod, context: ModelContext, guestName: String? = nil) {
        let name = guestName ?? myName
        guard !event.attendees.contains(where: { $0.guestName == name }) else { return }
        let attendee = Attendee(guestName: name, method: method, event: event)
        context.insert(attendee)
        event.attendees.append(attendee)
        try? context.save()
    }

    /// Vouches a guest into a circle, making them a full member.
    /// The caller must sync the circle afterwards (syncCircle) — the
    /// member row only exists server-side once that upsert lands.
    /// addedByUserId matters for RLS: circle_members_insert lets a
    /// non-manager vouch only when added_by_user_id is the voucher, the
    /// role is 'member', and the circle's invite policy is public. The
    /// UI gates the button with canVouch(into:) for the same cases, so
    /// a tap that would be rejected server-side is never offered.
    func vouch(_ rsvp: RSVP, into circle: CircleGroup, context: ModelContext,
               addedByUserId: UUID? = nil, addedByName: String = "") {
        guard !rsvp.vouched else { return }
        let member = CircleMember(name: rsvp.guestName, circleGroup: circle)
        member.addedByUserId = addedByUserId
        member.addedByName = addedByName
        context.insert(member)
        circle.members.append(member)
        rsvp.vouched = true
        try? context.save()
    }
}
