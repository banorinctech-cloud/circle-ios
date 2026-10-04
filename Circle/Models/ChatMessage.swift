import Foundation
import SwiftData

@Model
final class ChatMessage {
    @Attribute(.unique) var id: UUID
    var senderName: String
    var body: String
    var isMe: Bool
    var sentAt: Date
    var event: Event?

    init(
        id: UUID = UUID(),
        senderName: String,
        body: String,
        isMe: Bool = false,
        sentAt: Date = Date(),
        event: Event? = nil
    ) {
        self.id = id
        self.senderName = senderName
        self.body = body
        self.isMe = isMe
        self.sentAt = sentAt
        self.event = event
    }
}
