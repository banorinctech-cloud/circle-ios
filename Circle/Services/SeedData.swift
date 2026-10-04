import Foundation
import SwiftData

/// Inserts friendly sample data on first launch so TestFlight testers
/// see a lived-in app. Clearly marked as demo content.
enum SeedData {
    static func seedIfNeeded(_ context: ModelContext) {
        let count = (try? context.fetchCount(FetchDescriptor<CircleGroup>())) ?? 0
        guard count == 0 else { return }
        seed(context)
    }

    static func seed(_ context: ModelContext) {
        let family = CircleGroup(name: "Family", detail: "The inner circle", colorHex: "#2B6BA3")
        let crew = CircleGroup(name: "Weekend Crew", detail: "Party people", colorHex: "#7C3AED")
        context.insert(family)
        context.insert(crew)

        let me1 = CircleMember(name: "You", handle: "me", isMe: true, circleGroup: family)
        let me2 = CircleMember(name: "You", handle: "me", isMe: true, circleGroup: crew)
        let maya = CircleMember(name: "Maya", handle: "@maya", circleGroup: family)
        let jordan = CircleMember(name: "Jordan", handle: "@jordan", circleGroup: family)
        let sam = CircleMember(name: "Sam", handle: "@sam", circleGroup: crew)
        let riley = CircleMember(name: "Riley", handle: "@riley", circleGroup: crew)
        for member in [me1, me2, maya, jordan, sam, riley] {
            context.insert(member)
        }
        family.members = [me1, maya, jordan]
        crew.members = [me2, sam, riley]

        let start = Calendar.current.date(byAdding: .day, value: 2, to: Date()) ?? Date()
        let event = Event(
            title: "Backyard Cookout",
            details: "Grill, games, and good company. Bring a chair!",
            startsAt: start,
            endsAt: start.addingTimeInterval(4 * 3600),
            locationName: "Ayrshire",
            latitude: 33.75,
            longitude: -84.39,
            plusOnesAllowed: true
        )
        context.insert(event)
        let invite = EventInvite(event: event, circleGroup: family)
        context.insert(invite)
        event.invites = [invite]

        let rsvps = [
            RSVP(guestName: "You", status: .going, event: event),
            RSVP(guestName: "Maya", status: .going, plusOneCount: 1, plusOneNames: "Chris", event: event),
            RSVP(guestName: "Jordan", status: .maybe, event: event),
        ]
        for rsvp in rsvps { context.insert(rsvp) }
        event.rsvps = rsvps
        event.myRSVP = .going

        let hello = ChatMessage(
            senderName: "Maya",
            body: "I'll bring the potato salad!",
            event: event
        )
        context.insert(hello)
        event.messages = [hello]

        let charcoal = Expense(title: "Charcoal & supplies", amount: 42.50, paidBy: "You", event: event)
        context.insert(charcoal)
        event.expenses = [charcoal]

        try? context.save()
    }
}
