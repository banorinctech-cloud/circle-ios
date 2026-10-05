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

struct CircleDTO: Codable {
    var id: UUID
    var name: String
    var detail: String
    var color_hex: String
    var created_by: UUID?
}

struct CircleMemberDTO: Codable {
    var id: UUID
    var circle_id: UUID
    var user_id: UUID?
    var name: String
    var handle: String
    var role: String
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
    /// Set after an invite link is opened; the UI shows it as an alert.
    @Published var joinNotice: String?
    private var myDisplayName = "You"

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
        myDisplayName = displayName
        do {
            _ = try await auth.accessToken()
            guard let userId = await auth.userId else { return }
            let profile = ProfileDTO(id: userId, display_name: displayName)
            let _: ProfileDTO = try await client.upsert("profiles", profile)
            syncEnabled = true
            await realtime.connect()
            await realtime.updateToken()
            await pullMyCircles()
            // Converge any pre-existing duplicate member rows, pushing the
            // merge to the server when something actually changed.
            if let container {
                let ctx = container.mainContext
                if let circles = try? ctx.fetch(FetchDescriptor<CircleGroup>()) {
                    for circle in circles {
                        let before = circle.members.count
                        await dedupeMembers(of: circle, in: ctx)
                        if circle.members.count != before {
                            await syncCircle(circle)
                        }
                    }
                }
            }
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

    // MARK: - circles

    /// Upserts the circle and its full member roster, deleting remote rows
    /// that no longer exist locally.
    func syncCircle(_ circle: CircleGroup) async {
        guard syncEnabled, let container else { return }
        let me = await auth.userId
        do {
            let circleDTO = CircleDTO(id: circle.id, name: circle.name, detail: circle.detail,
                                      color_hex: circle.colorHex, created_by: me)
            let _: CircleDTO = try await client.upsert("circles", circleDTO)
            await dedupeMembers(of: circle, in: container.mainContext)
            for member in circle.members {
                let dto = CircleMemberDTO(id: member.id, circle_id: circle.id,
                                          user_id: member.userId, name: member.name,
                                          handle: member.handle, role: "member")
                let _: CircleMemberDTO = try await client.upsert("circle_members", dto)
            }
            let remote: [CircleMemberDTO]? = try await client.get(
                "circle_members",
                query: ["circle_id": "eq.\(circle.id.uuidString)"])
            let localIDs = Set(circle.members.map { $0.id })
            for row in remote ?? [] where !localIDs.contains(row.id) {
                try? await client.delete("circle_members",
                                         matching: ["id": "eq.\(row.id.uuidString)"])
            }
        } catch {
            // Offline: stays local-only for now.
        }
    }

    func deleteCircle(id: UUID) async {
        guard syncEnabled else { return }
        try? await client.delete("circle_members",
                                 matching: ["circle_id": "eq.\(id.uuidString)"])
        try? await client.delete("circles",
                                 matching: ["id": "eq.\(id.uuidString)"])
    }

    /// Pulls every circle I'm a member of (fresh device or new install).
    func pullMyCircles() async {
        guard syncEnabled, let container else { return }
        guard let me = await auth.userId else { return }
        let ctx = container.mainContext
        do {
            let memberships: [CircleMemberDTO] = try await client.get(
                "circle_members", query: ["user_id": "eq.\(me.uuidString)"])
            let ids = Set(memberships.map { $0.circle_id })
            guard !ids.isEmpty else { return }
            let idList = ids.map { $0.uuidString }.joined(separator: ",")
            let circles: [CircleDTO] = try await client.get(
                "circles", query: ["id": "in.(\(idList))"])
            for dto in circles { upsertLocalCircle(dto, in: ctx) }
            let members: [CircleMemberDTO] = try await client.get(
                "circle_members", query: ["circle_id": "in.(\(idList))"])
            for dto in members { await upsertLocalMember(dto, in: ctx) }
            try? ctx.save()
        } catch {
            // Offline: keep whatever is cached locally.
        }
    }

    /// Handles a `circle://join/<circle-id>` invite link.
    func handleInviteURL(_ url: URL) async {
        guard url.scheme == "circle", url.host == "join",
              let idString = url.pathComponents.dropFirst().first,
              let id = UUID(uuidString: idString)
        else { return }
        await joinCircle(id: id)
    }

    /// Joins a circle via invite: fetches the circle and roster, stores them
    /// locally, and links my profile as a member.
    func joinCircle(id: UUID) async {
        guard syncEnabled, let container else { return }
        let ctx = container.mainContext
        let cid = id
        do {
            if let existing = try? ctx.fetch(
                FetchDescriptor<CircleGroup>(predicate: #Predicate { $0.id == cid })
            ).first {
                await ensureMyMembership(in: existing)
                joinNotice = "You're already in \(existing.name)."
                return
            }
            let circles: [CircleDTO] = try await client.get(
                "circles", query: ["id": "eq.\(id.uuidString)"])
            guard let dto = circles.first else {
                joinNotice = "Couldn't find that circle."
                return
            }
            let circle = CircleGroup(id: dto.id, name: dto.name,
                                     detail: dto.detail, colorHex: dto.color_hex)
            ctx.insert(circle)
            let members: [CircleMemberDTO] = try await client.get(
                "circle_members", query: ["circle_id": "eq.\(id.uuidString)"])
            for m in members { await upsertLocalMember(m, in: ctx, circle: circle) }
            await ensureMyMembership(in: circle)
            try? ctx.save()
            joinNotice = "You joined \(dto.name)."
        } catch {
            joinNotice = "Couldn't join that circle. Check your connection and try again."
        }
    }

    // MARK: - private (circles)

    /// Merges duplicate member rows sharing a linked user id within a circle
    /// (e.g. a seed "You" row plus a joined row under the display name).
    /// Keeps one row per person; the local user's row keeps their display name.
    private func dedupeMembers(of circle: CircleGroup, in ctx: ModelContext) async {
        guard let me = await auth.userId else { return }
        var keeperByUser: [UUID: CircleMember] = [:]
        var dupes: [CircleMember] = []
        for member in circle.members {
            guard let uid = member.userId ?? (member.isMe ? me : nil) else { continue }
            member.userId = uid
            if let keeper = keeperByUser[uid] {
                if member.isMe && !keeper.isMe {
                    dupes.append(keeper)
                    keeperByUser[uid] = member
                } else {
                    dupes.append(member)
                }
            } else {
                keeperByUser[uid] = member
            }
        }
        if let mine = keeperByUser[me] {
            mine.isMe = true
            mine.name = myDisplayName
        }
        guard !dupes.isEmpty else { return }
        for dupe in dupes {
            circle.members.removeAll { $0.id == dupe.id }
            ctx.delete(dupe)
        }
        try? ctx.save()
    }

    private func ensureMyMembership(in circle: CircleGroup) async {
        guard let container else { return }
        let ctx = container.mainContext
        guard let me = await auth.userId else { return }
        let mine: CircleMember
        if let existing = circle.members.first(where: { $0.userId == me || $0.isMe }) {
            mine = existing
            mine.userId = me
            mine.isMe = true
        } else {
            mine = CircleMember(name: myDisplayName, userId: me, isMe: true, circleGroup: circle)
            ctx.insert(mine)
            circle.members.append(mine)
        }
        try? ctx.save()
        let dto = CircleMemberDTO(id: mine.id, circle_id: circle.id, user_id: me,
                                  name: mine.name, handle: mine.handle, role: "member")
        let _: CircleMemberDTO? = try? await client.upsert("circle_members", dto)
    }

    private func upsertLocalCircle(_ dto: CircleDTO, in ctx: ModelContext) {
        let id = dto.id
        if let existing = try? ctx.fetch(
            FetchDescriptor<CircleGroup>(predicate: #Predicate { $0.id == id })
        ).first {
            existing.name = dto.name
            existing.detail = dto.detail
            existing.colorHex = dto.color_hex
        } else {
            ctx.insert(CircleGroup(id: dto.id, name: dto.name,
                                   detail: dto.detail, colorHex: dto.color_hex))
        }
    }

    private func upsertLocalMember(_ dto: CircleMemberDTO, in ctx: ModelContext,
                                   circle: CircleGroup? = nil) async {
        let id = dto.id
        if let existing = try? ctx.fetch(
            FetchDescriptor<CircleMember>(predicate: #Predicate { $0.id == id })
        ).first {
            existing.name = dto.name
            existing.handle = dto.handle
            existing.userId = dto.user_id
            return
        }
        let target: CircleGroup?
        if let circle {
            target = circle
        } else {
            let cid = dto.circle_id
            target = try? ctx.fetch(
                FetchDescriptor<CircleGroup>(predicate: #Predicate { $0.id == cid })
            ).first
        }
        guard let target else { return }
        // A row for this linked user may already exist under a different id
        // (e.g. a local seed row). Update it instead of duplicating.
        let me = await auth.userId
        if let uid = dto.user_id,
           let match = target.members.first(where: { $0.userId == uid || ($0.isMe && uid == me) }) {
            match.name = dto.name
            match.handle = dto.handle
            match.userId = uid
            return
        }
        let member = CircleMember(id: dto.id, name: dto.name, handle: dto.handle,
                                  userId: dto.user_id, circleGroup: target)
        ctx.insert(member)
        target.members.append(member)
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
