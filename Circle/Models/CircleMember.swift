import Foundation
import SwiftData

@Model
final class CircleMember {
    @Attribute(.unique) var id: UUID
    var name: String
    /// Phone number or handle used to identify the person.
    var handle: String
    /// The linked Supabase profile id when this member is a real app user.
    /// Nil for placeholder names that haven't joined yet.
    var userId: UUID?
    /// True for the local user's own membership row.
    var isMe: Bool
    var joinedAt: Date
    /// Role in the circle: "owner", "admin", or "member". Admins can invite
    /// and remove regular members in private circles; only the owner can
    /// manage admins, visibility, and deletion.
    var role: String = "member"
    /// Who added this member (user id + display name). Nil/empty for
    /// people who joined via a shared link/QR.
    var addedByUserId: UUID?
    var addedByName: String = ""
    /// Public URL of the member's profile photo thumbnail, if they set one.
    var avatarURL: String?
    var circleGroup: CircleGroup?

    init(
        id: UUID = UUID(),
        name: String,
        handle: String = "",
        userId: UUID? = nil,
        isMe: Bool = false,
        joinedAt: Date = Date(),
        avatarURL: String? = nil,
        circleGroup: CircleGroup? = nil,
        role: String = "member",
        addedByUserId: UUID? = nil,
        addedByName: String = ""
    ) {
        self.id = id
        self.name = name
        self.handle = handle
        self.userId = userId
        self.isMe = isMe
        self.joinedAt = joinedAt
        self.avatarURL = avatarURL
        self.circleGroup = circleGroup
        self.role = role
        self.addedByUserId = addedByUserId
        self.addedByName = addedByName
    }
}
