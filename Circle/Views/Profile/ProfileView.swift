import SwiftData
import SwiftUI
import PhotosUI
import AuthenticationServices

struct ProfileView: View {
    @EnvironmentObject private var supabase: SupabaseService
    @AppStorage("circle.displayName") private var displayName = "You"
    /// Discover radius in miles (Discover by distance); default 25.
    @AppStorage("circle.discoverRadiusMiles") private var discoverRadiusMiles = 25
    @Query(sort: \CircleGroup.name, order: .forward) private var circles: [CircleGroup]
    @Query private var events: [Event]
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
    @State private var showingLinkWarning = false
    @State private var pendingSignOutAfterLink = false
    @State private var confirmingDelete = false
    @State private var deletingAccount = false
    @State private var deleteError: String?
    @State private var unblockError: String?

    private var myCircles: [CircleGroup] {
        circles.filter { $0.members.contains(where: \.isMe) }
    }

    /// True when this account has anything sign-out would strand: for an
    /// anonymous account the circles/events live only under this user id,
    /// and once the session is cleared there is no way back to it.
    private var hasLocalContent: Bool {
        !myCircles.isEmpty || !events.isEmpty
    }

    /// The sign-out confirmation text depends on whether the account is
    /// recoverable: a linked account comes back with Sign in with Apple;
    /// an anonymous one starts over empty.
    private var signOutConfirmationMessage: String {
        if supabase.isAnonymousUser {
            return "This clears your session and removes all local data. You'll start fresh as a new anonymous user."
        }
        return "Your circles are linked to your Apple ID. Sign back in with Apple any time to get them back."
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
                        signOutTapped()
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

                // Blocked users (Apple Guideline 1.2): people I blocked from
                // a chat message or album photo. Unblocking here makes their
                // messages and photos visible again. Shown only when the
                // list is non-empty so Profile stays clean otherwise.
                if !supabase.blockedUserIds.isEmpty {
                    Section("Blocked Users") {
                        ForEach(Array(supabase.blockedUserIds).sorted { a, b in
                            let nameA = supabase.blockedUserNames[a] ?? ""
                            let nameB = supabase.blockedUserNames[b] ?? ""
                            return nameA.localizedCompare(nameB) == .orderedAscending
                        }, id: \.self) { userId in
                            HStack {
                                Text(supabase.blockedUserNames[userId] ?? "Unknown user")
                                Spacer()
                                Button("Unblock") {
                                    Task {
                                        if await supabase.unblockUser(userId) {
                                            unblockError = nil
                                        } else {
                                            unblockError = "Couldn't unblock. Check your connection and try again."
                                        }
                                    }
                                }
                            }
                        }
                    }
                    if let unblockError {
                        Section {
                            Text(unblockError)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    }
                }

                NotificationsSection()

                Section("Discover") {
                    Picker("Discover radius", selection: $discoverRadiusMiles) {
                        Text("5 mi").tag(5)
                        Text("10 mi").tag(10)
                        Text("25 mi").tag(25)
                        Text("50 mi").tag(50)
                    }
                    .pickerStyle(.segmented)
                    Text("Discover only shows public circles within this distance of you. Circles without a location never appear there.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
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
                Text(signOutConfirmationMessage)
            }
            .sheet(isPresented: $showingLinkWarning, onDismiss: {
                // The link succeeded while the sheet was up: the account
                // is now safe to sign out of, so show the normal
                // confirmation (linked text) instead of re-warning.
                // Dismissing first, then presenting, avoids stacking a
                // sheet and an alert at the same time.
                if pendingSignOutAfterLink {
                    pendingSignOutAfterLink = false
                    confirmingSignOut = true
                }
            }) {
                linkWarningSheet
            }
            .onChange(of: supabase.isAnonymousUser) { _, isAnonymous in
                // Linking from the warning sheet succeeded: close the
                // sheet; its onDismiss routes to the sign-out confirmation.
                if !isAnonymous && showingLinkWarning {
                    pendingSignOutAfterLink = true
                    showingLinkWarning = false
                }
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

    /// Extracts the identity token via the shared helper
    /// (AppleSignInService.extractToken — the one implementation) and
    /// maps the outcome to an (idToken, nonce) pair, surfacing failures
    /// in appleLinkError. `action` is the verb for the failure prefix
    /// ("link" / "restore"). Returns nil when there is nothing to send
    /// (canceled, or an error was shown).
    private func appleIDToken(from result: Result<ASAuthorization, Error>, action: String) -> (idToken: String, nonce: String)? {
        switch AppleSignInService.extractToken(from: result) {
        case .token(let idToken, let nonce, _):
            return (idToken, nonce)
        case .canceled:
            return nil
        case .message(let text):
            appleLinkError = text
            return nil
        case .authorizationFailed(let error):
            appleLinkError = "Couldn't \(action) your Apple ID. \(error.localizedDescription)"
            return nil
        }
    }

    /// Restores a previously Apple-linked session the server rejected.
    private func restoreAppleSession(with result: Result<ASAuthorization, Error>) async {
        linkingApple = true
        appleLinkError = nil
        defer { linkingApple = false }
        do {
            guard let (idToken, nonce) = appleIDToken(from: result, action: "restore") else { return }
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
            guard let (idToken, nonce) = appleIDToken(from: result, action: "link") else { return }
            try await supabase.linkOrRestoreApple(idToken: idToken, nonce: nonce)
        } catch {
            appleLinkError = "Couldn't link your Apple ID. \(error.localizedDescription)"
        }
    }

    /// Sign-out entry point — the ONLY place sign-out can be triggered.
    /// An anonymous account with circles or events would lose them for
    /// good (the old user id is unrecoverable once its tokens are
    /// cleared), so that case stops at a warning sheet offering to link
    /// Apple first. Every other case goes straight to the confirmation
    /// alert: a linked account is restorable, and an empty anonymous
    /// account has nothing to lose.
    private func signOutTapped() {
        if supabase.isAnonymousUser && hasLocalContent {
            showingLinkWarning = true
        } else {
            confirmingSignOut = true
        }
    }

    /// The loss warning for an anonymous account with content. A sheet,
    /// not an alert: it has to host the Sign in with Apple button, and
    /// an alert can only offer plain buttons — the Apple sheet would
    /// have nowhere to present from.
    private var linkWarningSheet: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Spacer()
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 48))
                    .foregroundStyle(.orange)
                Text("Your circles will be lost")
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                Text("Your circles and events only exist on this account. Link your Apple ID first to keep them — if you sign out now, they will be gone for good and cannot be recovered.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                appleButton(restore: false)
                    .padding(.horizontal, 32)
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
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }
                Text("Once your Apple ID is linked, you can sign out safely and sign back in any time to get your circles back.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                Button(role: .destructive) {
                    showingLinkWarning = false
                    Task { await doSignOut() }
                } label: {
                    Text("Sign out anyway")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding()
                }
                .disabled(signingOut || linkingApple)
                .padding(.horizontal, 32)
                Spacer()
            }
            .navigationTitle("Sign out?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showingLinkWarning = false }
                        .disabled(linkingApple)
                }
            }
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

/// Push diagnostics: permission, whether this device's token reached the
/// server, and a button that sends a test push through the whole path.
private struct NotificationsSection: View {
    @EnvironmentObject private var supabase: SupabaseService
    @State private var permission = "Checking…"
    @State private var sending = false
    @State private var result: String?

    var body: some View {
        Section("Notifications") {
            HStack {
                Text("Permission")
                Spacer()
                Text(permission).foregroundStyle(.secondary)
            }
            .task { permission = await PushNotifications.shared.permissionText() }
            HStack(alignment: .top) {
                Text("This device")
                Spacer()
                Text(supabase.pushStatus)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            }
            Button {
                sending = true
                Task {
                    result = await supabase.sendTestPush()
                    sending = false
                }
            } label: {
                HStack {
                    if sending { ProgressView().controlSize(.small) }
                    Text(sending ? "Sending…" : "Send test notification")
                }
            }
            .disabled(sending)
            .alert("Test notification", isPresented: Binding(
                get: { result != nil },
                set: { if !$0 { result = nil } })
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(result ?? "")
            }
        }
    }
}
