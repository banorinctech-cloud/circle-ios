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

    // MARK: - Vouch eligibility

    /// Case-, diacritic- and whitespace-insensitive name key.
    static func normalizedName(_ raw: String) -> String {
        raw.split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }

    /// True when this RSVP row is the local user. Matches by linked user id
    /// when both are known, otherwise by display name (the same convention
    /// isCheckedIn and setRSVP use). The legacy "You" default is included,
    /// mirroring SupabaseService.isMyGuestName.
    static func isMyRSVP(_ rsvp: RSVP, myName: String, myUserId: UUID?) -> Bool {
        if let uid = rsvp.userId, let me = myUserId, uid == me { return true }
        let n = normalizedName(rsvp.guestName)
        return n == normalizedName(myName) || n == "you"
    }

    /// True when the guest in this row is already a member of the circle:
    /// by linked user id when the RSVP has one, otherwise by name.
    static func isAlreadyMember(_ rsvp: RSVP, of circle: CircleGroup) -> Bool {
        if let uid = rsvp.userId,
           circle.members.contains(where: { $0.userId == uid }) { return true }
        let n = normalizedName(rsvp.guestName)
        guard !n.isEmpty else { return false }
        return circle.members.contains { normalizedName($0.name) == n }
    }

    /// Single source of truth for "should Vouch be offered for this guest
    /// into this circle". The permission half (may I vouch here?) stays in
    /// SupabaseService.canVouch; this is the guest half.
    func canOfferVouch(_ rsvp: RSVP, into circle: CircleGroup, myUserId: UUID?) -> Bool {
        !rsvp.vouched
            && !Self.isMyRSVP(rsvp, myName: myName, myUserId: myUserId)
            && !Self.isAlreadyMember(rsvp, of: circle)
    }

    /// Vouches a guest into a circle, making them a full member.
    /// No-ops (returns false) for the local user's own row and for a guest
    /// who is already a member, so a stale or racing tap can't duplicate
    /// anyone. The caller must sync the circle only when this returns true.
    /// addedByUserId matters for RLS: circle_members_insert lets a
    /// non-manager vouch only when added_by_user_id is the voucher, the
    /// role is 'member', and the circle's invite policy is public.
    @discardableResult
    func vouch(_ rsvp: RSVP, into circle: CircleGroup, context: ModelContext,
               addedByUserId: UUID? = nil, addedByName: String = "") -> Bool {
        guard canOfferVouch(rsvp, into: circle, myUserId: addedByUserId) else { return false }
        let member = CircleMember(name: rsvp.guestName, circleGroup: circle)
        member.addedByUserId = addedByUserId
        member.addedByName = addedByName
        context.insert(member)
        circle.members.append(member)
        rsvp.vouched = true
        try? context.save()
        return true
    }
}
