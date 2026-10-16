import Foundation

/// Project credentials. Fill these in after creating the Supabase project.
/// The anon key is client-safe by design (it ships inside the app binary);
/// all access is still gated by Row Level Security.
enum SupabaseConfig {
    static let projectURL = URL(string: "https://bumtgdeakdtmudbelask.supabase.co")!
    static let anonKey = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImJ1bXRnZGVha2R0bXVkYmVsYXNrIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTEyMTU3ODQsImV4cCI6MjEwNjc5MTc4NH0.Z7nu3Ti-rfmTzso5mWI01DUKwCBynFTH2kth1LoiZis"

    static var isConfigured: Bool {
        !anonKey.hasPrefix("YOUR_") && !projectURL.absoluteString.contains("YOUR_PROJECT")
    }
}

/// Push relay (Railway). Also hosts the account-deletion endpoint — the
/// service_role key lives server-side, never in the app.
enum RelayConfig {
    static let baseURL = URL(string: "https://circle-ios-production.up.railway.app")!
}

/// Shared JSON coding that tolerates Supabase's ISO8601 variants
/// (with and without fractional seconds).
enum SupabaseJSON {
    private static let withFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let withoutFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let s = try decoder.singleValueContainer().decode(String.self)
            if let date = withFractional.date(from: s) ?? withoutFractional.date(from: s) {
                return date
            }
            throw DecodingError.dataCorrupted(
                DecodingError.Context(codingPath: decoder.codingPath,
                                      debugDescription: "Unparseable date: \(s)"))
        }
        return d
    }()

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .custom { date, encoder in
            var c = encoder.singleValueContainer()
            try c.encode(withFractional.string(from: date))
        }
        return e
    }()
}

/// Minimal type-erased JSON value for decoding dynamic payloads
/// (e.g. realtime change records).
enum AnyJSON: Codable, Equatable, Sendable {
    case string(String), number(Double), bool(Bool), null
    case array([AnyJSON]), object([String: AnyJSON])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null; return }
        if let v = try? c.decode(Bool.self) { self = .bool(v); return }
        if let v = try? c.decode(Double.self) { self = .number(v); return }
        if let v = try? c.decode(String.self) { self = .string(v); return }
        if let v = try? c.decode([AnyJSON].self) { self = .array(v); return }
        if let v = try? c.decode([String: AnyJSON].self) { self = .object(v); return }
        throw DecodingError.dataCorruptedError(in: c, debugDescription: "Unknown JSON value")
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .bool(let v): try c.encode(v)
        case .null: try c.encodeNil()
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }

    var stringValue: String? { if case .string(let v) = self { return v }; return nil }
    var uuidValue: UUID? { stringValue.flatMap(UUID.init(uuidString:)) }
    var dateValue: Date? {
        guard let s = stringValue else { return nil }
        return SupabaseJSON.decoder.dateDecodingStrategyDate(from: s)
    }
    var objectValue: [String: AnyJSON]? { if case .object(let v) = self { return v }; return nil }
    var doubleValue: Double? { if case .number(let v) = self { return v }; return nil }
    var boolValue: Bool? { if case .bool(let v) = self { return v }; return nil }
    var intValue: Int? { doubleValue.map(Int.init) }
}

extension JSONDecoder {
    func dateDecodingStrategyDate(from s: String) -> Date? {
        let f1 = ISO8601DateFormatter(); f1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let f2 = ISO8601DateFormatter(); f2.formatOptions = [.withInternetDateTime]
        return f1.date(from: s) ?? f2.date(from: s)
    }
}

enum SupabaseError: Error, LocalizedError {
    case notConfigured
    case http(status: Int, message: String)
    case decoding(Error)
    /// The stored session was rejected by the server (e.g. revoked) and the
    /// user must sign in again. Never auto-mint a fresh anonymous identity
    /// here — that would orphan an Apple-linked account.
    case sessionExpired

    var errorDescription: String? {
        switch self {
        case .notConfigured: return "Supabase is not configured yet."
        case .http(let status, let message): return "Supabase HTTP \(status): \(message)"
        case .decoding(let e): return "Supabase decode error: \(e.localizedDescription)"
        case .sessionExpired: return "Your session expired. Please sign in again."
        }
    }
}
