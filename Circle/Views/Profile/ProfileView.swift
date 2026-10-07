import SwiftData
import SwiftUI
import PhotosUI

struct ProfileView: View {
    @EnvironmentObject private var supabase: SupabaseService
    @AppStorage("circle.displayName") private var displayName = "You"
    @Query(sort: \CircleGroup.name, order: .forward) private var circles: [CircleGroup]
    @Query private var attendees: [Attendee]

    @State private var editingName = false
    @State private var draftName = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var uploadingAvatar = false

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

                Section("About") {
                    HStack {
                        Text("Version")
                        Spacer()
                        Text("1.0 (1)")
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
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        await supabase.uploadAvatar(data)
                        await supabase.fetchMemberAvatars()
                    }
                    uploadingAvatar = false
                    photoItem = nil
                }
            }
            .alert("Display name", isPresented: $editingName) {
                TextField("Name", text: $draftName)
                Button("Save") {
                    let trimmed = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return }
                    displayName = trimmed
                    Task { await supabase.updateDisplayName(trimmed) }
                }
                Button("Cancel", role: .cancel) {}
            }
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
