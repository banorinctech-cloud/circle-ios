import SwiftData
import SwiftUI
import PhotosUI
import AuthenticationServices

struct ProfileView: View {
    @EnvironmentObject private var supabase: SupabaseService
    @AppStorage("circle.displayName") private var displayName = "You"
    @Query(sort: \CircleGroup.name, order: .forward) private var circles: [CircleGroup]
    @Query private var attendees: [Attendee]

    @State private var editingName = false
    @State private var draftName = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var uploadingAvatar = false
    @State private var avatarError: String?
    @State private var renameError = false
    @State private var linkingApple = false
    @State private var appleLinkError: String?
    @State private var confirmingSignOut = false
    @State private var signingOut = false
    @State private var confirmingDelete = false
    @State private var deletingAccount = false
    @State private var deleteError: String?

    private var myCircles: [CircleGroup] {
        circles.filter { $0.members.contains(where: \.isMe) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        PhotosPicker(selection: $photoItem, matching: .images) {
                            ZStack(alignment: .bottomTrailing) {
                                AvatarView(name: displayName, colorHex: "#2B6BA3", size: 56,
                                           imageURL: supabase.myAvatarURL)
                                Image(systemName: "camera.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(.blue)
                                    .background(Circle().fill(.white))
                                    .offset(x: 4, y: 4)
                            }
                        }
                        .disabled(uploadingAvatar)
                        .buttonStyle(.plain)
                        VStack(alignment: .leading) {
                            Button {
                                draftName = displayName
                                editingName = true
                            } label: {
                                Text(displayName)
                                    .font(.title3.bold())
                                    .foregroundStyle(.primary)
                            }
                            .buttonStyle(.plain)
                            Text("Circle member")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            if uploadingAvatar {
                                ProgressView()
                                    .controlSize(.small)
                            }
                        }
                        Spacer()
                    }
                    .padding(.vertical, 4)
                }

                Section("Stats") {
                    HStack {
                        StatCell(value: "\(myCircles.count)", label: "Circles")
                        Divider()
                        StatCell(value: "\(circles.count)", label: "Total circles")
                        Divider()
                        StatCell(value: "\(attendees.filter { $0.guestName == displayName }.count)", label: "Check-ins")
                    }
                    .padding(.vertical, 4)
                }

                Section("My Circles") {
                    if myCircles.isEmpty {
                        Text("You're not in any circles yet.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(myCircles) { circle in
                            HStack {
                                Circle()
                                    .fill(Color(hex: circle.colorHex))
                                    .frame(width: 32, height: 32)
                                Text(circle.name)
                                Spacer()
                                Text("\(circle.members.count)")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section("Account") {
                    if supabase.sessionExpired {
                        // Previously Apple-linked session was rejected: the
                        // same button restores the original account.
                        appleButton(restore: true)
                        if let appleLinkError {
                            Text(appleLinkError)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                        Text("Your session expired. Sign in with Apple again to restore your account — nothing is lost.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if supabase.isAnonymousUser {
                        appleButton(restore: false)
                        if linkingApple {
                            HStack {
                                ProgressView().controlSize(.small)
                                Text("Linking your Apple ID…")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        if let appleLinkError {
                            Text(appleLinkError)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                        Text("Link your Apple ID to keep your circles if you switch devices or reinstall.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        HStack {
                            Image(systemName: "apple.logo")
                            Text("Signed in with Apple")
                            Spacer()
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        }
                    }
                    Button(role: .destructive) {
                        confirmingSignOut = true
                    } label: {
                        HStack {
                            Spacer()
                            if signingOut {
                                ProgressView().controlSize(.small)
                            }
                            Text(signingOut ? "Signing out…" : "Sign Out")
                            Spacer()
                        }
                    }
                    .disabled(signingOut)
                    Button(role: .destructive) {
                        confirmingDelete = true
                    } label: {
                        HStack {
                            Spacer()
                            if deletingAccount {
                                ProgressView().controlSize(.small)
                            }
                            Text(deletingAccount ? "Deleting…" : "Delete Account")
                            Spacer()
                        }
                    }
                    .disabled(deletingAccount || signingOut)
                    if let deleteError {
                        Text(deleteError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                Section("About") {
                    HStack {
                        Text("Version")
                        Spacer()
                        Text(Bundle.main.versionString)
                            .foregroundStyle(.secondary)
                    }
                    Text("Circle — your people, your events.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack {
                        Spacer()
                        Text("Powered by Banorinc")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.top, 8)
                }
            }
            .navigationTitle("Profile")
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                uploadingAvatar = true
                avatarError = nil
                Task {
                    defer {
                        uploadingAvatar = false
                        photoItem = nil
                    }
                    guard let data = try? await item.loadTransferable(type: Data.self) else {
                        avatarError = "Couldn't read that photo. Try a different one."
                        return
                    }
                    // uploadAvatar throws a descriptive error — surface it directly
                    // so we can see exactly which step fails.
                    do {
                        _ = try await supabase.uploadAvatar(data)
                        await supabase.fetchMemberAvatars()
                    } catch {
                        avatarError = "Upload failed: \(error)"
                    }
                }
            }
            .alert("Photo upload failed", isPresented: .constant(avatarError != nil)) {
                Button("OK") { avatarError = nil }
            } message: {
                Text(avatarError ?? "")
            }
            .alert("Display name", isPresented: $editingName) {
                TextField("Name", text: $draftName)
                Button("Save") {
                    let trimmed = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return }
                    let previous = displayName
                    displayName = trimmed
                    Task {
                        // If the server update fails, the rename only sticks
                        // locally and check-ins/RSVPs detach on other devices.
                        if await !supabase.updateDisplayName(trimmed) {
                            displayName = previous
                            renameError = true
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Couldn't save your name", isPresented: $renameError) {
                Button("OK") {}
            } message: {
                Text("Check your connection and try again.")
            }
            .alert("Sign out?", isPresented: $confirmingSignOut) {
                Button("Cancel", role: .cancel) {}
                Button("Sign Out", role: .destructive) {
                    Task { await doSignOut() }
                }
            } message: {
                Text("This clears your session and removes all local data. You'll start fresh as a new anonymous user.")
            }
            .alert("Delete your account?", isPresented: $confirmingDelete) {
                Button("Cancel", role: .cancel) {}
                Button("Delete", role: .destructive) {
                    Task { await doDeleteAccount() }
                }
            } message: {
                Text("This permanently deletes your account and removes you from your circles. This can't be undone.")
            }
        }
    }

    /// The Apple button in both modes: `restore=false` links Apple to the
    /// current anonymous account; `restore=true` re-establishes a
    /// previously linked session that the server rejected.
    @ViewBuilder
    private func appleButton(restore: Bool) -> some View {
        SignInWithAppleButton(
            .signIn,
            onRequest: { request in
                let nonce = AppleSignInService.makeNonce()
                request.requestedScopes = [.fullName, .email]
                request.nonce = nonce.hashed
            },
            onCompletion: { result in
                Task {
                    if restore {
                        await restoreAppleSession(with: result)
                    } else {
                        await linkApple(with: result)
                    }
                }
            }
        )
        .signInWithAppleButtonStyle(.black)
        .frame(height: 48)
        .disabled(linkingApple)
    }

    /// Extracts the identity token from an Apple authorization result.
    /// The raw nonce is resolved from the token's own nonce claim, so the
    /// value sent to Supabase is by construction the preimage of what
    /// Apple signed — no @State carry across the Apple sheet.
    /// Returns nil (silently) when the user dismissed the sheet.
    private func appleIDToken(from result: Result<ASAuthorization, Error>) -> (idToken: String, nonce: String)? {
        switch result {
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken,
                  let idToken = String(data: tokenData, encoding: .utf8)
            else { return nil }
            switch AppleSignInService.resolveRawNonce(forIdentityToken: idToken) {
            case .ok(let raw):
                return (idToken, raw)
            case .tokenHasNoNonce:
                appleLinkError = "Apple's token had no nonce. Nothing was sent."
            case .unknownNonce(let claim, let pending):
                appleLinkError = "Apple signed a nonce this app didn't generate (claim \(claim.prefix(8))…, \(pending) pending). Nothing was sent."
            case .unreadableToken:
                appleLinkError = "Couldn't read Apple's identity token. Nothing was sent."
            }
            return nil
        case .failure(let error):
            if let authError = error as? ASAuthorizationError, authError.code == .canceled {
                return nil
            }
            appleLinkError = "Couldn't link your Apple ID. \(error.localizedDescription)"
            return nil
        }
    }

    /// Restores a previously Apple-linked session the server rejected.
    private func restoreAppleSession(with result: Result<ASAuthorization, Error>) async {
        linkingApple = true
        appleLinkError = nil
        defer { linkingApple = false }
        do {
            guard let (idToken, nonce) = appleIDToken(from: result) else { return }
            try await supabase.restoreAppleSession(idToken: idToken, nonce: nonce)
        } catch {
            appleLinkError = "Couldn't restore your session. \(error.localizedDescription)"
        }
    }

    private func linkApple(with result: Result<ASAuthorization, Error>) async {
        linkingApple = true
        appleLinkError = nil
        defer { linkingApple = false }
        do {
            guard let (idToken, nonce) = appleIDToken(from: result) else { return }
            try await supabase.linkOrRestoreApple(idToken: idToken, nonce: nonce)
        } catch {
            appleLinkError = "Couldn't link your Apple ID. \(error.localizedDescription)"
        }
    }

    /// Full sign-out: new anonymous identity, local data wiped.
    private func doSignOut() async {
        signingOut = true
        defer { signingOut = false }
        await supabase.signOut()
    }

    /// Permanently deletes the account (App Store Guideline 5.1.1): the
    /// relay verifies the caller's JWT and deletes the auth user plus
    /// identity rows server-side, then the app wipes local data and starts
    /// over as a fresh anonymous user.
    private func doDeleteAccount() async {
        deletingAccount = true
        deleteError = nil
        defer { deletingAccount = false }
        do {
            try await supabase.deleteAccount()
        } catch {
            deleteError = "Couldn't delete your account. \(error.localizedDescription)"
        }
    }
}

private struct StatCell: View {
    let value: String
    let label: String

    var body: some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.title2.bold())
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

#Preview {
    ProfileView()
        .modelContainer(PreviewHelper.container())
        .environmentObject(SupabaseService.shared)
}

private extension Bundle {
    var versionString: String {
        let v = infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let b = infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(v) (\(b))"
    }
}
