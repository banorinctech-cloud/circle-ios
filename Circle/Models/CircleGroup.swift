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
    /// When true (private circles only), link/QR joins become requests
    /// that an owner or admin must approve.
    var requireApproval: Bool = false
    /// Rotating invite code. When set, the invite link/QR must carry it;
    /// rotating it kills old QR codes and links. Nil = classic open link.
    var inviteCode: String? = nil
    /// Public URL of the circle's thumbnail photo (circle-photos bucket,
    /// cache-busted). Nil = show the colored letter disc.
    var photoURL: String? = nil
    /// Optional location set when the circle is created (Discover by distance).
    /// Nil = no location; the circle is excluded from distance filtering.
    var latitude: Double? = nil
    var longitude: Double? = nil
    var locationName: String? = nil

    /// The shareable invite link for this circle. Encodes the current
    /// invite code when one is set.
    var inviteURL: URL {
        var s = "circle://join/\(id.uuidString)"
        if let code = inviteCode, !code.isEmpty {
            s += "?code=\(code)"
        }
        return URL(string: s)!
    }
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
        requireApproval: Bool = false,
        inviteCode: String? = nil,
        ownerId: UUID? = nil,
        photoURL: String? = nil,
        latitude: Double? = nil,
        longitude: Double? = nil,
        locationName: String? = nil
    ) {
        self.id = id
        self.name = name
        self.detail = detail
        self.colorHex = colorHex
        self.createdAt = createdAt
        self.invitePolicy = invitePolicy
        self.visibility = visibility
        self.requireApproval = requireApproval
        self.inviteCode = inviteCode
        self.ownerId = ownerId
        self.photoURL = photoURL
        self.latitude = latitude
        self.longitude = longitude
        self.locationName = locationName
    }
}
