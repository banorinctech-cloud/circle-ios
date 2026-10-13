import Foundation

/// Supabase Realtime over the Phoenix channels protocol (vsn 1.0.0, JSON).
/// Subscribe to postgres_changes on a table (optionally filtered); the server
/// pushes INSERT/UPDATE/DELETE records — no polling.
///
/// Wire details (verified against the Realtime protocol):
/// - connect: wss://<host>/realtime/v1/websocket?apikey=<anon>&vsn=1.0.0
/// - join payload carries `access_token` (user JWT) at the top level
/// - heartbeat on topic "phoenix" every 25s
/// - `access_token` event refreshes auth without rejoining
actor SupabaseRealtime {
    struct Subscription: Sendable {
        let id: UUID
        let topic: String
    }

    typealias RecordHandler = @Sendable (RealtimeChange) -> Void

    /// A postgres_changes event: the type plus the new and/or old row.
    struct RealtimeChange: Sendable {
        /// "INSERT", "UPDATE" or "DELETE".
        let type: String
        /// The new row (INSERT/UPDATE).
        let record: [String: AnyJSON]?
        /// The old row (UPDATE/DELETE).
        let oldRecord: [String: AnyJSON]?
    }

    private struct PhoenixMessage<P: Codable>: Codable {
        var topic: String
        var event: String
        var payload: P
        var ref: String?
    }
    private struct JoinPayload: Codable {
        var access_token: String?
        var config: RealtimeConfig
    }
    private struct RealtimeConfig: Codable {
        var postgres_changes: [PostgresChange]
    }
    private struct PostgresChange: Codable {
        var event: String
        var schema: String
        var table: String
        var filter: String?
    }
    private struct Envelope: Decodable {
        var topic: String
        var event: String
        var ref: String?
    }
    private struct ReplyPayload: Decodable {
        var status: String
        var response: ReplyResponse?
        struct ReplyResponse: Decodable { var reason: String? }
    }
    private struct ChangePayload: Codable {
        var data: ChangeData
        struct ChangeData: Codable {
            var record: [String: AnyJSON]?
            var old_record: [String: AnyJSON]?
        }
        var type: String
    }
    private struct EmptyPayload: Codable {}

    private let projectHost: String
    private let anonKey: String
    private let auth: SupabaseAuth

    private var task: URLSessionWebSocketTask?
    private var subscriptions: [String: (filter: PostgresChange, handler: RecordHandler)] = [:]
    private var refCounter = 0
    private var heartbeatTask: Task<Void, Never>?
    private var reconnectDelay: TimeInterval = 1
    private var shouldReconnect = false
    private var connected = false
    /// Last join failure per topic (for diagnostics / future debug UI).
    private var joinErrors: [String: String] = [:]

    init(projectURL: URL, anonKey: String, auth: SupabaseAuth) {
        self.projectHost = projectURL.host ?? ""
        self.anonKey = anonKey
        self.auth = auth
    }

    var isConnected: Bool { connected }

    // MARK: - lifecycle

    func connect() {
        guard SupabaseConfig.isConfigured else { return }
        guard task == nil else { return }
        shouldReconnect = true
        reconnectDelay = 1
        openSocket()
    }

    func disconnect() {
        shouldReconnect = false
        heartbeatTask?.cancel()
        heartbeatTask = nil
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        connected = false
        subscriptions.removeAll()
    }

    /// Subscribe to row changes. `events` is e.g. ["INSERT"] or ["*"].
    /// `filter` is a PostgREST filter, e.g. "event_id=eq.<uuid>".
    @discardableResult
    func subscribe(table: String, events: [String] = ["*"], filter: String? = nil,
                   handler: @escaping RecordHandler) async -> Subscription {
        let topic = "realtime:\(table)"
        let change = PostgresChange(event: events.joined(separator: ","), schema: "public",
                                    table: table, filter: filter)
        subscriptions[topic] = (change, handler)
        if task == nil { connect() } else { await join(topic: topic, change: change) }
        return Subscription(id: UUID(), topic: topic)
    }

    func unsubscribe(_ sub: Subscription) async {
        subscriptions.removeValue(forKey: sub.topic)
        await send(topic: sub.topic, event: "phx_leave", payload: EmptyPayload())
        if subscriptions.isEmpty { disconnect() }
    }

    /// Push a fresh JWT down the socket (call after token refresh).
    func updateToken() async {
        guard let token = try? await auth.accessToken() else { return }
        for topic in subscriptions.keys {
            await send(topic: topic, event: "access_token",
                       payload: ["access_token": token])
        }
    }

    // MARK: - private

    private func nextRef() -> String {
        refCounter += 1
        return "\(refCounter)"
    }

    private func openSocket() {
        var components = URLComponents()
        components.scheme = "wss"
        components.host = projectHost
        components.path = "/realtime/v1/websocket"
        components.queryItems = [
            URLQueryItem(name: "apikey", value: anonKey),
            URLQueryItem(name: "vsn", value: "1.0.0"),
        ]
        guard let url = components.url else { return }
        let task = URLSession.shared.webSocketTask(with: url)
        self.task = task
        task.resume()
        receiveLoop()
        heartbeatTask?.cancel()
        heartbeatTask = Task { [weak self] in
            while let self, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(25))
                await self.send(topic: "phoenix", event: "heartbeat", payload: EmptyPayload())
            }
        }
        // Join any pending subscriptions once connected (fire-and-forget; the
        // join itself carries auth, so no need to wait for a handshake).
        Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: .milliseconds(500))
            for (topic, change) in await self.pendingSubscriptions() {
                await self.join(topic: topic, change: change)
            }
        }
    }

    private func pendingSubscriptions() -> [(topic: String, filter: PostgresChange)] {
        subscriptions.map { ($0.key, $0.value.filter) }
    }

    private func join(topic: String, change: PostgresChange) async {
        let token = try? await auth.accessToken()
        let payload = JoinPayload(access_token: token,
                                  config: RealtimeConfig(postgres_changes: [change]))
        await send(topic: topic, event: "phx_join", payload: payload)
    }

    private func send<P: Codable>(topic: String, event: String, payload: P) async {
        let msg = PhoenixMessage(topic: topic, event: event, payload: payload, ref: nextRef())
        guard let data = try? SupabaseJSON.encoder.encode(msg),
              let text = String(data: data, encoding: .utf8) else { return }
        try? await task?.send(.string(text))
    }

    private func send(topic: String, event: String, payload: [String: String]) async {
        let msg = PhoenixMessage(topic: topic, event: event, payload: payload, ref: nextRef())
        guard let data = try? SupabaseJSON.encoder.encode(msg),
              let text = String(data: data, encoding: .utf8) else { return }
        try? await task?.send(.string(text))
    }

    private func receiveLoop() {
        Task { [weak self] in
            guard let self else { return }
            while let task = await self.currentTask() {
                do {
                    let message = try await task.receive()
                    switch message {
                    case .string(let text):
                        await self.handle(text: text)
                    case .data(let data):
                        if let text = String(data: data, encoding: .utf8) {
                            await self.handle(text: text)
                        }
                    @unknown default:
                        break
                    }
                } catch {
                    await self.handleDisconnect()
                    return
                }
            }
        }
    }

    private func currentTask() -> URLSessionWebSocketTask? { task }

    private func handle(text: String) {
        guard let data = text.data(using: .utf8),
              let env = try? SupabaseJSON.decoder.decode(Envelope.self, from: data) else { return }
        switch env.event {
        case "phx_reply":
            guard let reply = try? SupabaseJSON.decoder.decode(
                    PhoenixMessage<ReplyPayload>.self, from: data) else { break }
            if reply.payload.status == "ok" {
                connected = true
                reconnectDelay = 1
                joinErrors.removeValue(forKey: env.topic)
            } else {
                // Join failed: RLS denial, table not in the realtime
                // publication, or malformed filter. Swallowing this left the
                // app believing it was live while receiving nothing.
                let reason = reply.payload.response?.reason ?? "join rejected"
                joinErrors[env.topic] = reason
                connected = false
                // One rejoin attempt after a delay covers transient failures.
                // A persistent failure (e.g. table not in publication) needs
                // backend attention, not a retry loop.
                if let entry = subscriptions[env.topic] {
                    let topic = env.topic
                    let filter = entry.filter
                    Task { [weak self] in
                        try? await Task.sleep(for: .seconds(5))
                        guard let self else { return }
                        // Only retry if no newer error replaced this one.
                        if await self.joinErrors[topic] == reason {
                            await self.join(topic: topic, change: filter)
                        }
                    }
                }
            }
        case "postgres_changes":
            guard let change = try? SupabaseJSON.decoder.decode(
                    PhoenixMessage<ChangePayload>.self, from: data),
                  let handler = subscriptions[env.topic]?.handler else { return }
            let payload = change.payload
            handler(RealtimeChange(type: payload.type,
                                   record: payload.data.record,
                                   oldRecord: payload.data.old_record))
        case "phx_error", "phx_close":
            Task { await self.handleDisconnect() }
        default:
            break
        }
    }

    private func handleDisconnect() {
        connected = false
        task = nil
        heartbeatTask?.cancel()
        heartbeatTask = nil
        guard shouldReconnect else { return }
        let delay = reconnectDelay
        reconnectDelay = min(reconnectDelay * 2, 30)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard let self, await self.wantsReconnect() else { return }
            await self.reopen()
        }
    }

    private func wantsReconnect() -> Bool { shouldReconnect && task == nil }
    private func reopen() { openSocket() }
}
