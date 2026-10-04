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
    }
}
