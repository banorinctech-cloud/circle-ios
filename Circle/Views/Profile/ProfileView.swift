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
                    if supabase.isAnonymousUser {
                        SignInWithAppleButton(.signIn) { _ in
                            Task { await linkApple() }
                        } _: { _ in }
                            .signInWithAppleButtonStyle(.black)
                            .frame(height: 48)
                            .disabled(linkingApple)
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
        }
    }

    /// Apple sheet -> identity token -> link to the current anonymous user.
    /// Linking (not fresh sign-in) keeps the user's circles and data.
    private func linkApple() async {
        linkingApple = true
        appleLinkError = nil
        defer { linkingApple = false }
        do {
            let (idToken, nonce) = try await AppleSignInService.shared.authorize()
            try await supabase.linkAppleIdentity(idToken: idToken, nonce: nonce)
        } catch is CancellationError {
            // User dismissed the Apple sheet — no error to show.
        } catch {
            appleLinkError = "Couldn't link your Apple ID. \(error.localizedDescription)"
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
