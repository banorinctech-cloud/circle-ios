import SwiftData
import SwiftUI

struct CircleDetailView: View {
    let circle: CircleGroup
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var showingEdit = false
    @State private var showingDeleteConfirm = false

    @Query private var invites: [EventInvite]

    init(circle: CircleGroup) {
        self.circle = circle
        let circleID = circle.id
        _invites = Query(
            filter: #Predicate<EventInvite> { $0.circleGroup?.id == circleID },
            sort: \EventInvite.invitedAt,
            order: .reverse
        )
    }

    private var sortedMembers: [CircleMember] {
        circle.members.sorted { $0.name < $1.name }
    }

    /// Events that invited this circle, newest first.
    private var circleEvents: [Event] {
        invites.compactMap { $0.event }.sorted { $0.startsAt > $1.startsAt }
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    Circle()
                        .fill(Color(hex: circle.colorHex))
                        .frame(width: 56, height: 56)
                        .overlay {
                            Text(String(circle.name.prefix(1)).uppercased())
                                .font(.title2.bold())
                                .foregroundStyle(.white)
                        }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(circle.name)
                            .font(.title3.bold())
                        if !circle.detail.isEmpty {
                            Text(circle.detail)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Text("\(circle.members.count) members")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }

            Section("Members") {
                ForEach(sortedMembers) { member in
                    NavigationLink(value: member) {
                        HStack {
                            AvatarView(name: member.name, colorHex: circle.colorHex, size: 36)
                            VStack(alignment: .leading) {
                                Text(member.name)
                                if !member.handle.isEmpty {
                                    Text(member.handle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if member.isMe {
                                Text("You")
                                    .font(.caption.bold())
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.accentColor.opacity(0.15))
                                    .clipShape(Capsule())
                            }
                        }
                    }
                }
                .onDelete(perform: deleteMembers)
            }

            Section("Events") {
                if circleEvents.isEmpty {
                    Text("No events yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(circleEvents) { event in
                        NavigationLink(value: event) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(event.title)
                                Text(event.startsAt, style: .date)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .navigationDestination(for: Event.self) { event in
            EventDetailView(event: event)
        }
        .navigationTitle(circle.name)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: CircleMember.self) { member in
            MemberDetailView(member: member, circle: circle)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("Edit circle") { showingEdit = true }
                    Button("Delete circle", role: .destructive) {
                        showingDeleteConfirm = true
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .sheet(isPresented: $showingEdit) {
            NavigationStack {
                CircleFormView(circle: circle)
            }
        }
        .confirmationDialog(
            "Delete this circle?",
            isPresented: $showingDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                modelContext.delete(circle)
                try? modelContext.save()
                dismiss()
            }
        }
    }

    private func deleteMembers(at offsets: IndexSet) {
        for index in offsets {
            modelContext.delete(sortedMembers[index])
        }
        try? modelContext.save()
    }
}
