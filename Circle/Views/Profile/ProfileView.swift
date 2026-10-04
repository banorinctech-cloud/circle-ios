import SwiftData
import SwiftUI

struct ProfileView: View {
    @AppStorage("circle.displayName") private var displayName = "You"
    @Query(sort: \CircleGroup.name, order: .forward) private var circles: [CircleGroup]
    @Query private var attendees: [Attendee]

    @State private var editingName = false
    @State private var draftName = ""

    private var myCircles: [CircleGroup] {
        circles.filter { $0.members.contains(where: \.isMe) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        AvatarView(name: displayName, colorHex: "#2B6BA3", size: 56)
                        VStack(alignment: .leading) {
                            Text(displayName)
                                .font(.title3.bold())
                            Text("Circle member")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Edit") {
                            draftName = displayName
                            editingName = true
                        }
                        .font(.subheadline.bold())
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
            .alert("Display name", isPresented: $editingName) {
                TextField("Name", text: $draftName)
                Button("Save") {
                    let trimmed = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { displayName = trimmed }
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
}
