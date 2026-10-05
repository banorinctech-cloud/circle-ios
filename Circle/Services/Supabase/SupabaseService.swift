import Foundation
import SwiftData
import SwiftUI

// MARK: - DTOs (snake_case matches the Postgres schema)

struct ChatMessageDTO: Codable {
    var id: UUID
    var event_id: UUID
    var user_id: UUID?
    var sender_name: String
    var body: String
    var sent_at: Date

    init(id: UUID = UUID(), event_id: UUID, user_id: UUID?, sender_name: String, body: String, sent_at: Date = Date()) {
        self.id = id; self.event_id = event_id; self.user_id = user_id
        self.sender_name = sender_name; self.body = body; self.sent_at = sent_at
    }

    init?(record: [String: AnyJSON]) {
        guard let id = record["id"]?.uuidValue,
              let event_id = record["event_id"]?.uuidValue,
              let sender_name = record["sender_name"]?.stringValue,
              let body = record["body"]?.stringValue,
              let sent_at = record["sent_at"]?.dateValue else { return nil }
        self.id = id; self.event_id = event_id
        self.user_id = record["user_id"]?.uuidValue
        self.sender_name = sender_name; self.body = body; self.sent_at = sent_at
    }
}

struct ProfileDTO: Codable {
    var id: UUID
    var display_name: String
}

/// The backend facade. SwiftData remains the local store (offline-first);
/// Supabase is the source of truth that devices sync through.
/// Chat is the first synced entity; the rest follow the same pattern.
@MainActor
final class SupabaseService: ObservableObject {
    static let shared = SupabaseService()

    private let auth: SupabaseAuth
    private let client: SupabaseClient
    private let realtime: SupabaseRealtime
    private var container: ModelContainer?
    private var chatSubscription: SupabaseRealtime.Subscription?

    @Published var syncEnabled = false

    init() {
        let authURL = SupabaseConfig.projectURL.appendingPathComponent("auth/v1")
        self.auth = SupabaseAuth(baseURL: authURL, anonKey: SupabaseConfig.anonKey)
        self.client = SupabaseClient(projectURL: SupabaseConfig.projectURL,
                                     anonKey: SupabaseConfig.anonKey, auth: auth)
        self.realtime = SupabaseRealtime(projectURL: SupabaseConfig.projectURL,
                                         anonKey: SupabaseConfig.anonKey, auth: auth)
    }

    func configure(container: ModelContainer) {
        self.container = container
    }

    /// Signs in (anonymously on first launch), upserts the profile row,
    /// and opens the realtime socket.
    func start(displayName: String) async {
        guard SupabaseConfig.isConfigured else { return }
        do {
            _ = try await auth.accessToken()
            guard let userId = await auth.userId else { return }
            let profile = ProfileDTO(id: userId, display_name: displayName)
            let _: ProfileDTO = try await client.upsert("profiles", profile)
            await realtime.connect()
            await realtime.updateToken()
            syncEnabled = true
        } catch {
            // Offline or backend hiccup: the app keeps working local-only.
            syncEnabled = false
        }
    }

    // MARK: - chat

    /// Posts a message. The caller creates the local SwiftData row with the
    /// returned id first, so the realtime echo dedupes cleanly.
    func sendChatMessage(id: UUID = UUID(), eventId: UUID, body: String, senderName: String) async -> UUID {
        guard syncEnabled else { return id }
        let dto = ChatMessageDTO(id: id, event_id: eventId, user_id: await auth.userId,
                                 sender_name: senderName, body: body)
        do {
            let _: ChatMessageDTO = try await client.insert("chat_messages", dto)
        } catch {
            // Offline: stays local-only for now (outbox queue is a later step).
        }
        return id
    }

    /// Backfills recent messages, then subscribes to live inserts.
    func openChat(eventId: UUID) async {
        guard syncEnabled, let container else { return }
        let ctx = container.mainContext
        let myId = await auth.userId
        if let dtos: [ChatMessageDTO] = try? await client.get(
            "chat_messages",
            query: ["event_id": "eq.\(eventId.uuidString)", "order": "sent_at.asc"]
        ) {
            for dto in dtos { upsertChatMessage(dto, eventId: eventId, myId: myId, in: ctx) }
            try? ctx.save()
        }
        chatSubscription = await realtime.subscribe(
            table: "chat_messages", events: ["INSERT"],
            filter: "event_id=eq.\(eventId.uuidString)"
        ) { [weak self] record in
            Task { @MainActor in
                await self?.handleIncomingChat(record: record, eventId: eventId)
            }
        }
    }

    func closeChat() async {
        if let sub = chatSubscription {
            await realtime.unsubscribe(sub)
            chatSubscription = nil
        }
    }

    // MARK: - private

    private func handleIncomingChat(record: [String: AnyJSON], eventId: UUID) async {
        guard let container, let dto = ChatMessageDTO(record: record) else { return }
        let myId = await auth.userId
        upsertChatMessage(dto, eventId: eventId, myId: myId, in: container.mainContext)
        try? container.mainContext.save()
    }

    private func upsertChatMessage(_ dto: ChatMessageDTO, eventId: UUID, myId: UUID?, in ctx: ModelContext) {
        let id = dto.id
        if let existing = try? ctx.fetch(FetchDescriptor<ChatMessage>(predicate: #Predicate { $0.id == id })),
           !existing.isEmpty { return }  // already have it (e.g. our own echo)
        let eid = eventId
        guard let event = try? ctx.fetch(FetchDescriptor<Event>(predicate: #Predicate { $0.id == eid })).first
        else { return }
        let message = ChatMessage(id: dto.id, senderName: dto.sender_name, body: dto.body,
                                  isMe: dto.user_id == myId, sentAt: dto.sent_at, event: event)
        ctx.insert(message)
        event.messages.append(message)
    }
}
