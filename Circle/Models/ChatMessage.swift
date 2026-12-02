import Foundation
import SwiftData

@Model
final class ChatMessage {
    @Attribute(.unique) var id: UUID
    var senderName: String
    /// Server-side author (chat_messages.user_id). Nil for legacy local rows
    /// written before this column existed — healed by upsertChatMessage.
    /// Drives content blocking: a message from a blocked user is hidden.
    var senderUserId: UUID?
    var body: String
    var isMe: Bool
    var sentAt: Date
    var event: Event?
    /// Stored copy of event?.id — see EventPhoto.eventId (Dec 1, 2026):
    /// filtering on the relationship was a block predicate that forced a
    /// full-table in-memory scan on the main thread (watchdog 0x8BADF00D).
    var eventId: UUID = UUID()

    init(
        id: UUID = UUID(),
        senderName: String,
        senderUserId: UUID? = nil,
        body: String,
        isMe: Bool = false,
        sentAt: Date = Date(),
        event: Event? = nil
    ) {
        self.id = id
        self.senderName = senderName
        self.senderUserId = senderUserId
        self.body = body
        self.isMe = isMe
        self.sentAt = sentAt
        self.event = event
        self.eventId = event?.id ?? UUID()
    }
}
