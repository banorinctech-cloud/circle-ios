import Foundation
import SwiftData
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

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
    var avatar_url: String? = nil
}

/// Content report (content_reports). One row per flag; the reporter reads
/// back only their own reports. See Moderation below.
struct ContentReportDTO: Codable {
    var id: UUID
    var reporter_id: UUID
    var content_type: String
    var content_id: UUID
    var reason: String
    var created_at: Date

    init(id: UUID = UUID(), reporter_id: UUID, content_type: String,
         content_id: UUID, reason: String, created_at: Date = Date()) {
        self.id = id; self.reporter_id = reporter_id
        self.content_type = content_type; self.content_id = content_id
        self.reason = reason; self.created_at = created_at
    }
}

/// User block (user_blocks). One row per (blocker, blocked) pair; the
/// blocker reads back only their own blocks. See Moderation below.
struct UserBlockDTO: Codable {
    var id: UUID
    var blocker_id: UUID
    var blocked_id: UUID
    var created_at: Date

    init(id: UUID = UUID(), blocker_id: UUID, blocked_id: UUID,
         created_at: Date = Date()) {
        self.id = id; self.blocker_id = blocker_id
        self.blocked_id = blocked_id; self.created_at = created_at
    }
}

enum ModerationContentType: String {
    case chatMessage = "chat_message"
    case eventPhoto = "event_photo"
}

struct EventPhotoDTO: Codable {
    var id: UUID
    var event_id: UUID
    var image_url: String
    var added_by_name: String
    var added_by_user_id: UUID?
    var created_at: Date?

    /// Memberwise construction (for upserts we build ourselves).
    init(
        id: UUID,
        event_id: UUID,
        image_url: String,
        added_by_name: String,
        added_by_user_id: UUID? = nil,
        created_at: Date? = nil
    ) {
        self.id = id
        self.event_id = event_id
        self.image_url = image_url
        self.added_by_name = added_by_name
        self.added_by_user_id = added_by_user_id
        self.created_at = created_at
    }

    init?(record: [String: AnyJSON]) {
        guard let id = record["id"]?.uuidValue,
              let event_id = record["event_id"]?.uuidValue,
              let image_url = record["image_url"]?.stringValue else { return nil }
        self.id = id; self.event_id = event_id; self.image_url = image_url
        self.added_by_name = record["added_by_name"]?.stringValue ?? ""
        self.added_by_user_id = record["added_by_user_id"]?.uuidValue
        self.created_at = record["created_at"]?.dateValue
    }
}

struct ExpenseDTO: Codable {
    var id: UUID
    var event_id: UUID
    var title: String
    var amount: Double
    var paid_by: String
    var note: String
    var paid_at: Date?

    init(
        id: UUID = UUID(),
        event_id: UUID,
        title: String,
        amount: Double,
        paid_by: String,
        note: String = "",
        paid_at: Date? = nil
    ) {
        self.id = id
        self.event_id = event_id
        self.title = title
        self.amount = amount
        self.paid_by = paid_by
        self.note = note
        self.paid_at = paid_at
    }

    init?(record: [String: AnyJSON]) {
        guard let id = record["id"]?.uuidValue,
              let event_id = record["event_id"]?.uuidValue,
              let title = record["title"]?.stringValue,
              let amount = record["amount"]?.doubleValue,
              let paid_by = record["paid_by"]?.stringValue else { return nil }
        self.id = id; self.event_id = event_id; self.title = title
        self.amount = amount; self.paid_by = paid_by
        self.note = record["note"]?.stringValue ?? ""
        self.paid_at = record["paid_at"]?.dateValue
    }
}

/// Universal-link configuration for invite links.
/// The domain must serve `/.well-known/apple-app-site-association` and be
/// added to the app's Associated Domains entitlement before https invites
/// activate. Until then the `circle://` scheme carries all invites.
/// NOTE: placeholder — confirm the real domain before wiring the entitlement.
enum AppLinks {
    static let domain = "circle.banorinc.com"
}

struct CircleDTO: Codable, Identifiable {
    var id: UUID
    var name: String
    var detail: String
    var color_hex: String
    var created_by: UUID?
    /// "private" (owner-only invites) or "public" (any member can invite).
    /// Defaults for rows written before the column existed.
    var invite_policy: String = "private"
    /// "private" (invite-only) or "public" (anyone with the link/QR can join).
    var visibility: String = "private"
    /// When true, link/QR joins become approval requests (private circles).
    var require_approval: Bool = false
    /// Rotating invite code; nil = classic open link.
    var invite_code: String? = nil

    /// Public URL of the circle's thumbnail (circle-photos bucket); nil = letter disc.
    var photo_url: String? = nil

    /// Optional location set when the circle is created (Discover by distance).
    /// Nil = no location; such circles are excluded from distance filtering.
    /// Defaults keep rows written before the columns existed decodable.
    var latitude: Double? = nil
    var longitude: Double? = nil
    var location_name: String? = nil
}

struct CircleMemberDTO: Codable {
    var id: UUID
    var circle_id: UUID
    var user_id: UUID?
    var name: String
    var handle: String
    var role: String
    var added_by_user_id: UUID? = nil
    var added_by_name: String = ""
}

/// Response from the join_circle RPC
/// (see supabase/migrations/20261108_join_circle.sql).
struct JoinCircleResult: Decodable {
    var status: String // joined | requested | not_found | invalid_code
    var circle_name: String?
}

/// A destination carried by a tapped push notification.
struct PushRoute: Equatable, Identifiable {
    let id = UUID()
    var circleID: UUID?
    var eventID: UUID?
}

struct CreateCircleParams: Encodable {
    var p_id: UUID
    var p_name: String
    var p_detail: String
    var p_color_hex: String
    var p_invite_policy: String
    var p_visibility: String
    var p_require_approval: Bool
    var p_member_id: UUID
    var p_member_name: String
    var p_member_handle: String
    var p_invite_code: String?
    /// Optional location; nil is omitted from the JSON body and the RPC
    /// defaults (NULL) apply — the columns stay NULL for location-less circles.
    var p_latitude: Double? = nil
    var p_longitude: Double? = nil
    var p_location_name: String? = nil
}
struct CreateCircleResult: Decodable { var status: String }

/// A pending request to join a private circle with approval turned on.
struct JoinRequestDTO: Codable, Identifiable {
    var id: UUID
    var circle_id: UUID
    var user_id: UUID?
    var name: String
    var status: String = "pending"
    var requested_at: Date = Date()
}

struct EventDTO: Codable {
    var id: UUID
    var title: String
    var details: String
    var starts_at: Date
    var ends_at: Date
    var location_name: String
    var latitude: Double
    var longitude: Double
    var geofence_radius: Double
    var plus_ones_allowed: Bool
    var admission_code: String
    var recurrence: String
    var created_by: UUID?
}

struct EventInviteDTO: Codable {
    var id: UUID
    var event_id: UUID
    var circle_id: UUID
    var invited_by: UUID?
    var invited_at: Date
}

struct RSVPDTO: Codable {
    var id: UUID
    var event_id: UUID
    var user_id: UUID?
    var guest_name: String
    var status: String
    var plus_one_count: Int
    var plus_one_names: String
    var vouched: Bool
    var responded_at: Date
}

struct AttendeeDTO: Codable {
    var id: UUID
    var event_id: UUID
    var user_id: UUID?
    var guest_name: String
    var checked_in_at: Date
    var method: String
}

// MARK: - DTOs from realtime records

extension CircleDTO {
    init?(record: [String: AnyJSON]) {
        guard let id = record["id"]?.uuidValue,
              let name = record["name"]?.stringValue else { return nil }
        self.init(id: id, name: name,
                  detail: record["detail"]?.stringValue ?? "",
                  color_hex: record["color_hex"]?.stringValue ?? "#2B6BA3",
                  created_by: record["created_by"]?.uuidValue)
    }
}

extension CircleMemberDTO {
    init?(record: [String: AnyJSON]) {
        guard let id = record["id"]?.uuidValue,
              let circle_id = record["circle_id"]?.uuidValue,
              let name = record["name"]?.stringValue else { return nil }
        self.init(id: id, circle_id: circle_id,
                  user_id: record["user_id"]?.uuidValue,
                  name: name,
                  handle: record["handle"]?.stringValue ?? "",
                  role: record["role"]?.stringValue ?? "member")
    }
}

extension EventDTO {
    init?(record: [String: AnyJSON]) {
        guard let id = record["id"]?.uuidValue,
              let title = record["title"]?.stringValue,
              let starts_at = record["starts_at"]?.dateValue,
              let ends_at = record["ends_at"]?.dateValue else { return nil }
        self.init(
            id: id, title: title,
            details: record["details"]?.stringValue ?? "",
            starts_at: starts_at, ends_at: ends_at,
            location_name: record["location_name"]?.stringValue ?? "",
            latitude: record["latitude"]?.doubleValue ?? 0,
            longitude: record["longitude"]?.doubleValue ?? 0,
            geofence_radius: record["geofence_radius"]?.doubleValue ?? 100,
            plus_ones_allowed: record["plus_ones_allowed"]?.boolValue ?? true,
            admission_code: record["admission_code"]?.stringValue ?? "",
            recurrence: record["recurrence"]?.stringValue ?? "none",
            created_by: record["created_by"]?.uuidValue)
    }
}

extension EventInviteDTO {
    init?(record: [String: AnyJSON]) {
        guard let id = record["id"]?.uuidValue,
              let event_id = record["event_id"]?.uuidValue,
              let circle_id = record["circle_id"]?.uuidValue else { return nil }
        self.init(id: id, event_id: event_id, circle_id: circle_id,
                  invited_by: record["invited_by"]?.uuidValue,
                  invited_at: record["invited_at"]?.dateValue ?? Date())
    }
}

extension RSVPDTO {
    init?(record: [String: AnyJSON]) {
        guard let id = record["id"]?.uuidValue,
              let event_id = record["event_id"]?.uuidValue,
              let guest_name = record["guest_name"]?.stringValue else { return nil }
        self.init(
            id: id, event_id: event_id,
            user_id: record["user_id"]?.uuidValue,
            guest_name: guest_name,
            status: record["status"]?.stringValue ?? "none",
            plus_one_count: record["plus_one_count"]?.intValue ?? 0,
            plus_one_names: record["plus_one_names"]?.stringValue ?? "",
            vouched: record["vouched"]?.boolValue ?? false,
            responded_at: record["responded_at"]?.dateValue ?? Date())
    }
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
    /// Set once start() has finished (successfully or not).
    private var started = false
    /// Links an Apple identity to the current user (keeps circles/data).
    /// Sets isAnonymousUser = false on success.
    func linkAppleIdentity(idToken: String, nonce: String) async throws {
        let linked = try await auth.linkAppleIdentity(idToken: idToken, nonce: nonce)
        if linked {
            isAnonymousUser = await auth.isAnonymous
        }
    }

    /// The full Apple-button flow. Normally links Apple to the current
    /// anonymous account. If the Apple identity is already attached to a
    /// DIFFERENT user (new device or reinstall after linking), the link is
    /// rejected with 422 — so instead do a fresh sign-in grant, which
    /// resolves to the ORIGINAL user and restores their account. The
    /// throwaway anonymous data on this device is wiped: it belonged to a
    /// different identity.
    func linkOrRestoreApple(idToken: String, nonce: String) async throws {
        do {
            try await linkAppleIdentity(idToken: idToken, nonce: nonce)
        } catch {
            // The destructive path (fresh Apple sign-in + local wipe) runs
            // ONLY when the Apple identity is already attached to a
            // different user. Any other failure — including 422
            // manual_linking_disabled when the dashboard toggle is off —
            // must surface, never wipe: wiping orphans the anonymous
            // account's circles and shows an empty app.
            guard case SupabaseError.http(let status, let message) = error,
                  status == 422, message.contains("identity_already_exists") else {
                throw error
            }
            try await auth.signInWithApple(idToken: idToken, nonce: nonce)
            isAnonymousUser = await auth.isAnonymous
            sessionExpired = false
            await wipeLocalData()
            await start(displayName: myDisplayName)
        }
    }

    /// Signs in with Apple as a FRESH grant (not a link). Used when a
    /// previously linked session expired: Apple + Supabase resolve the
    /// identity to the original user, restoring the account.
    func restoreAppleSession(idToken: String, nonce: String) async throws {
        try await auth.signInWithApple(idToken: idToken, nonce: nonce)
        isAnonymousUser = await auth.isAnonymous
        sessionExpired = false
        // Re-run startup so profile/sync pick up the restored identity.
        await start(displayName: myDisplayName)
    }

    /// Apple sign-in from the onboarding screen (Welcome to Circle).
    /// Signs in with a fresh grant — a returning user gets their
    /// original account and circles back; a new user gets an
    /// Apple-linked account — then resolves the display name BEFORE
    /// anything upserts a profile, so an existing server display name
    /// is never clobbered with "" or "You" (start() upserts whatever
    /// name it is given, and the audit already flagged that).
    /// Precedence: `preferredName` (the name typed in onboarding, else
    /// Apple's fullName) → the existing server profile's display_name.
    /// Returns the resolved name, or nil when none is available. On nil
    /// the session stays signed in but start() is NOT run — the caller
    /// keeps the user on onboarding to type a name; tapping Continue
    /// then runs start() with that name (MainTabView's .task), so the
    /// profile is only ever upserted under a real name.
    func signInWithAppleFromOnboarding(idToken: String, nonce: String,
                                       preferredName: String?) async throws -> String? {
        try await auth.signInWithApple(idToken: idToken, nonce: nonce)
        isAnonymousUser = await auth.isAnonymous
        sessionExpired = false
        let trimmed = preferredName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmed.isEmpty && trimmed.lowercased() != "you" {
            return trimmed
        }
        if let userId = await auth.userId {
            let existing: [ProfileDTO] = (try? await client.get(
                "profiles", query: ["id": "eq.\(userId.uuidString)"])) ?? []
            if let serverName = existing.first?.display_name.trimmingCharacters(in: .whitespacesAndNewlines),
               !serverName.isEmpty, serverName.lowercased() != "you" {
                return serverName
            }
        }
        return nil
    }

    /// Permanently deletes the account via the relay (which holds the
    /// service_role key server-side). On success, wipes local data and
    /// starts over as a fresh anonymous user.
    func deleteAccount() async throws {
        struct ErrorBody: Decodable { var error: String? }
        let token = try await auth.accessToken()
        // Drop the push-token row BEFORE the relay deletes the user:
        // device_tokens has no FK to auth.users, so the relay's user
        // deletion would leave the row behind — and once the user is
        // gone the JWT no longer authorises the delete. See
        // dropPushTokenRow.
        await dropPushTokenRow()
        var request = URLRequest(url: RelayConfig.baseURL.appendingPathComponent("delete-account"))
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let msg = (try? JSONDecoder().decode(ErrorBody.self, from: data))?.error
            throw SupabaseError.http(status: (response as? HTTPURLResponse)?.statusCode ?? 0,
                                     message: msg ?? "Account deletion failed")
        }
        // Server-side deletion succeeded: clear everything locally.
        await auth.signOut()
        await wipeLocalData()
        await resetLocalIdentity()
        await start(displayName: myDisplayName)
    }

    /// Signs out completely and starts over as a fresh anonymous user:
    /// clears the auth session, wipes local data, and re-runs startup.
    /// resetLocalIdentity() removes the old display name (UserDefaults
    /// + service cache) before start() runs, so the fresh account
    /// starts nameless and the app routes to onboarding for a real
    /// name instead of showing the old name on the Profile screen.
    func signOut() async {
        await dropPushTokenRow()
        await auth.signOut()
        await wipeLocalData()
        await resetLocalIdentity()
        await start(displayName: myDisplayName)
    }

    /// Resets every scrap of local identity state so the next start()
    /// builds a genuinely fresh anonymous user. Shared by signOut()
    /// and deleteAccount() — both must do the same reset, or state from
    /// the old account leaks into the new one.
    private func resetLocalIdentity() async {
        // Display name — the leak that prompted this fix. The name lives
        // in TWO places and both must reset: the service cache (start()
        // upserts the profile row with it) and UserDefaults (every view
        // reads it via @AppStorage("circle.displayName")). Removing the
        // key restores each reader's default; CircleApp's needsName then
        // routes to onboarding, because a fresh anonymous user has no
        // name until they enter one — "You" is a reserved name the
        // onboarding refuses, so it must never be presented as the
        // user's name. The service cache keeps "You" only as the
        // internal placeholder start() needs for the profile upsert; it
        // is overwritten with the real name when onboarding completes
        // and CircleApp re-runs start().
        UserDefaults.standard.removeObject(forKey: "circle.displayName")
        myDisplayName = "You"
        myUserId = nil
        myAvatarURL = nil
        sessionExpired = false
        joinNotice = nil
        // A pending invite is pre-sign-out context: draining it into
        // start() would join the fresh user under the "You" placeholder
        // (the indistinguishable row the onboarding exists to prevent).
        // Drop it; the link can be re-tapped once the fresh account has
        // a real name.
        pendingInvite = nil
        // Live streams belong to the old identity. The open chat
        // subscription, the circle/event filters, and the socket itself
        // all survive a bare session clear: start()'s connect() is a
        // no-op while the socket is alive, and refreshLiveSubscriptions()
        // never re-subscribes while the fresh user has no circles — so
        // the old account's streams would keep arriving. Tear them all
        // down; start() reconnects fresh below.
        await closeChat()
        liveFilters.removeAll()
        await realtime.disconnect()
    }

    /// Deletes this device's push-token row for the CURRENT user, while
    /// the session JWT is still valid. device_tokens has no foreign key
    /// to auth.users, so neither sign-out nor the relay's account
    /// deletion removes the row: without this, the relay keeps sending
    /// the old account's pushes to this device forever (re-registering
    /// under the new user id adds a second row — it never cleans up the
    /// first). Best-effort: a failure here must not block sign-out.
    /// Call BEFORE auth.signOut().
    private func dropPushTokenRow() async {
        guard SupabaseConfig.isConfigured, let userId = await auth.userId else { return }
        try? await client.delete("device_tokens", matching: ["user_id": "eq.\(userId.uuidString)"])
    }

    /// Deletes every local object. Used on sign-out so a fresh identity
    /// doesn't inherit the previous account's circles, events, and chats.
    private func wipeLocalData() {
        guard let container else { return }
        let ctx = container.mainContext
        deleteAll(CircleGroup.self, in: ctx)
        deleteAll(CircleMember.self, in: ctx)
        deleteAll(Event.self, in: ctx)
        deleteAll(EventInvite.self, in: ctx)
        deleteAll(RSVP.self, in: ctx)
        deleteAll(Expense.self, in: ctx)
        deleteAll(EventPhoto.self, in: ctx)
        deleteAll(ChatMessage.self, in: ctx)
        deleteAll(Attendee.self, in: ctx)
        try? ctx.save()
    }

    private func deleteAll<T: PersistentModel>(_ type: T.Type, in ctx: ModelContext) {
        guard let all = try? ctx.fetch(FetchDescriptor<T>()) else { return }
        for obj in all { ctx.delete(obj) }
    }

    /// Invite-link circle id that arrived before startup finished; drained at
    /// the end of start(). Fixes the cold-start race where tapping a link with
    /// a terminated app silently dropped the join.
    private var pendingInvite: (id: UUID, code: String?)?
    private var chatSubscription: SupabaseRealtime.Subscription?

    @Published var syncEnabled = false
    /// True while the current session is anonymous (no Apple identity linked).
    @Published var isAnonymousUser = true
    /// True when a previously Apple-linked session was rejected by the
    /// server. The UI offers Sign in with Apple again to restore it —
    /// the id_token grant returns the original user, nothing is lost.
    @Published var sessionExpired = false
    /// Set after an invite link is opened; the UI shows it as an alert.
    @Published var joinNotice: String?
    /// Set when the user taps a push; a view consumes it and navigates.
    @Published var pendingRoute: PushRoute?
    /// Shown in Profile > Notifications: whether this device's push token reached the server.
    @Published var pushStatus = "Waiting for token…"
    /// The local user's profile photo URL, loaded at startup.
    @Published var myAvatarURL: URL?
    /// The local user's auth id. Views use it for role gates that mirror
    /// the server (can_manage_event, photo ownership); nil until start().
    @Published var myUserId: UUID?
    /// User ids I have blocked (user_blocks). Chat messages and photos
    /// from these users are hidden from my view (Apple Guideline 1.2).
    /// Views filter on this; it is refreshed at startup and after a
    /// block/unblock. See the Moderation section below.
    @Published var blockedUserIds: Set<UUID> = []
    /// Display names for blocked users, for Profile > Blocked Users.
    @Published var blockedUserNames: [UUID: String] = [:]
    /// Content ids I have reported (content_reports). Reported content is
    /// hidden from my view. Populated at startup from my own reports.
    @Published var hiddenContentIds: Set<UUID> = []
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

    /// Client-side mirror of SQL can_manage_event(event): the event's
    /// creator, or the owner of any circle invited to it. The server is
    /// still the enforcer — this only decides whether the UI offers a
    /// manage action at all, so a forbidden tap fails visibly-or-not-at-
    /// all instead of succeeding locally and resurrecting on the next pull.
    /// Owner matching mirrors CircleDetailView: a nil ownerId on a circle
    /// I'm a member of means "created here before owner tracking" and
    /// counts as mine.
    func canManageEvent(_ event: Event) -> Bool {
        isEventManager(event, me: myUserId)
    }

    private func isEventManager(_ event: Event, me: UUID?) -> Bool {
        guard let me else { return false }
        if event.createdBy == me { return true }
        return event.invites.contains { invite in
            guard let circle = invite.circleGroup,
                  circle.members.contains(where: { $0.isMe }) else { return false }
            return circle.ownerId == nil || circle.ownerId == me
        }
    }

    /// Client-side mirror of photos_delete: the uploader, or an event
    /// manager. A photo with an unknown uploader (nil addedByUserId, e.g.
    /// a legacy local row) is deletable only by an event manager.
    func canDeletePhoto(_ photo: EventPhoto) -> Bool {
        if let addedBy = photo.addedByUserId, let me = myUserId, addedBy == me { return true }
        guard let event = photo.event else { return false }
        return canManageEvent(event)
    }

    /// Client-side mirror of the circle_members_insert branches that let
    /// a vouch land: a circle manager (owner/admin), or — for circles
    /// whose invite policy is public — any member. Anything else would
    /// be rejected server-side, so the Vouch button stays hidden.
    func canVouch(into circle: CircleGroup) -> Bool {
        guard circle.members.contains(where: { $0.isMe }) else { return false }
        if isCircleManager(circle) { return true }
        return circle.invitePolicy == "public"
    }

    /// Am I owner or admin of this circle? Mirrors CircleDetailView's
    /// isOwner/isAdmin (nil ownerId + membership counts as owner).
    func isCircleManager(_ circle: CircleGroup) -> Bool {
        guard let me = myUserId,
              circle.members.contains(where: { $0.isMe }) else { return false }
        if circle.ownerId == nil { return true }
        if circle.ownerId == me { return true }
        return circle.members.first(where: { $0.isMe })?.role == "admin"
    }

    /// Signs in (anonymously on first launch), upserts the profile row,
    /// and opens the realtime socket.
    func start(displayName: String) async {
        guard SupabaseConfig.isConfigured else {
            started = true
            await drainPendingInvite()
            return
        }
        // started and the pending-invite drain must run on EVERY path:
        // an early return (e.g. auth hiccup leaving userId nil) would
        // otherwise wedge the invite pipeline — future handleInviteURL calls
        // keep queueing into pendingInviteID instead of joining.
        defer {
            started = true
            Task { await drainPendingInvite() }
        }
        myDisplayName = displayName
        do {
            _ = try await auth.accessToken()
            guard let userId = await auth.userId else { return }
            myUserId = userId
            isAnonymousUser = await auth.isAnonymous
            // Preserve an existing avatar_url: a blind upsert would null it out.
            let existing: [ProfileDTO] = (try? await client.get(
                "profiles", query: ["id": "eq.\(userId.uuidString)"])) ?? []
            let currentAvatar = existing.first?.avatar_url
            let profile = ProfileDTO(id: userId, display_name: displayName,
                                     avatar_url: currentAvatar)
            // Profile upsert must not kill sync: if it fails (RLS, network),
            // the app should still work. Log and continue.
            if (try? await client.upsert("profiles", profile) as ProfileDTO?) == nil {
                print("[SupabaseService] profile upsert failed; continuing with sync enabled")
            }
            if let urlString = profile.avatar_url, let url = URL(string: urlString) {
                myAvatarURL = url
            }
            syncEnabled = true
            await realtime.connect()
            await realtime.updateToken()
            // Moderation lists (my blocks + my reports) before any content
            // pull, so blocked/reported items are hidden from the first render.
            await refreshModerationLists()
            await pullMyCircles()
            // Heal memberships BEFORE pulling events: the event pull is
            // membership-based, so orphaned circles must be repaired first.
            // Converges duplicate member rows too, pushing the merge to the
            // server when something actually changed.
            if let container {
                let ctx = container.mainContext
                if let circles = try? ctx.fetch(FetchDescriptor<CircleGroup>()) {
                    for circle in circles {
                        let before = circle.members.count
                        await dedupeMembers(of: circle, in: ctx)
                        await ensureMyMembership(in: circle)
                        if circle.members.count != before {
                            await syncCircle(circle)
                        }
                    }
                }
            }
            await pullMyEvents()
            // Heal the stored child foreign keys (Dec 1, 2026): rows written
            // before the eventId/circleId columns existed carry a random
            // default until this re-derives them from the relationships.
            backfillChildForeignKeys()
            await fetchMemberAvatars()
            await refreshLiveSubscriptions()
            if let cached = PushNotifications.shared.lastToken {
                await registerDeviceToken(cached)   // new identity => re-register
            }
            sessionExpired = false
        } catch {
            // A rejected Apple-linked session must surface as expired (with
            // a restore path), not as a generic offline hiccup.
            if case SupabaseError.sessionExpired = error {
                sessionExpired = true
            }
            // Offline or backend hiccup: the app keeps working local-only.
            syncEnabled = false
        }
    }

    /// Joins the circle from an invite link that arrived before startup
    /// finished. Runs once, at the end of start().
    private func drainPendingInvite() async {
        guard started, let invite = pendingInvite else { return }
        pendingInvite = nil
        await joinCircle(id: invite.id, code: invite.code)
    }

    // MARK: - avatars

    /// Downscales image data to a 256px thumbnail JPEG.
    private func thumbnailJPEG(_ data: Data) -> Data? {
        #if canImport(UIKit)
        guard let image = UIImage(data: data) else { return nil }
        let maxSide: CGFloat = 256
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale,
                          height: image.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: size)
        let thumb = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        return thumb.jpegData(compressionQuality: 0.8)
        #else
        return nil
        #endif
    }

    /// Uploads a profile photo thumbnail for the local user and records its
    /// URL on the profiles row. Returns the public URL on success.
    /// Throws a descriptive error on failure (surfaced in the UI for debugging).
    func uploadAvatar(_ imageData: Data) async throws -> URL {
        guard syncEnabled else {
            throw SupabaseError.http(status: 0, message: "Sync is disabled (offline or startup failed)")
        }
        guard let me = await auth.userId else {
            throw SupabaseError.http(status: 0, message: "No signed-in user (auth.userId is nil)")
        }
        guard let thumb = thumbnailJPEG(imageData) else {
            throw SupabaseError.http(status: 0, message: "Could not decode image data (\(imageData.count) bytes)")
        }
        let url = try await client.uploadFile(
            bucket: "avatars", path: "\(me.uuidString).jpg",
            data: thumb, contentType: "image/jpeg")
        // Cache-buster: the file overwrites at the same path, so append a
        // timestamp query param. Otherwise the URL is identical on every
        // upload and the UI (plus URL caches) keeps showing the old photo.
        // Milliseconds: two uploads within the same second must not share
        // a URL.
        var comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        comps?.queryItems = [URLQueryItem(name: "t",
            value: String(Int(Date().timeIntervalSince1970 * 1000)))]
        let cacheBusted = comps?.url ?? url
        let profile = ProfileDTO(id: me, display_name: myDisplayName,
                                 avatar_url: cacheBusted.absoluteString)
        do {
            let _: ProfileDTO = try await client.upsert("profiles", profile)
        } catch {
            throw SupabaseError.http(status: 0, message: "Upload OK but profile save failed: \(error)")
        }
        myAvatarURL = cacheBusted
        return cacheBusted
    }

    /// Uploads a circle thumbnail (256px JPEG) to the public `circle-photos`
    /// bucket and records its URL on the circle. Owner-only (UI gating plus
    /// the storage policy). Throws a descriptive error.
    func uploadCirclePhoto(_ imageData: Data, for circle: CircleGroup) async throws {
        guard syncEnabled else {
            throw SupabaseError.http(status: 0, message: "Sync is disabled (offline or startup failed)")
        }
        guard let thumb = thumbnailJPEG(imageData) else {
            throw SupabaseError.http(status: 0, message: "Could not decode image data (\(imageData.count) bytes)")
        }
        // The storage policy checks circle ownership, so the circle must
        // exist on the server first.
        if circle.ownerId == nil { await syncCircle(circle) }
        guard circle.ownerId != nil else {
            throw SupabaseError.http(status: 0, message: "The circle isn't saved to the server yet. Try again in a moment.")
        }
        let url = try await client.uploadFile(
            bucket: "circle-photos", path: "\(circle.id.uuidString).jpg",
            data: thumb, contentType: "image/jpeg")
        // Same overwrite path every time: cache-bust the URL (milliseconds).
        var comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        comps?.queryItems = [URLQueryItem(name: "t",
            value: String(Int(Date().timeIntervalSince1970 * 1000)))]
        circle.photoURL = (comps?.url ?? url).absoluteString
        try? container?.mainContext.save()
        await syncCircle(circle)
    }

    /// Refreshes local member thumbnail URLs from the profiles table.
    /// Call after pulls/joins and when a member row changes.
    func fetchMemberAvatars() async {
        guard syncEnabled, let container else { return }
        let ctx = container.mainContext
        let members = (try? ctx.fetch(FetchDescriptor<CircleMember>())) ?? []
        let ids = Set(members.compactMap { $0.userId?.uuidString })
        guard !ids.isEmpty else { return }
        let idList = ids.joined(separator: ",")
        guard let profiles: [ProfileDTO] = try? await client.get(
            "profiles", query: ["id": "in.(\(idList))", "select": "id,display_name,avatar_url"])
        else { return }
        let urls = Dictionary(uniqueKeysWithValues: profiles.compactMap { p -> (String, String)? in
            guard let a = p.avatar_url else { return nil }
            return (p.id.uuidString, a)
        })
        var changed = false
        for m in members {
            if let uid = m.userId?.uuidString, let a = urls[uid], m.avatarURL != a {
                m.avatarURL = a
                changed = true
            }
        }
        if changed { try? ctx.save() }
    }

    /// Leaves a circle: removes my membership locally and on the server,
    /// then drops the local circle (and events left with no invites).
    /// The server circle itself is untouched for remaining members.
    func leaveCircle(id: UUID) async {
        guard let container else { return }
        let ctx = container.mainContext
        let iid = id
        guard let circle = try? ctx.fetch(
            FetchDescriptor<CircleGroup>(predicate: #Predicate { $0.id == iid })
        ).first else { return }
        let me = await auth.userId
        if syncEnabled, let me,
           let mine = circle.members.first(where: { $0.userId == me || $0.isMe }) {
            try? await client.delete("circle_members",
                                     matching: ["id": "eq.\(mine.id.uuidString)"])
        }
        ctx.delete(circle)
        // Drop events that now have no circle inviting them.
        let orphans = (try? ctx.fetch(FetchDescriptor<Event>())) ?? []
        for event in orphans where event.invites.isEmpty {
            ctx.delete(event)
        }
        try? ctx.save()
        await refreshLiveSubscriptions()
    }

    // MARK: - event photos (shared album)

    /// Resizes to a max dimension JPEG suitable for the shared album.
    private func albumJPEG(_ data: Data, maxDimension: CGFloat = 1024) -> Data? {
        #if canImport(UIKit)
        guard let image = UIImage(data: data) else { return nil }
        let longest = max(image.size.width, image.size.height)
        guard longest > maxDimension else {
            return image.jpegData(compressionQuality: 0.85)
        }
        let scale = maxDimension / longest
        let size = CGSize(width: image.size.width * scale,
                          height: image.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: size)
        let resized = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        return resized.jpegData(compressionQuality: 0.85)
        #else
        return nil
        #endif
    }

    /// Shares a photo to the event's album: stores locally, uploads a
    /// resized JPEG, and records the public URL on the server. The local
    /// row's remoteURL marks it shared; pullEventPhotos backfills rows
    /// from other members.
    @discardableResult
    func shareEventPhoto(_ data: Data, event: Event) async -> EventPhoto? {
        guard let container else { return nil }
        let ctx = container.mainContext
        let photo = EventPhoto(imageData: data, addedBy: myDisplayName, event: event)
        ctx.insert(photo)
        event.photos.append(photo)
        try? ctx.save()
        guard syncEnabled, let jpeg = albumJPEG(data) else { return photo }
        let me = await auth.userId
        photo.addedByUserId = me
        do {
            let path = "\(event.id.uuidString)/\(photo.id.uuidString).jpg"
            let url = try await client.uploadFile(
                bucket: "event-photos", path: path,
                data: jpeg, contentType: "image/jpeg")
            photo.remoteURL = url.absoluteString
            try? ctx.save()
            let dto = EventPhotoDTO(
                id: photo.id, event_id: event.id,
                image_url: url.absoluteString,
                added_by_name: myDisplayName, added_by_user_id: me,
                created_at: photo.addedAt)
            let _: EventPhotoDTO = try await client.upsert("event_photos", dto)
        } catch {
            // Offline: stays local-only; a later share retry can pick it up.
        }
        return photo
    }

    /// Pulls the shared album for an event, upserting rows from other members.
    /// Failures are logged, not swallowed: a silent `try?` here once left an
    /// album reading 0 photos with no trace of why (Dec 1, 2026).
    func pullEventPhotos(eventId: UUID) async {
        guard syncEnabled, let container else { return }
        let ctx = container.mainContext
        let eid = eventId.uuidString
        let dtos: [EventPhotoDTO]
        do {
            dtos = try await client.get(
                "event_photos", query: ["event_id": "eq.\(eid)"])
        } catch {
            print("[SupabaseService] pullEventPhotos \(eid) failed: \(error)")
            return
        }
        let eiv = eventId
        guard let event = try? ctx.fetch(
            FetchDescriptor<Event>(predicate: #Predicate { $0.id == eiv })).first
        else { return }
        for dto in dtos {
            let pid = dto.id
            if let existing = try? ctx.fetch(
                FetchDescriptor<EventPhoto>(predicate: #Predicate { $0.id == pid })
            ).first {
                existing.remoteURL = dto.image_url
                if existing.addedBy.isEmpty { existing.addedBy = dto.added_by_name }
                if existing.addedByUserId == nil { existing.addedByUserId = dto.added_by_user_id }
                // Heal the stored foreign key (Dec 1, 2026 migration) and
                // re-link the row: a photo that exists locally but isn't in
                // event.photos is exactly the "album shows 0" bug.
                if existing.eventId != dto.event_id { existing.eventId = dto.event_id }
                if !event.photos.contains(where: { $0.id == existing.id }) {
                    event.photos.append(existing)
                }
                continue
            }
            let photo = EventPhoto(id: dto.id, addedBy: dto.added_by_name,
                                   addedByUserId: dto.added_by_user_id,
                                   addedAt: dto.created_at ?? Date(),
                                   remoteURL: dto.image_url, event: event)
            ctx.insert(photo)
            event.photos.append(photo)
        }
        try? ctx.save()
    }

    /// Subscribes to new shared photos for an event. Returns the subscription
    /// to cancel when leaving the album.
    func subscribeEventPhotos(eventId: UUID) async -> SupabaseRealtime.Subscription? {
        guard syncEnabled else { return nil }
        let filter = "event_id=eq.\(eventId.uuidString)"
        return await realtime.subscribe(
            table: "event_photos", events: ["INSERT"], filter: filter
        ) { [weak self] change in
            Task { @MainActor in
                guard change.type == "INSERT",
                      let record = change.record,
                      let dto = EventPhotoDTO(record: record) else { return }
                await self?.pullEventPhotos(eventId: dto.event_id)
            }
        }
    }

    /// Deletes a shared photo locally and on the server.
    func deleteEventPhoto(_ photo: EventPhoto) async {
        guard let container else { return }
        let ctx = container.mainContext
        if syncEnabled {
            try? await client.delete("event_photos",
                                     matching: ["id": "eq.\(photo.id.uuidString)"])
        }
        ctx.delete(photo)
        try? ctx.save()
    }

    // MARK: - expenses (shared cost split)

    /// Pushes a local expense to the server (upsert by id).
    func pushExpense(_ expense: Expense) async {
        guard syncEnabled, let event = expense.event else { return }
        let dto = ExpenseDTO(id: expense.id, event_id: event.id,
                             title: expense.title, amount: expense.amount,
                             paid_by: expense.paidBy, note: expense.note,
                             paid_at: expense.paidAt)
        let _: ExpenseDTO? = try? await client.upsert("expenses", dto)
    }

    /// Deletes an expense on the server, then locally.
    func deleteExpense(_ expense: Expense) async {
        guard let container else { return }
        if syncEnabled {
            try? await client.delete("expenses",
                                     matching: ["id": "eq.\(expense.id.uuidString)"])
        }
        container.mainContext.delete(expense)
        try? container.mainContext.save()
    }

    /// Pulls the shared expenses for an event, merging rows into SwiftData.
    func pullExpenses(eventId: UUID) async {
        guard syncEnabled, let container else { return }
        let ctx = container.mainContext
        let eid = eventId.uuidString
        guard let dtos: [ExpenseDTO] = try? await client.get(
            "expenses", query: ["event_id": "eq.\(eid)", "order": "paid_at.asc"]
        ) else { return }
        let eiv = eventId
        guard let event = try? ctx.fetch(
            FetchDescriptor<Event>(predicate: #Predicate { $0.id == eiv })).first
        else { return }
        for dto in dtos {
            let xid = dto.id
            if let existing = try? ctx.fetch(
                FetchDescriptor<Expense>(predicate: #Predicate { $0.id == xid })
            ).first {
                existing.title = dto.title
                existing.amount = dto.amount
                existing.paidBy = dto.paid_by
                existing.note = dto.note
                if let paidAt = dto.paid_at { existing.paidAt = paidAt }
                // Heal the stored foreign key (Dec 1, 2026 migration) and
                // re-link the row to the event.
                if existing.eventId != dto.event_id { existing.eventId = dto.event_id }
                if !event.expenses.contains(where: { $0.id == existing.id }) {
                    event.expenses.append(existing)
                }
                continue
            }
            let expense = Expense(id: dto.id, title: dto.title,
                                  amount: dto.amount, paidBy: dto.paid_by,
                                  note: dto.note, paidAt: dto.paid_at ?? Date(),
                                  event: event)
            ctx.insert(expense)
            event.expenses.append(expense)
        }
        try? ctx.save()
    }

    /// Subscribes to expense changes for an event. Cancel when leaving the view.
    func subscribeExpenses(eventId: UUID) async -> SupabaseRealtime.Subscription? {
        guard syncEnabled else { return nil }
        let filter = "event_id=eq.\(eventId.uuidString)"
        return await realtime.subscribe(
            table: "expenses", events: ["INSERT", "UPDATE", "DELETE"], filter: filter
        ) { [weak self] change in
            Task { @MainActor in
                guard let self else { return }
                switch change.type {
                case "DELETE":
                    if let record = change.record,
                       let id = record["id"]?.uuidValue {
                        await self.removeLocalExpense(id: id)
                    }
                case "INSERT", "UPDATE":
                    if let record = change.record,
                       let dto = ExpenseDTO(record: record) {
                        await self.pullExpenses(eventId: dto.event_id)
                    }
                default: break
                }
            }
        }
    }

    private func removeLocalExpense(id: UUID) async {
        guard let container else { return }
        let ctx = container.mainContext
        let xid = id
        if let existing = try? ctx.fetch(
            FetchDescriptor<Expense>(predicate: #Predicate { $0.id == xid })
        ).first {
            ctx.delete(existing)
            try? ctx.save()
        }
    }

    // MARK: - push registration

    /// Registers this device's APNs token so the push relay knows where to
    /// send notifications. Replaces any prior tokens for this user, which
    /// also handles reinstalls cleanly.
    /// Registers this device's APNs token so the push relay knows where to
    /// send notifications. Replaces any prior tokens for this user, which
    /// also handles reinstalls cleanly. The token is also cached in
    /// PushNotifications and re-registered after start() so a new identity
    /// (sign-out, Apple restore) gets pushes without a relaunch.
    func registerDeviceToken(_ token: String) async {
        guard syncEnabled, let userId = await auth.userId else {
            pushStatus = "Waiting to connect — will retry"
            return
        }
        let uid = userId.uuidString
        try? await client.delete("device_tokens", matching: ["user_id": "eq.\(uid)"])
        struct TokenDTO: Codable {
            var user_id: UUID
            var device_token: String
            var platform: String
        }
        let dto = TokenDTO(user_id: userId, device_token: token, platform: "ios")
        do {
            let _: TokenDTO = try await client.insert("device_tokens", dto)
            pushStatus = "Registered (…\(token.suffix(6)))"
        } catch {
            pushStatus = "Token upload failed: \(error.localizedDescription)"
        }
    }

    /// Asks the relay to push a test notification to THIS user's devices and
    /// returns a plain-language result (token count, Apple's response).
    func sendTestPush() async -> String {
        struct TestPushResult: Decodable {
            var ok: Bool?
            var tokens: Int?
            var sent: Int?
            var results: [String]?
            var apns: String?
            var error: String?
        }
        guard SupabaseConfig.isConfigured else { return "Not configured." }
        do {
            let token = try await auth.accessToken()
            var request = URLRequest(url: RelayConfig.baseURL.appendingPathComponent("test-push"))
            request.httpMethod = "POST"
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let r = try? JSONDecoder().decode(TestPushResult.self, from: data)
            guard status == 200, let r else {
                return "Relay answered HTTP \(status). \(r?.error ?? "")"
            }
            if (r.tokens ?? 0) == 0 {
                return "The relay has no push token for you yet (\(pushStatus)). Relaunch the app, or check notification permission."
            }
            let detail = (r.results ?? []).joined(separator: ", ")
            return "Devices: \(r.tokens ?? 0), delivered to Apple: \(r.sent ?? 0) (\(r.apns ?? "?")). Apple said: \(detail). A banner should arrive within seconds."
        } catch {
            return "Couldn't reach the push relay: \(error.localizedDescription)"
        }
    }

    /// Called when the user taps a push; the relevant list view navigates.
    func handlePushTap(circleId: String?, eventId: String?) {
        let route = PushRoute(circleID: circleId.flatMap(UUID.init(uuidString:)),
                              eventID: eventId.flatMap(UUID.init(uuidString:)))
        guard route.circleID != nil || route.eventID != nil else { return }
        pendingRoute = route
    }

    /// Cancels a realtime subscription (e.g. when leaving the album view).
    func unsubscribe(_ sub: SupabaseRealtime.Subscription) async {
        await realtime.unsubscribe(sub)
    }

    /// Changes a circle's invite policy and syncs it. Owner-only by UI gating.
    func setInvitePolicy(_ policy: String, for circle: CircleGroup) async {
        circle.invitePolicy = policy
        if let container {
            try? container.mainContext.save()
        }
        await syncCircle(circle)
    }

    /// Changes a circle's visibility (private/public) and syncs it.
    /// Owner-only by UI gating.
    func setVisibility(_ visibility: String, for circle: CircleGroup) async {
        circle.visibility = visibility
        if let container {
            try? container.mainContext.save()
        }
        await syncCircle(circle)
    }

    /// Sets a member's role ("admin" or "member"). Owner-only by UI gating;
    /// the owner's own role can never be changed here.
    func setMemberRole(_ role: String, for member: CircleMember, in circle: CircleGroup) async {
        guard role == "admin" || role == "member" else { return }
        // Never touch the owner's role.
        if let ownerId = circle.ownerId, member.userId == ownerId { return }
        if member.isMe, let me = await auth.userId, circle.ownerId == me { return }
        member.role = role
        if let container {
            try? container.mainContext.save()
        }
        await syncCircle(circle)
    }

    /// Toggles join approval for a private circle. Owner-only by UI gating.
    func setRequireApproval(_ required: Bool, for circle: CircleGroup) async {
        circle.requireApproval = required
        if let container {
            try? container.mainContext.save()
        }
        await syncCircle(circle)
    }

    /// Generates a fresh invite code, killing old QR codes and links.
    /// Owner-only by UI gating.
    func rotateInviteCode(for circle: CircleGroup) async {
        circle.inviteCode = Self.makeInviteCode()
        if let container {
            try? container.mainContext.save()
        }
        await syncCircle(circle)
    }

    /// Removes the invite code; links and QR codes work without one again.
    /// Owner-only by UI gating.
    func clearInviteCode(for circle: CircleGroup) async {
        circle.inviteCode = nil
        if let container {
            try? container.mainContext.save()
        }
        await syncCircle(circle)
    }

    private static func makeInviteCode() -> String {
        let chars = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        return String((0..<8).map { _ in chars.randomElement()! })
    }

    /// Pending join requests for a circle, oldest first.
    func fetchJoinRequests(for circle: CircleGroup) async -> [JoinRequestDTO] {
        guard syncEnabled else { return [] }
        do {
            let reqs: [JoinRequestDTO] = try await client.get(
                "circle_join_requests",
                query: ["circle_id": "eq.\(circle.id.uuidString)",
                        "status": "eq.pending",
                        "order": "requested_at.asc"])
            return reqs
        } catch {
            return []
        }
    }

    /// Approves a join request: adds the requester as a member attributed
    /// to the approver, and clears the request. Owner/admin by UI gating.
    func approveJoinRequest(_ request: JoinRequestDTO, in circle: CircleGroup) async {
        guard let container else { return }
        let ctx = container.mainContext
        let me = await auth.userId
        do {
            try await client.delete("circle_join_requests",
                                    matching: ["id": "eq.\(request.id.uuidString)"])
            let member = CircleMember(id: UUID(), name: request.name,
                                      userId: request.user_id,
                                      circleGroup: circle, role: "member",
                                      addedByUserId: me, addedByName: myDisplayName)
            ctx.insert(member)
            circle.members.append(member)
            try? ctx.save()
            await syncCircle(circle)
            joinNotice = "\(request.name) joined \(circle.name)."
        } catch {
            joinNotice = "Couldn't approve that request. Check your connection and try again."
        }
    }

    /// Declines a join request. Owner/admin by UI gating.
    func declineJoinRequest(_ request: JoinRequestDTO) async {
        do {
            try await client.delete("circle_join_requests",
                                    matching: ["id": "eq.\(request.id.uuidString)"])
        } catch {
            joinNotice = "Couldn't decline that request. Check your connection and try again."
        }
    }

    /// Transfers ownership to another linked member. The previous owner
    /// steps down to admin. Owner-only by UI gating.
    func transferOwnership(to member: CircleMember, in circle: CircleGroup) async {
        guard let newOwnerId = member.userId else { return }
        let me = await auth.userId
        guard circle.ownerId == me, newOwnerId != me else { return }
        circle.ownerId = newOwnerId
        member.role = "owner"
        if let mine = circle.members.first(where: { $0.isMe }) {
            mine.role = "admin"
        }
        if let container {
            try? container.mainContext.save()
        }
        await syncCircle(circle)
        joinNotice = "\(member.name) is now the owner of \(circle.name)."
    }

    // MARK: - manual sync

    /// Repairs the stored foreign keys added Dec 1, 2026 (eventId on
    /// EventPhoto/ChatMessage/Expense/Attendee, circleId on EventInvite).
    /// SwiftData's lightweight migration gives pre-existing rows a random
    /// default, so re-derive each key from the relationship. A no-op once
    /// healed; runs at start() and on every syncNow() convergence pass.
    /// Without this, the new eventId-based @Query filters would read 0
    /// rows for anything written before the migration.
    func backfillChildForeignKeys() {
        guard let container else { return }
        let ctx = container.mainContext
        var changed = false
        if let photos = try? ctx.fetch(FetchDescriptor<EventPhoto>()) {
            for photo in photos where photo.eventId != photo.event?.id {
                photo.eventId = photo.event?.id ?? photo.eventId
                changed = true
            }
        }
        if let messages = try? ctx.fetch(FetchDescriptor<ChatMessage>()) {
            for message in messages where message.eventId != message.event?.id {
                message.eventId = message.event?.id ?? message.eventId
                changed = true
            }
        }
        if let expenses = try? ctx.fetch(FetchDescriptor<Expense>()) {
            for expense in expenses where expense.eventId != expense.event?.id {
                expense.eventId = expense.event?.id ?? expense.eventId
                changed = true
            }
        }
        if let attendees = try? ctx.fetch(FetchDescriptor<Attendee>()) {
            for attendee in attendees where attendee.eventId != attendee.event?.id {
                attendee.eventId = attendee.event?.id ?? attendee.eventId
                changed = true
            }
        }
        if let invites = try? ctx.fetch(FetchDescriptor<EventInvite>()) {
            for invite in invites where invite.circleId != invite.circleGroup?.id {
                invite.circleId = invite.circleGroup?.id ?? invite.circleId
                changed = true
            }
        }
        if changed { try? ctx.save() }
    }

    /// Full convergence pass, also wired to pull-to-refresh: re-pulls
    /// circles, heals my membership in every local circle, re-pulls events,
    /// and rebuilds the live subscriptions from the healed membership set.
    func syncNow() async {
        guard syncEnabled, let container else { return }
        await pullMyCircles()
        let ctx = container.mainContext
        if let circles = try? ctx.fetch(FetchDescriptor<CircleGroup>()) {
            for circle in circles {
                await ensureMyMembership(in: circle)
            }
            try? ctx.save()
        }
        await pullMyEvents()
        backfillChildForeignKeys()
        await fetchMemberAvatars()
        await refreshLiveSubscriptions()
    }

    /// Updates the display name everywhere: the service cache, all local
    /// member rows for the local user, the server profile, and the server
    /// member rows. Without this a rename only changed the local label —
    /// other members kept seeing the old name forever.
    /// Updates the display name locally and on the server.
    /// Returns false when the server update failed — callers should revert
    /// the local change or warn, otherwise this device diverges from others.
    @discardableResult
    func updateDisplayName(_ newName: String) async -> Bool {
        myDisplayName = newName
        guard let container else { return true }
        let ctx = container.mainContext
        let mine = (try? ctx.fetch(FetchDescriptor<CircleMember>(
            predicate: #Predicate { $0.isMe }))) ?? []
        for m in mine { m.name = newName }
        try? ctx.save()
        // Keep the who-sent-what trail intact on this phone, even offline:
        // a rename rewrites the sender name on the author's own messages.
        // Otherwise old messages keep the old name and new ones get the
        // new name, and one person's messages look like two people.
        let myMessages = (try? ctx.fetch(FetchDescriptor<ChatMessage>(
            predicate: #Predicate { $0.isMe }))) ?? []
        for m in myMessages { m.senderName = newName }
        try? ctx.save()
        guard syncEnabled, let me = await auth.userId else { return true }
        // Preserve the existing avatar: a blind upsert would null it out.
        let existing: [ProfileDTO] = (try? await client.get(
            "profiles", query: ["id": "eq.\(me.uuidString)"])) ?? []
        let avatar = existing.first?.avatar_url ?? myAvatarURL?.absoluteString
        let profile = ProfileDTO(id: me, display_name: newName, avatar_url: avatar)
        guard (try? await client.upsert("profiles", profile) as ProfileDTO?) != nil else {
            return false
        }
        for m in mine {
            guard let circle = m.circleGroup else { continue }
            let dto = CircleMemberDTO(id: m.id, circle_id: circle.id, user_id: me,
                                      name: newName, handle: cleanHandle(m.handle),
                                      role: m.role,
                                      added_by_user_id: m.addedByUserId,
                                      added_by_name: m.addedByName)
            let _: CircleMemberDTO? = try? await client.upsert("circle_members", dto)
        }
        // Same rename on the server, so other members' phones see one
        // consistent name on the author's old messages too.
        struct SenderNamePatch: Encodable { var sender_name: String }
        let _: [ChatMessageDTO]? = try? await client.update(
            "chat_messages", SenderNamePatch(sender_name: newName),
            matching: ["user_id": "eq.\(me.uuidString)"])
        return true
    }

    // MARK: - chat

    /// Posts a message. The caller creates the local SwiftData row with the
    /// returned id first, so the realtime echo dedupes cleanly.
    /// Sends a chat message. Returns true on success; false when the send
    /// failed (offline, backend error) and the message exists only locally.
    @discardableResult
    func sendChatMessage(id: UUID = UUID(), eventId: UUID, body: String, senderName: String) async -> Bool {
        guard syncEnabled else { return false }
        let dto = ChatMessageDTO(id: id, event_id: eventId, user_id: await auth.userId,
                                 sender_name: senderName, body: body)
        do {
            let _: ChatMessageDTO = try await client.insert("chat_messages", dto)
            return true
        } catch {
            // Offline: stays local-only for now (outbox queue is a later step).
            return false
        }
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
        ) { [weak self] change in
            Task { @MainActor in
                guard change.type == "INSERT", let record = change.record else { return }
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

    // MARK: - Moderation (Apple Guideline 1.2 / 2.1.0)
    //
    // Circle has user-generated content (event chat messages, shared-album
    // photos). Apple requires a way to flag objectionable content and to
    // block an abusive user. The server side is the two tables added by
    // 20261202_content_reports_and_blocks.sql:
    //   content_reports — flag a message or photo (recorded server-side,
    //                     hidden from the reporter immediately)
    //   user_blocks     — hide another user's messages and photos from my view
    // Blocking is one-way and hides content; nothing is deleted server-side.
    // The @Published sets (blockedUserIds, hiddenContentIds, blockedUserNames)
    // are declared with the other @Published state above; views filter on them.

    /// Flags a chat message or event photo. On success the content is
    /// hidden from the reporter immediately. Returns false when offline
    /// or the server rejects the write — the caller shows the error and
    /// leaves the content visible.
    func reportContent(type: ModerationContentType, contentId: UUID,
                       reason: String) async -> Bool {
        guard syncEnabled, let reporter = await auth.userId else { return false }
        let dto = ContentReportDTO(reporter_id: reporter,
                                   content_type: type.rawValue,
                                   content_id: contentId, reason: reason)
        do {
            let _: ContentReportDTO = try await client.insert("content_reports", dto)
            hiddenContentIds.insert(contentId)
            return true
        } catch {
            return false
        }
    }

    /// Blocks a user: their chat messages and album photos disappear from
    /// my view. Idempotent — blocking someone already blocked is a no-op
    /// success. Returns false when offline or the server rejects the write.
    func blockUser(_ userId: UUID, displayName: String) async -> Bool {
        guard syncEnabled, let blocker = await auth.userId else { return false }
        guard blocker != userId else { return false }
        if blockedUserIds.contains(userId) { return true }
        let dto = UserBlockDTO(blocker_id: blocker, blocked_id: userId)
        do {
            let _: UserBlockDTO = try await client.insert("user_blocks", dto)
            blockedUserIds.insert(userId)
            blockedUserNames[userId] = displayName
            return true
        } catch {
            return false
        }
    }

    /// Unblocks a user: their content becomes visible again. Returns false
    /// when offline or the server rejects the delete.
    func unblockUser(_ userId: UUID) async -> Bool {
        guard syncEnabled, let blocker = await auth.userId else { return false }
        do {
            try await client.delete("user_blocks", matching: [
                "blocker_id": "eq.\(blocker.uuidString)",
                "blocked_id": "eq.\(userId.uuidString)",
            ])
            blockedUserIds.remove(userId)
            blockedUserNames.removeValue(forKey: userId)
            return true
        } catch {
            return false
        }
    }

    /// Loads my blocks and my reports into the @Published sets, so content
    /// from blocked users and content I reported stays hidden across
    /// launches. Called from start(); failures are silent — the app still
    /// works, and the lists refresh on the next launch.
    func refreshModerationLists() async {
        guard syncEnabled, let me = await auth.userId else { return }
        if let blocks: [UserBlockDTO] = try? await client.get(
            "user_blocks", query: ["blocker_id": "eq.\(me.uuidString)"]) {
            blockedUserIds = Set(blocks.map { $0.blocked_id })
            // Names for Profile > Blocked Users. The blocks table stores
            // ids only; display names come from profiles.
            let ids = blocks.map { $0.blocked_id }
            if !ids.isEmpty {
                let filter = "in.(\(ids.map { $0.uuidString }.joined(separator: ",")))"
                if let profiles: [ProfileDTO] = try? await client.get(
                    "profiles", query: ["id": filter]) {
                    blockedUserNames = Dictionary(
                        uniqueKeysWithValues: profiles.map { ($0.id, $0.display_name) })
                }
            }
        }
        if let reports: [ContentReportDTO] = try? await client.get(
            "content_reports", query: ["reporter_id": "eq.\(me.uuidString)"]) {
            hiddenContentIds = Set(reports.map { $0.content_id })
        }
    }

    /// True when this content should not be shown to me (I reported it).
    func isContentHidden(_ contentId: UUID) -> Bool {
        hiddenContentIds.contains(contentId)
    }

    /// True when this user's content should not be shown to me (I blocked them).
    func isUserBlocked(_ userId: UUID?) -> Bool {
        guard let userId else { return false }
        return blockedUserIds.contains(userId)
    }

    // MARK: - circles

    /// Upserts the circle and its full member roster, deleting remote rows
    /// that no longer exist locally.
    func syncCircle(_ circle: CircleGroup) async {
        guard syncEnabled, let container else { return }
        let ctx = container.mainContext
        let me = await auth.userId
        do {
            // Preserve ownership: claim created_by only for circles I own or
            // that have no owner yet — never steal another owner's circle.
            let owner = circle.ownerId ?? me

            // Brand-new circle (no owner recorded yet): create the circle AND
            // my owner membership in ONE server-side transaction.
            if circle.ownerId == nil, let me {
                guard let mine = localOwnerMember(for: circle, me: me) else { return }
                let _: CreateCircleResult = try await client.rpc(
                    "create_circle",
                    CreateCircleParams(
                        p_id: circle.id, p_name: circle.name, p_detail: circle.detail,
                        p_color_hex: circle.colorHex, p_invite_policy: circle.invitePolicy,
                        p_visibility: circle.visibility,
                        p_require_approval: circle.requireApproval,
                        p_member_id: mine.id, p_member_name: mine.name,
                        p_member_handle: mine.handle, p_invite_code: circle.inviteCode,
                        p_latitude: circle.latitude, p_longitude: circle.longitude,
                        p_location_name: circle.locationName))
            }

            // Only the owner's device writes the photo column, so a stale
            // copy elsewhere can never revert a newer photo. Nil is omitted
            // from the upsert, leaving the server value untouched.
            let writesPhoto = (me != nil && owner == me)
            // Location rides the same upsert, so edits to it sync back too.
            // Caveat (same nil-omission rule as photo): clearing a location
            // locally leaves the last server value in place — a cleared
            // location only takes effect on the server once a new one is set.
            let circleDTO = CircleDTO(id: circle.id, name: circle.name, detail: circle.detail,
                                      color_hex: circle.colorHex, created_by: owner,
                                      invite_policy: circle.invitePolicy,
                                      visibility: circle.visibility,
                                      require_approval: circle.requireApproval,
                                      invite_code: circle.inviteCode,
                                      photo_url: writesPhoto ? circle.photoURL : nil,
                                      latitude: circle.latitude,
                                      longitude: circle.longitude,
                                      location_name: circle.locationName)
            let _: CircleDTO = try await client.upsert("circles", circleDTO)
            // Reflect ownership locally so invite gating works immediately.
            if circle.ownerId == nil { circle.ownerId = owner }
            // If I own this circle, my own row must exist locally with my userId.
            if let me, owner == me { _ = localOwnerMember(for: circle, me: me) }

            // Merge first: pull remote members into the local list BEFORE
            // pushing. A stale local list must never delete legitimate
            // remote members.
            let remote: [CircleMemberDTO]? = try await client.get(
                "circle_members",
                query: ["circle_id": "eq.\(circle.id.uuidString)"])
            for dto in remote ?? [] {
                await upsertLocalMember(dto, in: ctx, circle: circle)
            }
            try? ctx.save()
            await dedupeMembers(of: circle, in: ctx)

            // upsertLocalMember merges a remote row for a linked user into a
            // local row with a DIFFERENT id. Push such rows under the server's
            // id so they update in place — with the (circle_id, user_id) unique
            // index a second insert for the same person would be rejected.
            var remoteIDByUser: [UUID: UUID] = [:]
            for row in remote ?? [] {
                if let uid = row.user_id, remoteIDByUser[uid] == nil {
                    remoteIDByUser[uid] = row.id
                }
            }
            var adoptedRemoteIDs = Set<UUID>()

            for member in circle.members {
                member.handle = cleanHandle(member.handle)
                // The owner's row always syncs as owner — a stale local role
                // must never demote them server-side.
                var role = member.role
                if member.userId == owner || (member.isMe && owner == me) {
                    role = "owner"
                    member.role = "owner"
                }
                let wireID = member.userId.flatMap { remoteIDByUser[$0] } ?? member.id
                if wireID != member.id { adoptedRemoteIDs.insert(wireID) }
                let dto = CircleMemberDTO(id: wireID, circle_id: circle.id,
                                          user_id: member.userId, name: member.name,
                                          handle: member.handle, role: role,
                                          added_by_user_id: member.addedByUserId,
                                          added_by_name: member.addedByName)
                let _: CircleMemberDTO = try await client.upsert("circle_members", dto)
            }
            // Delete-missing is only safe now that local is complete:
            // anything remote-but-not-local was deliberately removed here.
            // Rows adopted above are local in everything but id — keep them.
            let localIDs = Set(circle.members.map { $0.id }).union(adoptedRemoteIDs)
            for row in remote ?? [] where !localIDs.contains(row.id) {
                try? await client.delete("circle_members",
                                         matching: ["id": "eq.\(row.id.uuidString)"])
            }
            // A brand-new circle isn't in the live subscription filters built
            // at launch — resubscribe so joins to this circle stream in live.
            await refreshLiveSubscriptions()
        } catch {
            reportSyncFailure("“\(circle.name)”", error)
        }
    }

    func deleteCircle(id: UUID) async {
        guard syncEnabled else { return }
        try? await client.delete("circle_members",
                                 matching: ["circle_id": "eq.\(id.uuidString)"])
        try? await client.delete("circles",
                                 matching: ["id": "eq.\(id.uuidString)"])
        liveFilters.removeValue(forKey: "circle_members")
        liveFilters.removeValue(forKey: "event_invites")
        await refreshLiveSubscriptions()
    }

    // MARK: - events

    /// Upserts the event plus its invites and RSVPs, deleting remote rows
    /// that no longer exist locally.
    /// Upserts the event, its invites and my view of the RSVPs.
    /// Server rules: events_update and event_invites_write need
    /// can_manage_event; rsvps only need can_see_event. So the events row and
    /// the invites are written ONLY by managers, while RSVPs are always
    /// written. Non-managers never delete other members' rows.
    func syncEvent(_ event: Event) async {
        guard syncEnabled, let container else { return }
        let me = await auth.userId
        do {
            // createdBy == nil: an event created on this device before
            // myUserId was known. Treat as mine so a brand-new event is never
            // left unwritten; the server still decides.
            let canManage = event.createdBy == nil || isEventManager(event, me: me)

            if canManage {
                let dto = EventDTO(
                    id: event.id, title: event.title, details: event.details,
                    starts_at: event.startsAt, ends_at: event.endsAt,
                    location_name: event.locationName, latitude: event.latitude,
                    longitude: event.longitude, geofence_radius: event.geofenceRadius,
                    plus_ones_allowed: event.plusOnesAllowed,
                    admission_code: event.admissionCode,
                    recurrence: event.recurrence.rawValue, created_by: me)
                let _: EventDTO = try await client.upsert("events", dto)
            }
            await dedupeRSVPs(of: event)
            // Merge remote invites/RSVPs into local first — a stale local
            // list must never delete rows created by other members.
            let eid = event.id.uuidString
            let ctx = container.mainContext
            let remoteInvites: [EventInviteDTO] = (try? await client.get(
                "event_invites", query: ["event_id": "eq.\(eid)"])) ?? []
            for row in remoteInvites { upsertLocalInvite(row, in: ctx) }
            let remoteRSVPs: [RSVPDTO] = (try? await client.get(
                "rsvps", query: ["event_id": "eq.\(eid)"])) ?? []
            for row in remoteRSVPs { await upsertLocalRSVP(row, in: ctx) }
            try? ctx.save()

            if canManage {
                for invite in event.invites {
                    guard let circle = invite.circleGroup else { continue }
                    let dto = EventInviteDTO(id: invite.id, event_id: event.id,
                                             circle_id: circle.id, invited_by: me,
                                             invited_at: invite.invitedAt)
                    let _: EventInviteDTO = try await client.upsert("event_invites", dto)
                }
            }
            // RSVPs: always, for every member.
            for rsvp in event.rsvps {
                let dto = RSVPDTO(id: rsvp.id, event_id: event.id, user_id: rsvp.userId,
                                  guest_name: rsvp.guestName, status: rsvp.status.rawValue,
                                  plus_one_count: rsvp.plusOneCount,
                                  plus_one_names: rsvp.plusOneNames,
                                  vouched: rsvp.vouched, responded_at: rsvp.respondedAt)
                let _: RSVPDTO = try await client.upsert("rsvps", dto)
            }

            // Delete-missing is only safe after the merge above: anything
            // remote-but-not-local was deliberately removed on this device.
            let localRSVPIDs = Set(event.rsvps.map { $0.id })
            if canManage {
                let localInviteIDs = Set(event.invites.map { $0.id })
                for row in remoteInvites where !localInviteIDs.contains(row.id) {
                    try? await client.delete("event_invites",
                                             matching: ["id": "eq.\(row.id.uuidString)"])
                }
                for row in remoteRSVPs where !localRSVPIDs.contains(row.id) {
                    try? await client.delete("rsvps",
                                             matching: ["id": "eq.\(row.id.uuidString)"])
                }
            } else if let me {
                // Non-manager: NEVER delete other members' RSVPs (rsvps_delete
                // would let a null-user guest row go). Only prune stale
                // duplicates of MY OWN RSVP, which RLS allows (user_id = me).
                for row in remoteRSVPs
                where !localRSVPIDs.contains(row.id) && row.user_id == me {
                    try? await client.delete("rsvps",
                                             matching: ["id": "eq.\(row.id.uuidString)"])
                }
            }
            await refreshLiveSubscriptions()
        } catch {
            reportSyncFailure("“\(event.title)”", error)
        }
    }

    /// Deletes an event. Only the `events` row is deleted: rsvps,
    /// event_invites, chat_messages, attendees, event_photos and expenses
    /// all reference events(id) ON DELETE CASCADE, so the children go
    /// with it. Deleting the children first would be a hazard: rsvps
    /// carry user_id = nil, and rsvps_delete lets ANY member who can see
    /// the event delete null-user RSVPs — a non-manager could wipe
    /// everyone's RSVPs and only then fail the events delete itself.
    /// The server still enforces events_delete (can_manage_event), so
    /// the UI gates the button with canManageEvent as well.
    func deleteEvent(id: UUID) async {
        guard syncEnabled else { return }
        try? await client.delete("events", matching: ["id": "eq.\(id.uuidString)"])
        liveFilters.removeValue(forKey: "rsvps")
        await refreshLiveSubscriptions()
    }

    /// Pulls every event I'm connected to: events I created plus events
    /// inviting any circle I'm a member of.
    func pullMyEvents() async {
        guard syncEnabled, let container else { return }
        guard let me = await auth.userId else { return }
        let ctx = container.mainContext
        do {
            let memberships: [CircleMemberDTO] = try await client.get(
                "circle_members", query: ["user_id": "eq.\(me.uuidString)"])
            let circleIDs = Set(memberships.map { $0.circle_id })
            var eventIDs = Set<UUID>()
            if !circleIDs.isEmpty {
                let idList = circleIDs.map { $0.uuidString }.joined(separator: ",")
                let invites: [EventInviteDTO] = try await client.get(
                    "event_invites", query: ["circle_id": "in.(\(idList))"])
                eventIDs.formUnion(invites.map { $0.event_id })
            }
            let mine: [EventDTO] = try await client.get(
                "events", query: ["created_by": "eq.\(me.uuidString)"])
            eventIDs.formUnion(mine.map { $0.id })
            guard !eventIDs.isEmpty else { return }
            let idList = eventIDs.map { $0.uuidString }.joined(separator: ",")
            let events: [EventDTO] = try await client.get(
                "events", query: ["id": "in.(\(idList))"])
            let invites: [EventInviteDTO] = try await client.get(
                "event_invites", query: ["event_id": "in.(\(idList))"])
            let rsvps: [RSVPDTO] = try await client.get(
                "rsvps", query: ["event_id": "in.(\(idList))"])
            for dto in events { upsertLocalEvent(dto, in: ctx) }
            for dto in invites { upsertLocalInvite(dto, in: ctx) }
            for dto in rsvps { await upsertLocalRSVP(dto, in: ctx) }
            try? ctx.save()
            // Heal: an RSVP of mine that exists locally but not on the server
            // (e.g. it was rejected by the old build). Push just that row.
            await pushMyMissingRSVPs(remote: rsvps, eventIDs: eventIDs, me: me, ctx: ctx)
        } catch {
            // Offline: keep whatever is cached locally.
        }
    }

    private func pushMyMissingRSVPs(remote: [RSVPDTO], eventIDs: Set<UUID>,
                                    me: UUID, ctx: ModelContext) async {
        let events = (try? ctx.fetch(FetchDescriptor<Event>())) ?? []
        for event in events where eventIDs.contains(event.id) {
            guard let mine = event.rsvps.first(where: {
                $0.userId == me || isMyGuestName($0.guestName) }),
                  mine.status != .none else { continue }
            let hasRemote = remote.contains {
                $0.event_id == event.id && ($0.user_id == me || isMyGuestName($0.guest_name))
            }
            guard !hasRemote else { continue }
            mine.userId = me
            let dto = RSVPDTO(id: mine.id, event_id: event.id, user_id: me,
                              guest_name: mine.guestName, status: mine.status.rawValue,
                              plus_one_count: mine.plusOneCount,
                              plus_one_names: mine.plusOneNames,
                              vouched: mine.vouched, responded_at: mine.respondedAt)
            do {
                let _: RSVPDTO = try await client.upsert("rsvps", dto)
            } catch {
                reportSyncFailure("your RSVP for “\(event.title)”", error)
            }
        }
        try? ctx.save()
    }

    // MARK: - check-ins (shared attendance)

    /// Pushes every local check-in for an event to the server (upsert by
    /// id, so re-pushing is a no-op). user_id is set only for my own
    /// check-in — a host checking in a guest by name has no linked user,
    /// and att_delete lets the owner delete their own row or a manager
    /// delete any row, which matches that shape.
    func pushAttendees(for event: Event) async {
        guard syncEnabled, let container else { return }
        let ctx = container.mainContext
        let me = await auth.userId
        let eid = event.id
        let attendees = (try? ctx.fetch(
            FetchDescriptor<Attendee>(predicate: #Predicate { $0.eventId == eid })
        )) ?? []
        for attendee in attendees {
            let dto = AttendeeDTO(
                id: attendee.id, event_id: event.id,
                user_id: attendee.guestName == myDisplayName ? me : nil,
                guest_name: attendee.guestName,
                checked_in_at: attendee.checkedInAt,
                method: attendee.method.rawValue)
            let _: AttendeeDTO? = try? await client.upsert("attendees", dto)
        }
    }

    /// Pulls the shared check-ins for an event, merging rows into
    /// SwiftData. `attendees` is NOT in the supabase_realtime
    /// publication, so there is no live stream for it — callers pull on
    /// entering the event (EventDetailView) instead.
    func pullAttendees(eventId: UUID) async {
        guard syncEnabled, let container else { return }
        let ctx = container.mainContext
        let eid = eventId.uuidString
        guard let dtos: [AttendeeDTO] = try? await client.get(
            "attendees", query: ["event_id": "eq.\(eid)", "order": "checked_in_at.asc"]
        ) else { return }
        let eiv = eventId
        guard let event = try? ctx.fetch(
            FetchDescriptor<Event>(predicate: #Predicate { $0.id == eiv })).first
        else { return }
        for dto in dtos {
            let aid = dto.id
            if let existing = try? ctx.fetch(
                FetchDescriptor<Attendee>(predicate: #Predicate { $0.id == aid })
            ).first {
                existing.guestName = dto.guest_name
                existing.checkedInAt = dto.checked_in_at
                existing.method = CheckInMethod(rawValue: dto.method) ?? .manual
                // Heal the stored foreign key (Dec 1, 2026 migration) and
                // re-link the row to the event.
                if existing.eventId != dto.event_id { existing.eventId = dto.event_id }
                if !event.attendees.contains(where: { $0.id == existing.id }) {
                    event.attendees.append(existing)
                }
                continue
            }
            let attendee = Attendee(id: dto.id, guestName: dto.guest_name,
                                    checkedInAt: dto.checked_in_at,
                                    method: CheckInMethod(rawValue: dto.method) ?? .manual,
                                    event: event)
            ctx.insert(attendee)
            event.attendees.append(attendee)
        }
        try? ctx.save()
    }

    // MARK: - live subscriptions

    /// Filters currently subscribed per table; used to avoid redundant re-subscribes.
    private var liveFilters: [String: String] = [:]

    /// (Re)subscribes to live row changes for my circles and events.
    /// Call at launch and whenever my circle/event set changes (join, new event).
    func refreshLiveSubscriptions() async {
        guard syncEnabled, let container else { return }
        guard let me = await auth.userId else { return }
        let ctx = container.mainContext
        // Circles I'm in → member + invite streams.
        let memberships: [CircleMemberDTO] = (try? await client.get(
            "circle_members", query: ["user_id": "eq.\(me.uuidString)"])) ?? []
        let circleIDs = Set(memberships.map { $0.circle_id })
        if !circleIDs.isEmpty {
            let filter = "circle_id=in.(\(circleIDs.map { $0.uuidString }.joined(separator: ",")))"
            if liveFilters["circle_members"] != filter {
                liveFilters["circle_members"] = filter
                await realtime.subscribe(table: "circle_members", events: ["*"], filter: filter) {
                    [weak self] change in
                    Task { @MainActor in await self?.handleMemberChange(change) }
                }
            }
            if liveFilters["event_invites"] != filter {
                liveFilters["event_invites"] = filter
                await realtime.subscribe(table: "event_invites", events: ["*"], filter: filter) {
                    [weak self] change in
                    Task { @MainActor in await self?.handleInviteChange(change) }
                }
            }
        }
        // My events → RSVP stream.
        let events = (try? ctx.fetch(FetchDescriptor<Event>())) ?? []
        let eventIDs = Set(events.map { $0.id })
        if !eventIDs.isEmpty {
            let filter = "event_id=in.(\(eventIDs.map { $0.uuidString }.joined(separator: ",")))"
            if liveFilters["rsvps"] != filter {
                liveFilters["rsvps"] = filter
                await realtime.subscribe(table: "rsvps", events: ["*"], filter: filter) {
                    [weak self] change in
                    Task { @MainActor in await self?.handleRSVPChange(change) }
                }
            }
        }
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

    /// Handles invite links in both forms:
    /// - `circle://join/<circle-id>?code=…` (app scheme)
    /// - `https://<AppLinks.domain>/join/<circle-id>?code=…` (universal link;
    ///   dormant until the domain serves the apple-app-site-association file)
    func handleInviteURL(_ url: URL) async {
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let code = components?.queryItems?.first(where: { $0.name == "code" })?.value
        let id: UUID?
        if url.scheme == "circle", url.host == "join" {
            id = url.pathComponents.dropFirst().first.flatMap(UUID.init(uuidString:))
        } else if url.scheme == "https", url.host == AppLinks.domain,
                  url.pathComponents.dropFirst().first == "join" {
            id = url.pathComponents.dropFirst(2).first.flatMap(UUID.init(uuidString:))
        } else {
            return
        }
        guard let id else { return }
        if started {
            await joinCircle(id: id, code: code)
        } else {
            // App was cold-launched from the link: wait for start() to drain it.
            pendingInvite = (id: id, code: code)
        }
    }

    /// Outcome of a join_circle attempt, so callers that need to react
    /// (e.g. the Join-with-code sheet showing an inline error) don't have
    /// to parse joinNotice. joinNotice is still set on every path, so
    /// existing callers (invite links, Discover) behave exactly as before.
    enum JoinCircleOutcome {
        case joined(String)      // circle name
        case requested(String)   // circle name — approval pending
        case alreadyIn(String)   // circle name
        case notFound
        case invalidCode
        case failed
    }

    /// Joins a circle via invite link. The join itself goes through the
    /// join_circle RPC (SECURITY DEFINER): under strict RLS a non-member
    /// cannot read a private circle row, so the old GET-first flow failed
    /// with "Couldn't find that circle". The RPC enforces the invite code
    /// and files a join request for private circles with approval on.
    /// Once joined, the circle row is readable and the roster is pulled
    /// the same way as before.
    @discardableResult
    func joinCircle(id: UUID, code: String? = nil) async -> JoinCircleOutcome {
        guard syncEnabled, let container else {
            joinNotice = "Still connecting — reopen the invite link in a moment."
            return .failed
        }
        let ctx = container.mainContext
        let cid = id
        do {
            if let existing = try? ctx.fetch(
                FetchDescriptor<CircleGroup>(predicate: #Predicate { $0.id == cid })
            ).first {
                await ensureMyMembership(in: existing)
                joinNotice = "You're already in \(existing.name)."
                return .alreadyIn(existing.name)
            }
            struct JoinParams: Encodable {
                var p_circle_id: UUID
                var p_code: String?
                var p_name: String
            }
            let result: JoinCircleResult = try await client.rpc(
                "join_circle",
                JoinParams(p_circle_id: id, p_code: code, p_name: myDisplayName))
            switch result.status {
            case "not_found":
                joinNotice = "Couldn't find that circle."
                return .notFound
            case "invalid_code":
                joinNotice = "This invite link has expired. Ask the owner for a fresh one."
                return .invalidCode
            case "requested":
                joinNotice = "Request sent — the owner of \(result.circle_name ?? "this circle") will approve it soon."
                return .requested(result.circle_name ?? "this circle")
            default: // "joined"
                break
            }
            // Now a member, the circle row is readable under RLS.
            let circles: [CircleDTO] = try await client.get(
                "circles", query: ["id": "eq.\(id.uuidString)"])
            guard let dto = circles.first else {
                joinNotice = "Couldn't find that circle."
                return .notFound
            }
            // Route through upsertLocalCircle so invite_policy and created_by
            // (owner) are mapped — a manual init here dropped both, leaving
            // joiners of public circles with the wrong policy and no owner.
            upsertLocalCircle(dto, in: ctx)
            guard let circle = try? ctx.fetch(
                FetchDescriptor<CircleGroup>(predicate: #Predicate { $0.id == cid })
            ).first else {
                joinNotice = "Couldn't join that circle. Check your connection and try again."
                return .failed
            }
            let members: [CircleMemberDTO] = try await client.get(
                "circle_members", query: ["circle_id": "eq.\(id.uuidString)"])
            for m in members { await upsertLocalMember(m, in: ctx, circle: circle) }
            await ensureMyMembership(in: circle)
            try? ctx.save()
            joinNotice = "You joined \(dto.name)."
            await refreshLiveSubscriptions()
            // The invite stream only delivers changes made after subscribing —
            // backfill this circle's existing events right away.
            await pullMyEvents()
            await fetchMemberAvatars()
            return .joined(dto.name)
        } catch {
            joinNotice = "Couldn't join that circle. Check your connection and try again."
            return .failed
        }
    }

    /// Outcome of a Join-with-code attempt, for the sheet's inline errors.
    enum JoinByCodeResult {
        case joined(String)
        case requested(String)
        case alreadyIn(String)
        case notFound
        case invalidCode
        /// The lookup_circle_by_code RPC doesn't exist yet — Kanayo must run
        /// the 20261201 migration in the Supabase SQL editor first.
        case notAvailable
        case failed
    }

    /// Joins a circle by its invite code (typed/pasted, e.g. shared over
    /// text or a phone call). The code doesn't encode the circle id, so this
    /// first resolves code → circle id through the lookup_circle_by_code RPC
    /// (SECURITY DEFINER — a non-member can't read private circle rows under
    /// RLS), then joins through join_circle, which re-checks the code. The
    /// N11 enforcement is untouched: the client never joins without the
    /// server code check. Codes are normalized (trimmed, uppercased) — codes
    /// are generated uppercase and join_circle compares exactly.
    func joinCircleByCode(_ code: String) async -> JoinByCodeResult {
        let normalized = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !normalized.isEmpty else { return .notFound }
        guard syncEnabled else { return .failed }
        struct LookupParams: Encodable { var p_code: String }
        struct LookupResult: Decodable {
            var status: String
            var circle_id: UUID?
            var circle_name: String?
        }
        let lookup: LookupResult
        do {
            lookup = try await client.rpc("lookup_circle_by_code", LookupParams(p_code: normalized))
        } catch let error as SupabaseError {
            // PostgREST 404 = the function doesn't exist: the migration
            // hasn't been run yet. Surface it distinctly from a network error.
            if case .http(let status, _) = error, status == 404 { return .notAvailable }
            return .failed
        } catch {
            return .failed
        }
        guard lookup.status == "found", let id = lookup.circle_id else { return .notFound }
        switch await joinCircle(id: id, code: normalized) {
        case .joined(let name): return .joined(name)
        case .requested(let name): return .requested(name)
        case .alreadyIn(let name): return .alreadyIn(name)
        case .notFound: return .notFound
        case .invalidCode: return .invalidCode
        case .failed: return .failed
        }
    }

    /// All public circles, for the Discover list.
    func publicCircles() async -> [CircleDTO] {
        guard syncEnabled else { return [] }
        do {
            let dtos: [CircleDTO] = try await client.get(
                "circles",
                query: ["visibility": "eq.public", "order": "name.asc"])
            return dtos
        } catch {
            return []
        }
    }

    /// Files a join request for a private circle with approval turned on.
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
            mine.handle = cleanHandle(mine.handle)
        }
        guard !dupes.isEmpty else { return }
        for dupe in dupes {
            circle.members.removeAll { $0.id == dupe.id }
            ctx.delete(dupe)
        }
        try? ctx.save()
    }

    /// The seed data used "me" as a handle placeholder; linked rows shouldn't carry it.
    private func cleanHandle(_ handle: String) -> String {
        handle == "me" ? "" : handle
    }

    /// Matches the local user's guest name, including the legacy "You" default
    /// used before display names were wired into RSVPs.
    private func isMyGuestName(_ name: String) -> Bool {
        name == myDisplayName || name == "You"
    }

    /// Links the local user as a member of the circle (local row + server
    /// upsert). Idempotent: no-ops when a linked row already exists.
    /// The creator must always be a member of their own circles — without
    /// this, invite joins are invisible to the creator and the circle
    /// vanishes from fresh installs (pulls are membership-based).
    /// Offline is normal and stays quiet. A server rejection is surfaced
    /// through joinNotice (already shown as an alert by the UI).
    private func reportSyncFailure(_ what: String, _ error: Error) {
        if error is URLError { return }
        if let se = error as? SupabaseError, case .http(let status, _) = se, status == 0 { return }
        guard joinNotice == nil else { return }   // one alert at a time
        joinNotice = "Couldn't save \(what) to the server. \(error.localizedDescription)"
    }

    /// Ensures my own local member row exists in `circle`, carries my userId,
    /// and is the owner row. Local only; the caller syncs.
    private func localOwnerMember(for circle: CircleGroup, me: UUID) -> CircleMember? {
        guard let container else { return nil }
        let ctx = container.mainContext
        let mine: CircleMember
        if let existing = circle.members.first(where: { $0.userId == me || $0.isMe }) {
            mine = existing
        } else {
            mine = CircleMember(name: myDisplayName, userId: me, isMe: true, circleGroup: circle)
            ctx.insert(mine)
            circle.members.append(mine)
        }
        mine.userId = me
        mine.isMe = true
        mine.role = "owner"
        mine.handle = cleanHandle(mine.handle)
        try? ctx.save()
        return mine
    }

    func ensureMyMembership(in circle: CircleGroup) async {
        guard let container else { return }
        let ctx = container.mainContext
        guard let me = await auth.userId else { return }

        // A circle with no recorded owner has never reached the server. Pushing
        // an owner row now would be rejected (the circle row doesn't exist yet),
        // so create it first: syncCircle's create_circle RPC makes the circle
        // AND my owner membership in one transaction. If that fails offline, we
        // simply return quietly; genuine server rejections are reported by
        // syncCircle itself.
        if circle.ownerId == nil {
            await syncCircle(circle)
            return
        }

        let mine: CircleMember
        if let existing = circle.members.first(where: { $0.userId == me || $0.isMe }) {
            mine = existing
            mine.userId = me
            mine.isMe = true
            mine.handle = cleanHandle(mine.handle)
        } else {
            mine = CircleMember(name: myDisplayName, userId: me, isMe: true, circleGroup: circle)
            ctx.insert(mine)
            circle.members.append(mine)
        }
        try? ctx.save()
        // My row keeps its role: owner when I own this circle, otherwise
        // whatever the server already assigned (admin/member).
        var myRole = mine.role
        if circle.ownerId == me { myRole = "owner" }
        mine.role = myRole
        // If the server already has my row under a different id, update THAT
        // row in place (the unique index rejects a second row for me).
        let remoteMine: [CircleMemberDTO] = (try? await client.get(
            "circle_members",
            query: ["circle_id": "eq.\(circle.id.uuidString)",
                    "user_id": "eq.\(me.uuidString)"])) ?? []
        let wireID = remoteMine.first?.id ?? mine.id
        let dto = CircleMemberDTO(id: wireID, circle_id: circle.id, user_id: me,
                                  name: mine.name, handle: mine.handle, role: myRole,
                                  added_by_user_id: mine.addedByUserId,
                                  added_by_name: mine.addedByName)
        do {
            let _: CircleMemberDTO = try await client.upsert("circle_members", dto)
        } catch {
            reportSyncFailure("your membership in “\(circle.name)”", error)
        }
    }

    private func upsertLocalCircle(_ dto: CircleDTO, in ctx: ModelContext) {
        let id = dto.id
        if let existing = try? ctx.fetch(
            FetchDescriptor<CircleGroup>(predicate: #Predicate { $0.id == id })
        ).first {
            existing.name = dto.name
            existing.detail = dto.detail
            existing.colorHex = dto.color_hex
            existing.invitePolicy = dto.invite_policy
            existing.visibility = dto.visibility
            existing.requireApproval = dto.require_approval
            existing.inviteCode = dto.invite_code
            existing.ownerId = dto.created_by
            existing.photoURL = dto.photo_url
            existing.latitude = dto.latitude
            existing.longitude = dto.longitude
            existing.locationName = dto.location_name
        } else {
            ctx.insert(CircleGroup(id: dto.id, name: dto.name,
                                   detail: dto.detail, colorHex: dto.color_hex,
                                   invitePolicy: dto.invite_policy,
                                   visibility: dto.visibility,
                                   requireApproval: dto.require_approval,
                                   inviteCode: dto.invite_code,
                                   ownerId: dto.created_by,
                                   photoURL: dto.photo_url,
                                   latitude: dto.latitude,
                                   longitude: dto.longitude,
                                   locationName: dto.location_name))
        }
    }

    private func upsertLocalMember(_ dto: CircleMemberDTO, in ctx: ModelContext,
                                   circle: CircleGroup? = nil) async {
        let id = dto.id
        if let existing = try? ctx.fetch(
            FetchDescriptor<CircleMember>(predicate: #Predicate { $0.id == id })
        ).first {
            existing.name = dto.name
            existing.handle = cleanHandle(dto.handle)
            existing.userId = dto.user_id
            existing.role = dto.role
            existing.addedByUserId = dto.added_by_user_id
            existing.addedByName = dto.added_by_name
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
            match.handle = cleanHandle(dto.handle)
            match.userId = uid
            match.role = dto.role
            match.addedByUserId = dto.added_by_user_id
            match.addedByName = dto.added_by_name
            return
        }
        let member = CircleMember(id: dto.id, name: dto.name, handle: cleanHandle(dto.handle),
                                  userId: dto.user_id, circleGroup: target, role: dto.role,
                                  addedByUserId: dto.added_by_user_id,
                                  addedByName: dto.added_by_name)
        ctx.insert(member)
        target.members.append(member)
    }

    // MARK: - private (events)

    /// Merges duplicate RSVP rows for the same linked user within an event.
    private func dedupeRSVPs(of event: Event) async {
        guard let me = await auth.userId, let container else { return }
        let ctx = container.mainContext
        var keeperByUser: [UUID: RSVP] = [:]
        var dupes: [RSVP] = []
        for rsvp in event.rsvps {
            guard let uid = rsvp.userId ?? (isMyGuestName(rsvp.guestName) ? me : nil) else { continue }
            rsvp.userId = uid
            if keeperByUser[uid] != nil { dupes.append(rsvp) }
            else { keeperByUser[uid] = rsvp }
        }
        guard !dupes.isEmpty else { return }
        for dupe in dupes {
            event.rsvps.removeAll { $0.id == dupe.id }
            ctx.delete(dupe)
        }
        try? ctx.save()
    }

    private func upsertLocalEvent(_ dto: EventDTO, in ctx: ModelContext) {
        let id = dto.id
        if let existing = try? ctx.fetch(
            FetchDescriptor<Event>(predicate: #Predicate { $0.id == id })
        ).first {
            existing.title = dto.title
            existing.details = dto.details
            existing.startsAt = dto.starts_at
            existing.endsAt = dto.ends_at
            existing.locationName = dto.location_name
            existing.latitude = dto.latitude
            existing.longitude = dto.longitude
            existing.geofenceRadius = dto.geofence_radius
            existing.plusOnesAllowed = dto.plus_ones_allowed
            existing.admissionCode = dto.admission_code
            existing.recurrence = Recurrence(rawValue: dto.recurrence) ?? .none
            existing.createdBy = dto.created_by
        } else {
            let event = Event(id: dto.id, title: dto.title, details: dto.details,
                              startsAt: dto.starts_at, endsAt: dto.ends_at,
                              locationName: dto.location_name, latitude: dto.latitude,
                              longitude: dto.longitude, geofenceRadius: dto.geofence_radius,
                              plusOnesAllowed: dto.plus_ones_allowed,
                              admissionCode: dto.admission_code,
                              recurrence: Recurrence(rawValue: dto.recurrence) ?? .none)
            event.createdBy = dto.created_by
            ctx.insert(event)
        }
    }

    private func upsertLocalInvite(_ dto: EventInviteDTO, in ctx: ModelContext) {
        let id = dto.id
        if (try? ctx.fetch(FetchDescriptor<EventInvite>(predicate: #Predicate { $0.id == id })).first) != nil {
            return
        }
        let eid = dto.event_id
        let cid = dto.circle_id
        guard let event = try? ctx.fetch(
            FetchDescriptor<Event>(predicate: #Predicate { $0.id == eid })).first,
              let circle = try? ctx.fetch(
                FetchDescriptor<CircleGroup>(predicate: #Predicate { $0.id == cid })).first
        else { return }
        let invite = EventInvite(id: dto.id, invitedAt: dto.invited_at, event: event, circleGroup: circle)
        ctx.insert(invite)
        event.invites.append(invite)
    }

    private func upsertLocalRSVP(_ dto: RSVPDTO, in ctx: ModelContext) async {
        let id = dto.id
        let me = await auth.userId
        if let existing = try? ctx.fetch(
            FetchDescriptor<RSVP>(predicate: #Predicate { $0.id == id })
        ).first {
            // Last-write-wins: a local RSVP change (setRSVP stamps
            // respondedAt = .now) must not be clobbered by the stale server
            // row we are about to overwrite. Tie goes to remote so devices
            // converge. When local is newer, keep it untouched — the upload
            // loop in syncEvent pushes it to the server.
            if existing.respondedAt > dto.responded_at {
                reflectMyRSVP(existing, me: me)
                return
            }
            existing.guestName = dto.guest_name
            existing.status = RSVPStatus(rawValue: dto.status) ?? .none
            existing.plusOneCount = dto.plus_one_count
            existing.plusOneNames = dto.plus_one_names
            existing.vouched = dto.vouched
            existing.respondedAt = dto.responded_at
            existing.userId = dto.user_id
            reflectMyRSVP(existing, me: me)
            return
        }
        let eid = dto.event_id
        guard let event = try? ctx.fetch(
            FetchDescriptor<Event>(predicate: #Predicate { $0.id == eid })).first
        else { return }
        // A row for this linked user may already exist under a different id.
        // Update it instead of duplicating.
        if let uid = dto.user_id,
           let match = event.rsvps.first(where: { $0.userId == uid || (isMyGuestName($0.guestName) && uid == me) }) {
            // Last-write-wins, as above: a newer local change wins over
            // the incoming server row.
            if match.respondedAt > dto.responded_at {
                reflectMyRSVP(match, me: me)
                return
            }
            match.guestName = dto.guest_name
            match.status = RSVPStatus(rawValue: dto.status) ?? .none
            match.plusOneCount = dto.plus_one_count
            match.plusOneNames = dto.plus_one_names
            match.vouched = dto.vouched
            match.respondedAt = dto.responded_at
            match.userId = uid
            reflectMyRSVP(match, me: me)
            return
        }
        let rsvp = RSVP(id: dto.id, guestName: dto.guest_name,
                        status: RSVPStatus(rawValue: dto.status) ?? .none,
                        plusOneCount: dto.plus_one_count, plusOneNames: dto.plus_one_names,
                        vouched: dto.vouched, userId: dto.user_id,
                        respondedAt: dto.responded_at, event: event)
        ctx.insert(rsvp)
        event.rsvps.append(rsvp)
        reflectMyRSVP(rsvp, me: me)
    }

    /// Keeps the event's local myRSVP in step with my linked RSVP row.
    private func reflectMyRSVP(_ rsvp: RSVP, me: UUID?) {
        guard let me, rsvp.userId == me, let event = rsvp.event else { return }
        event.myRSVP = rsvp.status
    }

    // MARK: - private (live change handlers)

    private func handleMemberChange(_ change: SupabaseRealtime.RealtimeChange) async {
        guard let container else { return }
        let ctx = container.mainContext
        switch change.type {
        case "DELETE":
            guard let id = change.oldRecord?["id"]?.uuidValue else { return }
            let mid = id
            guard let row = try? ctx.fetch(
                FetchDescriptor<CircleMember>(predicate: #Predicate { $0.id == mid })
            ).first else { return }
            let me = await auth.userId
            let wasMe = me != nil && row.userId == me
            let circle = row.circleGroup
            ctx.delete(row)
            if wasMe, let circle {
                // I was removed from the circle: drop it locally too.
                ctx.delete(circle)
            }
            try? ctx.save()
        default: // INSERT, UPDATE
            guard let record = change.record,
                  let dto = CircleMemberDTO(record: record) else { return }
            await upsertLocalMember(dto, in: ctx)
            try? ctx.save()
            await fetchMemberAvatars()
        }
    }

    private func handleInviteChange(_ change: SupabaseRealtime.RealtimeChange) async {
        guard let container else { return }
        let ctx = container.mainContext
        switch change.type {
        case "DELETE":
            guard let id = change.oldRecord?["id"]?.uuidValue else { return }
            let iid = id
            if let row = try? ctx.fetch(
                FetchDescriptor<EventInvite>(predicate: #Predicate { $0.id == iid })
            ).first {
                ctx.delete(row)
                try? ctx.save()
            }
        default: // INSERT, UPDATE
            guard let record = change.record,
                  let dto = EventInviteDTO(record: record) else { return }
            let eid = dto.event_id
            let known = (try? ctx.fetch(
                FetchDescriptor<Event>(predicate: #Predicate { $0.id == eid })
            ).first) != nil
            if !known {
                // Brand-new event for me: fetch it plus its RSVPs first —
                // the invite link below needs the event to exist locally.
                if let events: [EventDTO] = try? await client.get(
                    "events", query: ["id": "eq.\(eid.uuidString)"]),
                   let eventDTO = events.first {
                    upsertLocalEvent(eventDTO, in: ctx)
                    if let rsvps: [RSVPDTO] = try? await client.get(
                        "rsvps", query: ["event_id": "eq.\(eid.uuidString)"]) {
                        for r in rsvps { await upsertLocalRSVP(r, in: ctx) }
                    }
                }
                upsertLocalInvite(dto, in: ctx)
                try? ctx.save()
                await refreshLiveSubscriptions() // new event → widen the RSVP stream
            } else {
                upsertLocalInvite(dto, in: ctx)
                try? ctx.save()
            }
        }
    }

    private func handleRSVPChange(_ change: SupabaseRealtime.RealtimeChange) async {
        guard let container else { return }
        let ctx = container.mainContext
        switch change.type {
        case "DELETE":
            guard let id = change.oldRecord?["id"]?.uuidValue else { return }
            let rid = id
            if let row = try? ctx.fetch(
                FetchDescriptor<RSVP>(predicate: #Predicate { $0.id == rid })
            ).first {
                ctx.delete(row)
                try? ctx.save()
            }
        default: // INSERT, UPDATE
            guard let record = change.record,
                  let dto = RSVPDTO(record: record) else { return }
            await upsertLocalRSVP(dto, in: ctx)
            try? ctx.save()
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
           let first = existing.first {
            // Already have it (e.g. our own echo) — heal the stored
            // foreign key (Dec 1, 2026 migration).
            if first.eventId != eventId { first.eventId = eventId }
            // Heal the author id for rows written before senderUserId
            // existed (Dec 2, 2026) — blocking needs the author.
            if first.senderUserId == nil { first.senderUserId = dto.user_id }
            return
        }
        let eid = eventId
        guard let event = try? ctx.fetch(FetchDescriptor<Event>(predicate: #Predicate { $0.id == eid })).first
        else { return }
        let message = ChatMessage(id: dto.id, senderName: dto.sender_name, senderUserId: dto.user_id,
                                  body: dto.body,
                                  isMe: dto.user_id == myId, sentAt: dto.sent_at, event: event)
        ctx.insert(message)
        event.messages.append(message)
    }
}
