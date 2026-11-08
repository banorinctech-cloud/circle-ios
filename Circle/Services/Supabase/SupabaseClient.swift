import Foundation

/// Thin PostgREST client. Authenticated requests use the session JWT;
/// unauthenticated ones fall back to the anon key (subject to RLS).
final class SupabaseClient: Sendable {
    private let restURL: URL
    private let anonKey: String
    private let auth: SupabaseAuth
    private let session: URLSession

    init(projectURL: URL, anonKey: String, auth: SupabaseAuth, session: URLSession = .shared) {
        self.restURL = projectURL.appendingPathComponent("rest/v1")
        self.anonKey = anonKey
        self.auth = auth
        self.session = session
    }

    // MARK: - CRUD

    /// SELECT. Example: get("chat_messages", query: ["event_id": "eq.\(id)", "order": "sent_at"])
    func get<T: Decodable>(_ table: String, query: [String: String] = [:]) async throws -> [T] {
        var components = URLComponents(url: restURL.appendingPathComponent(table), resolvingAgainstBaseURL: false)!
        components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        let (data, _) = try await send(path: components.url!, method: "GET")
        do {
            return try SupabaseJSON.decoder.decode([T].self, from: data)
        } catch {
            throw SupabaseError.decoding(error)
        }
    }

    /// INSERT one row, returning the created representation.
    func insert<T: Decodable, B: Encodable>(_ table: String, _ body: B) async throws -> T {
        let data = try SupabaseJSON.encoder.encode(body)
        let (resp, _) = try await send(path: restURL.appendingPathComponent(table), method: "POST",
                                       body: data, prefer: "return=representation")
        do {
            let rows = try SupabaseJSON.decoder.decode([T].self, from: resp)
            guard let first = rows.first else { throw SupabaseError.http(status: 200, message: "empty insert response") }
            return first
        } catch let e as SupabaseError {
            throw e
        } catch {
            throw SupabaseError.decoding(error)
        }
    }

    /// UPSERT on the table's primary key (id), merging duplicates.
    func upsert<T: Decodable, B: Encodable>(_ table: String, _ body: B) async throws -> T {
        let data = try SupabaseJSON.encoder.encode(body)
        let (resp, _) = try await send(path: restURL.appendingPathComponent(table), method: "POST",
                                       body: data, prefer: "return=representation,resolution=merge-duplicates")
        do {
            let rows = try SupabaseJSON.decoder.decode([T].self, from: resp)
            guard let first = rows.first else { throw SupabaseError.http(status: 200, message: "empty upsert response") }
            return first
        } catch let e as SupabaseError {
            throw e
        } catch {
            throw SupabaseError.decoding(error)
        }
    }

    /// Calls a Postgres RPC function (POST /rest/v1/rpc/<function>).
    /// Used for SECURITY DEFINER functions such as join_circle, which must
    /// run server-side because RLS blocks the equivalent client reads.
    func rpc<T: Decodable, B: Encodable>(_ function: String, _ body: B) async throws -> T {
        let data = try SupabaseJSON.encoder.encode(body)
        let (resp, _) = try await send(path: restURL.appendingPathComponent("rpc/\(function)"),
                                       method: "POST", body: data, prefer: "return=representation")
        do {
            return try SupabaseJSON.decoder.decode(T.self, from: resp)
        } catch {
            throw SupabaseError.decoding(error)
        }
    }

    /// UPDATE rows matching the query (PostgREST filters, e.g. ["id": "eq.\(id)"]).
    func update<T: Decodable, B: Encodable>(_ table: String, _ body: B, matching query: [String: String]) async throws -> [T] {
        var components = URLComponents(url: restURL.appendingPathComponent(table), resolvingAgainstBaseURL: false)!
        components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        let data = try SupabaseJSON.encoder.encode(body)
        let (resp, _) = try await send(path: components.url!, method: "PATCH",
                                       body: data, prefer: "return=representation")
        do {
            return try SupabaseJSON.decoder.decode([T].self, from: resp)
        } catch {
            throw SupabaseError.decoding(error)
        }
    }

    /// DELETE rows matching the query.
    func delete(_ table: String, matching query: [String: String]) async throws {
        var components = URLComponents(url: restURL.appendingPathComponent(table), resolvingAgainstBaseURL: false)!
        components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        _ = try await send(path: components.url!, method: "DELETE")
    }

    // MARK: - storage

    /// Public URL for a file in a public storage bucket.
    func publicURL(bucket: String, path: String) -> URL {
        SupabaseConfig.projectURL
            .appendingPathComponent("storage/v1/object/public/\(bucket)/\(path)")
    }

    /// Uploads (or overwrites) a file in a storage bucket. Returns the
    /// public URL; the bucket must exist and allow the write via policy.
    @discardableResult
    func uploadFile(bucket: String, path: String, data: Data,
                    contentType: String) async throws -> URL {
        guard SupabaseConfig.isConfigured else { throw SupabaseError.notConfigured }
        let token = try await auth.accessToken()
        let url = SupabaseConfig.projectURL
            .appendingPathComponent("storage/v1/object/\(bucket)/\(path)")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue(contentType, forHTTPHeaderField: "Content-Type")
        req.setValue("true", forHTTPHeaderField: "x-upsert")
        req.httpBody = data
        let (respData, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            let msg = String(data: respData, encoding: .utf8) ?? "upload failed"
            throw SupabaseError.http(
                status: (response as? HTTPURLResponse)?.statusCode ?? 0, message: msg)
        }
        return publicURL(bucket: bucket, path: path)
    }

    // MARK: - transport

    private func send(path url: URL, method: String, body: Data? = nil, prefer: String? = nil) async throws -> (Data, HTTPURLResponse) {
        guard SupabaseConfig.isConfigured else { throw SupabaseError.notConfigured }
        // Token first: signs in anonymously on first use when no session exists.
        let token = try await auth.accessToken()
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue(anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let prefer { req.setValue(prefer, forHTTPHeaderField: "Prefer") }
        req.httpBody = body
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw SupabaseError.http(status: 0, message: "no HTTP response")
        }
        guard (200..<300).contains(http.statusCode) else {
            let msg = String(data: data, encoding: .utf8) ?? "request failed"
            // A 401 MIGHT mean the JWT died, but it can also be transient
            // (clock skew, backend hiccup). Do NOT sign out here: that wipes
            // the Keychain and the next sign-in mints a brand-new userId,
            // orphaning every membership-based pull. Instead surface the error;
            // the next accessToken() call will attempt refresh(), and only an
            // explicit auth rejection there clears the session.
            throw SupabaseError.http(status: http.statusCode, message: msg)
        }
        return (data, http)
    }
}
