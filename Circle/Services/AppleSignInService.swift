import AuthenticationServices
import CryptoKit
import Foundation

/// Helpers for Sign in with Apple.
/// The button in ProfileView drives the authorization sheet; this supplies
/// the (raw, sha256-hashed) nonce pair. Send the raw nonce to Supabase with
/// the identity token; Apple gets the hashed one in the request.
enum AppleSignInService {
    static func makeNonce() -> (raw: String, hashed: String) {
        let raw = randomNonce()
        return (raw, sha256(raw))
    }

    private static func randomNonce(length: Int = 32) -> String {
        let chars = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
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
