import Foundation
import SwiftData

/// One shared cost on an event, split equally (see `CostSplitCalculator`).
@Model
final class Expense {
    @Attribute(.unique) var id: UUID
    var title: String
    var amount: Double
    var paidBy: String
    var note: String
    var paidAt: Date
    var event: Event?
    /// Stored copy of event?.id — see EventPhoto.eventId (Dec 1, 2026):
    /// filtering on the relationship was a block predicate that forced a
    /// full-table in-memory scan on the main thread (watchdog 0x8BADF00D).
    var eventId: UUID = UUID()

    init(
        id: UUID = UUID(),
        title: String,
        amount: Double,
        paidBy: String,
        note: String = "",
        paidAt: Date = Date(),
        event: Event? = nil
    ) {
        self.id = id
        self.title = title
        self.amount = amount
        self.paidBy = paidBy
        self.note = note
        self.paidAt = paidAt
        self.event = event
        self.eventId = event?.id ?? UUID()
    }
}
