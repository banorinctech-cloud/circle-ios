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
    /// Invite policy: "private" (only the owner can invite) or "public"
    /// (any member can invite).
    var invitePolicy: String = "private"
    /// Visibility: "private" (invite-only, hidden) or "public" (anyone with
    /// the link/QR can join). Owner-only change.
    var visibility: String = "private"
    /// Server-side owner (circles.created_by). Nil for never-synced rows.
    var ownerId: UUID?

    @Relationship(deleteRule: .cascade, inverse: \CircleMember.circleGroup)
    var members: [CircleMember] = []

    init(
        id: UUID = UUID(),
        name: String,
        detail: String = "",
        colorHex: String = "#2B6BA3",
        createdAt: Date = Date(),
        invitePolicy: String = "private",
        visibility: String = "private",
        ownerId: UUID? = nil
    ) {
        self.id = id
        self.name = name
        self.detail = detail
        self.colorHex = colorHex
        self.createdAt = createdAt
        self.invitePolicy = invitePolicy
        self.visibility = visibility
        self.ownerId = ownerId
    }
}
