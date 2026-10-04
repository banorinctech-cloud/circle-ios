import Foundation

/// Equal-split cost math for event expenses.
/// Positive balance = the person is owed money; negative = they owe.
struct CostSplitCalculator {
    struct Balance: Identifiable {
        var id: String { name }
        let name: String
        let paid: Double
        let share: Double
        var balance: Double { paid - share }
    }

    static func balances(expenses: [Expense], participants: [String]) -> [Balance] {
        let people = Array(Set(participants)).sorted()
        guard !people.isEmpty else { return [] }
        let total = expenses.reduce(0) { $0 + $1.amount }
        let share = total / Double(people.count)
        var paidBy: [String: Double] = [:]
        for expense in expenses {
            paidBy[expense.paidBy, default: 0] += expense.amount
        }
        return people.map { name in
            Balance(name: name, paid: paidBy[name] ?? 0, share: share)
        }
    }

    /// Everyone sharing costs: the local user, checked-in attendees,
    /// guests who RSVP'd going, and anyone who paid for something.
    static func participants(for event: Event, myName: String) -> [String] {
        var names = Set<String>()
        names.insert(myName)
        for attendee in event.attendees { names.insert(attendee.guestName) }
        for rsvp in event.rsvps where rsvp.status == .going { names.insert(rsvp.guestName) }
        for expense in event.expenses { names.insert(expense.paidBy) }
        return Array(names).sorted()
    }

    static func total(_ expenses: [Expense]) -> Double {
        expenses.reduce(0) { $0 + $1.amount }
    }
}
