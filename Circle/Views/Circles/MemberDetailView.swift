import SwiftData
import SwiftUI

/// Limited profile + shared history for a circle member.
/// Attendees see limited profiles until the person joins their circle —
/// v1 shows the essentials plus mutual events.
struct MemberDetailView: View {
    let member: CircleMember
    let circle: CircleGroup

    @EnvironmentObject private var supabase: SupabaseService
    @State private var savingRole = false
    @State private var showingTransferConfirm = false

    /// Am I this circle's owner? (Nil ownerId = created on this device.)
    private var isOwnerViewing: Bool {
        let myUserId = circle.members.first(where: { $0.isMe })?.userId
        guard let ownerId = circle.ownerId else { return true }
        guard let myUserId else { return false }
        return ownerId == myUserId
    }

    /// Only the owner can change roles, never on themselves or the owner row.
    private var canManageRole: Bool {
        isOwnerViewing && !member.isMe && member.role != "owner"
    }

    /// Ownership can only transfer to a linked (real) member.
    private var canTransferTo: Bool {
        isOwnerViewing && !member.isMe && member.role != "owner" && member.userId != nil
    }

    @Query private var allRSVPs: [RSVP]
    @Query private var allAttendees: [Attendee]

    /// Events this member RSVP'd going to or checked into.
    private var sharedEvents: [(title: String, date: Date)] {
        var seen = Set<UUID>()
        var result: [(String, Date)] = []
        for rsvp in allRSVPs where rsvp.guestName == member.name && rsvp.status == .going {
            if let event = rsvp.event, seen.insert(event.id).inserted {
                result.append((event.title, event.startsAt))
            }
        }
        for attendee in allAttendees where attendee.guestName == member.name {
            if let event = attendee.event, seen.insert(event.id).inserted {
                result.append((event.title, event.startsAt))
            }
        }
        return result.sorted { $0.1 > $1.1 }
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    AvatarView(name: member.name, colorHex: circle.colorHex, size: 56,
                               imageURL: member.avatarURL.flatMap(URL.init(string:)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(member.name)
                            .font(.title3.bold())
                        if member.isMe {
                            Text("This is you")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        if !member.handle.isEmpty {
                            Text(member.handle)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Text("Member of \(circle.name)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if member.role == "owner" {
                            Text("Owner")
                                .font(.caption.bold())
                                .foregroundStyle(.orange)
                        } else if member.role == "admin" {
                            Text("Admin")
                                .font(.caption.bold())
                                .foregroundStyle(.orange)
                        }
                        if !member.addedByName.isEmpty {
                            Text("Added by \(member.addedByName)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.vertical, 4)
            }

            Section("Shared history") {
                if sharedEvents.isEmpty {
                    Text("No shared events yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(sharedEvents, id: \.title) { item in
                        HStack {
                            Text(item.title)
                            Spacer()
                            Text(item.date, style: .date)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            if canManageRole {
                Section("Administration") {
                    Button {
                        savingRole = true
                        let newRole = member.role == "admin" ? "member" : "admin"
                        Task {
                            await supabase.setMemberRole(newRole, for: member, in: circle)
                            savingRole = false
                        }
                    } label: {
                        Text(member.role == "admin" ? "Remove admin" : "Make admin")
                    }
                    .disabled(savingRole)
                    Text("Admins can invite people and remove members in private circles. Only you can manage admins.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if canTransferTo {
                Section("Ownership") {
                    Button("Transfer ownership to \(member.name)") {
                        showingTransferConfirm = true
                    }
                    Text("They become the owner; you step down to admin.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .confirmationDialog(
            "Transfer ownership?",
            isPresented: $showingTransferConfirm,
            titleVisibility: .visible
        ) {
            Button("Transfer to \(member.name)") {
                Task { await supabase.transferOwnership(to: member, in: circle) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(member.name) will become the owner of \(circle.name). You will become an admin.")
        }
        .navigationTitle(member.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
