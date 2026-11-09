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

    /// Outcome of extracting Apple's identity token from an
    /// authorization result. The single implementation shared by
    /// ProfileView and OnboardingView — no view carries its own copy.
    enum AppleTokenExtraction {
        /// Ready to send to Supabase. `fullName` is Apple's given +
        /// family name, sent only on first authorization (nil otherwise).
        case token(idToken: String, nonce: String, fullName: String?)
        /// The user dismissed the Apple sheet. Nothing was sent; no error.
        case canceled
        /// A display-ready message (nonce mismatch etc.). Show as-is.
        case message(String)
        /// The authorization itself failed. The caller adds its own
        /// "Couldn't …" wording around the underlying error.
        case authorizationFailed(Error)
    }

    /// Extracts the identity token + raw nonce from an Apple
    /// authorization result, resolving the raw nonce from the token's
    /// own nonce claim (see resolveRawNonce). Returns `.canceled`
    /// silently when the user dismissed the sheet.
    static func extractToken(from result: Result<ASAuthorization, Error>) -> AppleTokenExtraction {
        switch result {
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken,
                  let idToken = String(data: tokenData, encoding: .utf8)
            else { return .message("Couldn't read Apple's identity token. Nothing was sent.") }
            let fullName = [credential.fullName?.givenName, credential.fullName?.familyName]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            switch resolveRawNonce(forIdentityToken: idToken) {
            case .ok(let raw):
                return .token(idToken: idToken, nonce: raw, fullName: fullName.isEmpty ? nil : fullName)
            case .tokenHasNoNonce:
                return .message("Apple's token had no nonce. Nothing was sent.")
            case .unknownNonce(let claim, let pending):
                return .message("Apple signed a nonce this app didn't generate (claim \(claim.prefix(8))…, \(pending) pending). Nothing was sent.")
            case .unreadableToken:
                return .message("Couldn't read Apple's identity token. Nothing was sent.")
            }
        case .failure(let error):
            if let authError = error as? ASAuthorizationError, authError.code == .canceled {
                return .canceled
            }
            return .authorizationFailed(error)
        }
    }
}
