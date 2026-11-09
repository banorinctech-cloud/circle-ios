import AuthenticationServices
import CryptoKit
import Foundation

/// Helpers for Sign in with Apple.
/// Apple gets the SHA-256 hex of the nonce in the request; Supabase gets the
/// RAW nonce with the identity token. To make the pair impossible to desync,
/// the raw nonce is looked up from the identity token's own `nonce` claim.
enum AppleSignInService {
    enum NonceResolution {
        case ok(raw: String)
        case tokenHasNoNonce
        case unknownNonce(claim: String, pending: Int)
        case unreadableToken
    }

    private final class PendingNonces: @unchecked Sendable {
        private let lock = NSLock()
        private var rawByHash: [String: String] = [:]
        func put(hash: String, raw: String) {
            lock.lock(); defer { lock.unlock() }
            if rawByHash.count >= 16 { rawByHash.removeAll() }
            rawByHash[hash] = raw
        }
        func raw(forHash hash: String) -> String? {
            lock.lock(); defer { lock.unlock() }
            return rawByHash[hash] ?? rawByHash[hash.lowercased()]
        }
        var count: Int { lock.lock(); defer { lock.unlock() }; return rawByHash.count }
    }
    private static let pending = PendingNonces()

    static func makeNonce() -> (raw: String, hashed: String) {
        let raw = randomNonce()
        let hashed = sha256(raw)
        pending.put(hash: hashed, raw: raw)
        return (raw, hashed)
    }

    /// Reads the `nonce` claim from Apple's identity token and returns the raw
    /// nonce whose SHA-256 hex equals it (the exact check GoTrue performs).
    static func resolveRawNonce(forIdentityToken jwt: String) -> NonceResolution {
        guard let claims = jwtClaims(jwt) else { return .unreadableToken }
        guard let claim = claims["nonce"] as? String, !claim.isEmpty else { return .tokenHasNoNonce }
        if let raw = pending.raw(forHash: claim) { return .ok(raw: raw) }
        return .unknownNonce(claim: claim, pending: pending.count)
    }

    private static func jwtClaims(_ jwt: String) -> [String: Any]? {
        let parts = jwt.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var b64 = String(parts[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while b64.count % 4 != 0 { b64.append("=") }
        guard let data = Data(base64Encoded: b64),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return obj
    }

    private static func randomNonce(length: Int = 32) -> String {
        let chars = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-._")
        var result = ""

        var remaining = length
        while remaining > 0 {
            var randoms = [UInt8](repeating: 0, count: 16)
            _ = SecRandomCopyBytes(kSecRandomDefault, randoms.count, &randoms)
            for r in randoms where remaining > 0 {
                if r < chars.count {
                    result.append(chars[Int(r)])
                    remaining -= 1
                }
            }
        }
        return result
    }

    private static func sha256(_ input: String) -> String {
        let digest = SHA256.hash(data: Data(input.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
