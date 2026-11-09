import SwiftUI
import AuthenticationServices

/// First-launch name prompt. There is no anonymous "You" default anymore:
/// every member joins under the name entered here, so circles never fill
/// up with indistinguishable "You" rows.
/// Sign in with Apple lives here too (not just Profile → Account): a
/// returning user restores their original account straight from this
/// screen instead of typing a throwaway name, going anonymous, and
/// hunting for Apple in Profile.
struct OnboardingView: View {
    @EnvironmentObject private var supabase: SupabaseService
    @AppStorage("circle.displayName") private var displayName = ""
    @State private var draft = ""
    @State private var attempted = false
    @State private var signingInWithApple = false
    @State private var appleError: String?
    @State private var appleNeedsName = false

    private var trimmed: String {
        draft.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isReservedName: Bool {
        trimmed.lowercased() == "you"
    }

    private var valid: Bool {
        !trimmed.isEmpty && !isReservedName
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Spacer()
                Image(systemName: "person.crop.circle.badge.checkmark")
                    .font(.system(size: 64))
                    .foregroundStyle(.blue)
                Text("Welcome to Circle")
                    .font(.title.bold())
                Text("What should other members call you? This is the name they'll see in every circle you join.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                TextField("Your name", text: $draft)
                    .textFieldStyle(.roundedBorder)
                    .textContentType(.name)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 32)
                if attempted && !valid {
                    Text(isReservedName
                         ? "Please use your real name — \"You\" is reserved."
                         : "Please enter your name to continue.")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                Button {
                    if valid {
                        displayName = trimmed
                    } else {
                        attempted = true
                    }
                } label: {
                    Text("Continue")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(valid ? Color.accentColor : Color.gray.opacity(0.4))
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .padding(.horizontal, 32)
                HStack(spacing: 12) {
                    Rectangle()
                        .frame(height: 1)
                        .foregroundStyle(.secondary.opacity(0.3))
                    Text("or")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Rectangle()
                        .frame(height: 1)
                        .foregroundStyle(.secondary.opacity(0.3))
                }
                .padding(.horizontal, 32)
                SignInWithAppleButton(
                    .signIn,
                    onRequest: { request in
                        let nonce = AppleSignInService.makeNonce()
                        request.requestedScopes = [.fullName, .email]
                        request.nonce = nonce.hashed
                    },
                    onCompletion: { result in
                        Task { await signInWithApple(with: result) }
                    }
                )
                .signInWithAppleButtonStyle(.black)
                .frame(height: 48)
                .padding(.horizontal, 32)
                .disabled(signingInWithApple)
                if signingInWithApple {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Signing in with Apple…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                if let appleError {
                    Text(appleError)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }
                if appleNeedsName {
                    Text("We couldn't find a name for this Apple ID — type your name above to finish setting up.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }
                Spacer()
            }
            .navigationTitle("Get started")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    /// Signs in with Apple from onboarding via the fresh-grant restore
    /// path (there is no anonymous session to link yet on this screen).
    /// Display-name precedence: the name already typed above → Apple's
    /// fullName → the existing server profile's name (resolved inside
    /// the service, before any profile upsert). Setting displayName
    /// flips CircleApp to MainTabView, whose .task runs start() with
    /// that name. If no name resolves anywhere, the user stays here to
    /// type one — the Apple session is kept, so Continue finishes the
    /// same sign-in instead of starting over. Canceling the Apple sheet
    /// does nothing: no error, still on this screen.
    private func signInWithApple(with result: Result<ASAuthorization, Error>) async {
        signingInWithApple = true
        appleError = nil
        appleNeedsName = false
        defer { signingInWithApple = false }
        switch AppleSignInService.extractToken(from: result) {
        case .token(let idToken, let nonce, let fullName):
            // Typed name wins; Apple's fullName is the fallback.
            let preferred = valid ? trimmed : fullName
            do {
                if let resolved = try await supabase.signInWithAppleFromOnboarding(
                    idToken: idToken, nonce: nonce, preferredName: preferred) {
                    displayName = resolved
                } else {
                    // Signed in, but no name anywhere: stay on onboarding.
                    // If Apple sent a name it would already be in
                    // `preferred`, so there is nothing to pre-fill.
                    appleNeedsName = true
                }
            } catch {
                appleError = "Couldn't sign in with Apple. \(error.localizedDescription)"
            }
        case .canceled:
            return
        case .message(let text):
            appleError = text
        case .authorizationFailed(let error):
            appleError = "Couldn't sign in with Apple. \(error.localizedDescription)"
        }
    }
}
