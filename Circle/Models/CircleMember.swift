import Foundation
import SwiftData

@Model
final class CircleMember {
    @Attribute(.unique) var id: UUID
    var name: String
    /// Phone number or handle used to identify the person.
    var handle: String
    /// True for the local user's own membership row.
    var isMe: Bool
    var joinedAt: Date
    var circleGroup: CircleGroup?

    init(
        id: UUID = UUID(),
        name: String,
        handle: String = "",
        isMe: Bool = false,
        joinedAt: Date = Date(),
        circleGroup: CircleGroup? = nil
    ) {
        self.id = id
        self.name = name
        self.handle = handle
        self.isMe = isMe
        self.joinedAt = joinedAt
        self.circleGroup = circleGroup
    }
}
