import Foundation
import Security

/// Tiny Keychain wrapper for the Supabase session (tokens must not live in UserDefaults).
enum KeychainStore {
    static func save(_ data: Data, service: String, account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData as String] = data
        // AfterFirstUnlock: a launch while the phone is locked (e.g. by the
        // geofence) must still be able to read the session. The default
        // "when unlocked" would make the Keychain look empty and mint a
        // brand-new anonymous identity, orphaning the account.
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    /// Returns the data plus the Keychain status, so callers can tell
    /// "no saved session" (errSecItemNotFound) from "Keychain unavailable"
    /// (e.g. locked) — the latter must NOT be treated as "no session".
    static func load(service: String, account: String) -> (data: Data?, status: OSStatus) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        return (status == errSecSuccess ? result as? Data : nil, status)
    }

    static func delete(service: String, account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}

/// Owns the Supabase Auth session: anonymous sign-in for v1
/// (Apple Sign-In slots into `signInWithApple(idToken:)` later),
/// proactive refresh, Keychain persistence.
actor SupabaseAuth {
    struct Session: Codable, Sendable {
        var accessToken: String
        var refreshToken: String
        var userId: UUID
        var expiresAt: Date
        var isAnonymous: Bool

        /// True when the token expires within 2 minutes — refresh before use.
        func needsRefresh(now: Date = Date()) -> Bool {
            expiresAt.timeIntervalSince(now) < 120
        }
    }

    private struct TokenResponse: Decodable {
        var access_token: String
        var refresh_token: String
        var expires_in: Double
        var user: AuthUser
        struct AuthUser: Decodable {
            var id: UUID
            var is_anonymous: Bool?
        }
    }

    private struct ErrorBody: Decodable {
        var error: String?
        var error_code: String?
        var error_description: String?
        var msg: String?
        var message: String?
    }

    private let baseURL: URL
    private let anonKey: String
    private let keychainService = "com.banorinc.circle.supabase"
    private let keychainAccount = "session"
    private(set) var session: Session?
    /// True when the Keychain could not be read at init (e.g. phone
    /// locked). While set, a missing session must NOT be treated as
    /// "no account" — minting a fresh anonymous identity here would
    /// orphan the real one.
    private var keychainUnreadable = false

    init(baseURL: URL, anonKey: String) {
        self.baseURL = baseURL
        self.anonKey = anonKey
        let loaded = KeychainStore.load(service: keychainService, account: keychainAccount)
        if let data = loaded.data,
           let saved = try? SupabaseJSON.decoder.decode(Session.self, from: data) {
            self.session = saved
        } else if loaded.status != errSecSuccess && loaded.status != errSecItemNotFound {
            self.keychainUnreadable = true
        }
    }

    var isSignedIn: Bool { session != nil }
    var userId: UUID? { session?.userId }
    var isAnonymous: Bool { session?.isAnonymous ?? true }

    /// A valid access token, signing in anonymously or refreshing first if needed.
    ///
    /// Identity safety: a stored session is NEVER replaced by a fresh
    /// anonymous identity on a transport failure (timeout, 5xx, offline).
    /// Minting a new userId on a network blip would orphan the account —
    /// catastrophic for an Apple-linked user. Only an explicit server
    /// rejection (400/401/403) retires the session, and even then an
    /// Apple-linked session surfaces `.sessionExpired` instead of silently
    /// becoming someone else.
    ///
    /// Concurrent callers share one in-flight resolution (see `inFlight`):
    /// Supabase rotates refresh tokens, so racing refreshes would make a
    /// loser get a 400 "already used", which the code would otherwise
    /// read as a dead session.
    private var inFlight: Task<String, Error>?

    func accessToken() async throws -> String {
        guard SupabaseConfig.isConfigured else { throw SupabaseError.notConfigured }
        if let s = session, !s.needsRefresh() { return s.accessToken }
        if let inFlight { return try await inFlight.value }
        let task = Task { try await self.resolveToken() }
        inFlight = task
        defer { inFlight = nil }
        return try await task.value
    }

    /// The token-resolution body: refresh, re-sign-in, or surface expiry.
    /// Renamed out of accessToken() so concurrent callers can share it.
    private func resolveToken() async throws -> String {
        if let s = session {
            do {
                try await refresh()
            } catch {
                if isAuthRejection(error) {
                    let wasLinked = !s.isAnonymous
                    clearSession()
                    if wasLinked { throw SupabaseError.sessionExpired }
                    try await signInAnonymously()
                } else if let still = session {
                    // Transport failure: keep the existing identity. The
                    // stale token usually still works; the next call retries
                    // the refresh.
                    return still.accessToken
                } else {
                    throw error
                }
            }
        } else {
            if keychainUnreadable {
                // The Keychain couldn't be read at init (phone locked).
                // Retry now instead of minting a fresh identity.
                let again = KeychainStore.load(service: keychainService, account: keychainAccount)
                if let data = again.data,
                   let saved = try? SupabaseJSON.decoder.decode(Session.self, from: data) {
                    session = saved
                    keychainUnreadable = false
                    return try await resolveToken()
                }
                if again.status != errSecItemNotFound {
                    throw SupabaseError.http(status: 0, message: "Keychain unavailable")
                }
                keychainUnreadable = false
            }
            try await signInAnonymously()
        }
        guard let s = session else { throw SupabaseError.http(status: 0, message: "Sign-in produced no session") }
        return s.accessToken
    }

    /// Forces the next accessToken() call to refresh / re-sign-in. Call
    /// this when a request comes back 401 even though the token hasn't
    /// expired (deleted user, revoked session).
    func invalidateAccessToken() {
        guard var s = session else { return }
        s.expiresAt = .distantPast
        session = s
    }

    /// v1 identity: one anonymous user per device. Upgradable to a real
    /// account later via Supabase's link-identity flow.
    func signInAnonymously() async throws {
        // POST /auth/v1/signup with no email/phone dispatches to SignupAnonymously.
        let grant: TokenResponse = try await authPost(path: "signup", body: Data("{}".utf8))
        store(grant, isAnonymous: grant.user.is_anonymous ?? true)
    }

    /// Sign in with Apple: exchanges the Apple identity token for a Supabase
    /// session. The nonce must match the one sent to Apple during auth.
    func signInWithApple(idToken: String, nonce: String) async throws {
        struct Body: Encodable {
            var provider: String
            var id_token: String
            var nonce: String
        }
        let body = try SupabaseJSON.encoder.encode(
            Body(provider: "apple", id_token: idToken, nonce: nonce))
        let grant: TokenResponse = try await authPost(
            path: "token", query: ["grant_type": "id_token"], body: body)
        store(grant, isAnonymous: false)
    }

    /// Links an Apple identity to the current (anonymous) user so their
    /// circles, events, and photos carry over instead of starting fresh.
    /// Returns true if the Apple identity is now linked.
    ///
    /// Uses Supabase's documented native ID-token linking
    /// (POST /token?grant_type=id_token with link_identity: true and the
    /// current JWT) — the previous hand-built POST /user/identities call
    /// is not a documented route. Requires "Enable Manual Linking" in the
    /// Supabase dashboard; without it the server rejects with 422
    /// manual_linking_disabled.
    func linkAppleIdentity(idToken: String, nonce: String) async throws -> Bool {
        guard let token = session?.accessToken else { return false }
        struct Body: Encodable {
            var provider: String
            var id_token: String
            var nonce: String
            var link_identity: Bool
        }
        let body = try SupabaseJSON.encoder.encode(
            Body(provider: "apple", id_token: idToken, nonce: nonce, link_identity: true))
        let grant: TokenResponse = try await authPost(
            path: "token", query: ["grant_type": "id_token"], body: body, bearer: token)
        // Same user id, now with the Apple identity. Store the returned
        // session so isAnonymous flips to false immediately and the
        // Keychain copy is current.
        store(grant, isAnonymous: grant.user.is_anonymous ?? false)
        return true
    }

    func refresh() async throws {
        struct Body: Encodable { var refresh_token: String }
        let body = try SupabaseJSON.encoder.encode(Body(refresh_token: session?.refreshToken ?? ""))
        do {
            let grant: TokenResponse = try await authPost(
                path: "token", query: ["grant_type": "refresh_token"], body: body)
            store(grant, isAnonymous: grant.user.is_anonymous ?? session?.isAnonymous ?? false)
        } catch {
            // Only drop the session when the backend explicitly rejects the
            // refresh token (invalid/expired/revoked). Transport failures
            // (timeout, no connection, 5xx) must NOT destroy identity — a
            // network blip would otherwise orphan the device: the next call
            // signs in as a brand-new userId and every membership-based pull
            // comes back empty. The existing session is kept so the next
            // call retries the refresh instead.
            if isAuthRejection(error) {
                clearSession()
            }
            throw error
        }
    }

    /// True when the error means the credential itself was rejected,
    /// as opposed to a transport failure. 400 from the token endpoint
    /// is invalid_grant (bad/expired refresh token); 401/403 are explicit
    /// rejections. Everything else (timeouts, 5xx, decode errors) is
    /// ambiguous and must not destroy the session.
    private func isAuthRejection(_ error: Error) -> Bool {
        guard let se = error as? SupabaseError else { return false }
        switch se {
        case .http(let status, _):
            return status == 400 || status == 401 || status == 403
        case .decoding, .notConfigured:
            return false
        case .sessionExpired:
            // The server explicitly rejected the stored session (e.g. an
            // Apple-linked session whose refresh was refused). It must be
            // retired so the caller can surface the expired-session restore
            // path instead of retrying a dead credential forever.
            return true
        }
    }

    func signOut() async {
        if let token = session?.accessToken {
            var req = URLRequest(url: baseURL.appendingPathComponent("logout"))
            req.httpMethod = "POST"
            req.setValue(anonKey, forHTTPHeaderField: "apikey")
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            _ = try? await URLSession.shared.data(for: req)
        }
        clearSession()
    }

    // MARK: - private

    private func store(_ grant: TokenResponse, isAnonymous: Bool) {
        let s = Session(
            accessToken: grant.access_token,
            refreshToken: grant.refresh_token,
            userId: grant.user.id,
            expiresAt: Date().addingTimeInterval(grant.expires_in),
            isAnonymous: isAnonymous
        )
        session = s
        if let data = try? SupabaseJSON.encoder.encode(s) {
            KeychainStore.save(data, service: keychainService, account: keychainAccount)
        }
    }

    private func clearSession() {
        session = nil
        KeychainStore.delete(service: keychainService, account: keychainAccount)
    }

    /// Builds an auth URL with query items via URLComponents.
    /// Never pass a query string inside `path`: appendingPathComponent
    /// percent-encodes "?" (token%3Fgrant_type=...), which 404s — that
    /// silently broke refresh and Apple sign-in.
    private func authURL(_ path: String, query: [String: String] = [:]) -> URL {
        let url = baseURL.appendingPathComponent(path)
        guard !query.isEmpty,
              var c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        c.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        return c.url ?? url
    }

    private func authPost<T: Decodable>(path: String, query: [String: String] = [:],
                                        body: Data, bearer: String? = nil) async throws -> T {
        var req = URLRequest(url: authURL(path, query: query))
        req.httpMethod = "POST"
        req.setValue(anonKey, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let bearer { req.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization") }
        req.httpBody = body
        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let err = try? SupabaseJSON.decoder.decode(ErrorBody.self, from: data)
            let text = err?.msg ?? err?.message ?? err?.error_description ?? err?.error ?? "auth failed"
            let message = [err?.error_code ?? err?.error, text]
                .compactMap { $0 }
                .reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
                .joined(separator: ": ")
            throw SupabaseError.http(status: status, message: message)
        }
        do {
            return try SupabaseJSON.decoder.decode(T.self, from: data)
        } catch {
            throw SupabaseError.decoding(error)
        }
    }
}
