import AuthenticationServices
import CryptoKit
import Foundation
import UIKit

/// Sign in with Apple via AuthenticationServices.
/// Produces the (idToken, nonce) pair that SupabaseAuth exchanges or links.
@MainActor
final class AppleSignInService: NSObject {
    static let shared = AppleSignInService()

    private var continuation: CheckedContinuation<(idToken: String, nonce: String), Error>?
    private var currentNonce: String?

    /// Starts the Apple ID authorization sheet. Returns the identity token
    /// and the raw nonce that must be sent to Supabase with it.
    func authorize() async throws -> (idToken: String, nonce: String) {
        // Cancel any in-flight request before starting a new one.
        continuation?.resume(throwing: CancellationError())
        continuation = nil

        let nonce = randomNonce()
        currentNonce = nonce
        return try await withCheckedThrowingContinuation { cont in
            self.continuation = cont
            let provider = ASAuthorizationAppleIDProvider()
            let request = provider.createRequest()
            request.requestedScopes = [.fullName, .email]
            request.nonce = sha256(nonce)
            let controller = ASAuthorizationController(authorizationRequests: [request])
            controller.delegate = self
            controller.presentationContextProvider = self
            controller.performRequests()
        }
    }

    private func randomNonce(length: Int = 32) -> String {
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

    private func sha256(_ input: String) -> String {
        let digest = SHA256.hash(data: Data(input.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private func finish(_ result: Result<(idToken: String, nonce: String), Error>) {
        guard let cont = continuation, let nonce = currentNonce else { return }
        continuation = nil
        currentNonce = nil
        switch result {
        case .success(let token):
            cont.resume(returning: (idToken: token, nonce: nonce))
        case .failure(let error):
            cont.resume(throwing: error)
        }
    }
}

extension AppleSignInService: ASAuthorizationControllerDelegate {
    func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithAuthorization authorization: ASAuthorization
    ) {
        guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
              let tokenData = credential.identityToken,
              let token = String(data: tokenData, encoding: .utf8)
        else {
            finish(.failure(SupabaseError.http(status: 0, message: "Apple sign-in returned no identity token")))
            return
        }
        finish(.success(token))
    }

    func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithError error: Error
    ) {
        finish(.failure(error))
    }
}

extension AppleSignInService: ASAuthorizationControllerPresentationContextProviding {
    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        // Key window of the active scene.
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes {
            for window in scene.windows where window.isKeyWindow {
                return window
            }
        }
        return ASPresentationAnchor()
    }
}
