import Foundation
import SwiftData

/// A named group of people (family, party, work…).
/// Named `CircleGroup` because `Circle` collides with SwiftUI's `Circle` shape.
@Model
final class CircleGroup {
    @Attribute(.unique) var id: UUID
    var name: String
    var detail: String
    var colorHex: String
    var createdAt: Date

    @Relationship(deleteRule: .cascade, inverse: \CircleMember.circleGroup)
    var members: [CircleMember] = []

    init(
        id: UUID = UUID(),
        name: String,
        detail: String = "",
        colorHex: String = "#2B6BA3",
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.detail = detail
        self.colorHex = colorHex
        self.createdAt = createdAt
    }
}
