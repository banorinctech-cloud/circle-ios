import SwiftData
import SwiftUI

/// Create or edit a circle, including its member roster.
struct CircleFormView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var supabase: SupabaseService

    var circle: CircleGroup?

    @State private var name: String
    @State private var detail: String
    @State private var colorHex: String
    @State private var invitePolicy: String
    @State private var memberNames: [String]
    @State private var newMemberName = ""

    private let palette = ["#2B6BA3", "#7C3AED", "#DB2777", "#059669", "#EA580C", "#CA8A04"]

    init(circle: CircleGroup? = nil) {
        self.circle = circle
        _name = State(initialValue: circle?.name ?? "")
        _detail = State(initialValue: circle?.detail ?? "")
        _colorHex = State(initialValue: circle?.colorHex ?? "#2B6BA3")
        _invitePolicy = State(initialValue: circle?.invitePolicy ?? "private")
        _memberNames = State(initialValue: circle?.members.map { $0.name } ?? [])
    }

    private var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Only the owner may change who can invite (otherwise any member
    /// could flip a private circle to public). Always allowed when creating.
    private var canEditPolicy: Bool {
        guard let circle else { return true }
        guard let myId = circle.members.first(where: { $0.isMe })?.userId else { return false }
        guard let ownerId = circle.ownerId else { return true }
        return ownerId == myId
    }

    var body: some View {
        Form {
            Section("Circle") {
                TextField("Name (e.g. Family)", text: $name)
                TextField("Description (optional)", text: $detail)
            }

            if canEditPolicy {
                Section("Who can invite") {
                    Picker("Invites", selection: $invitePolicy) {
                        Text("Only me (Private)").tag("private")
                        Text("Any member (Public)").tag("public")
                    }
                    .pickerStyle(.segmented)
                    Text(invitePolicy == "private"
                         ? "Only you can invite people to this circle."
                         : "Anyone in the circle can invite new people.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Color") {
                HStack(spacing: 14) {
                    ForEach(palette, id: \.self) { hex in
                        Circle()
                            .fill(Color(hex: hex))
                            .frame(width: 36, height: 36)
                            .overlay {
                                if hex == colorHex {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(.white)
                                        .font(.headline)
                                }
                            }
                            .onTapGesture { colorHex = hex }
                    }
                }
                .padding(.vertical, 4)
            }

            Section("Members") {
                ForEach(memberNames, id: \.self) { memberName in
                    Text(memberName)
                }
                .onDelete { memberNames.remove(atOffsets: $0) }

                HStack {
                    TextField("Add member name", text: $newMemberName)
                    Button("Add") {
                        let trimmed = newMemberName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty, !memberNames.contains(trimmed) else { return }
                        memberNames.append(trimmed)
                        newMemberName = ""
                    }
                    .disabled(newMemberName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .navigationTitle(circle == nil ? "New Circle" : "Edit Circle")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }
                    .disabled(!isValid)
            }
        }
    }

    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let savedCircle: CircleGroup
        if let circle {
            circle.name = trimmedName
            circle.detail = detail.trimmingCharacters(in: .whitespacesAndNewlines)
            circle.colorHex = colorHex
            circle.invitePolicy = invitePolicy
            // Remove members no longer listed.
            for member in circle.members where !memberNames.contains(member.name) {
                modelContext.delete(member)
            }
            // Add new names.
            let existing = Set(circle.members.map { $0.name })
            for memberName in memberNames where !existing.contains(memberName) {
                let member = CircleMember(name: memberName, circleGroup: circle)
                modelContext.insert(member)
                circle.members.append(member)
            }
            savedCircle = circle
        } else {
            let newCircle = CircleGroup(
                name: trimmedName,
                detail: detail.trimmingCharacters(in: .whitespacesAndNewlines),
                colorHex: colorHex,
                invitePolicy: invitePolicy
            )
            modelContext.insert(newCircle)
            for memberName in memberNames {
                let member = CircleMember(name: memberName, circleGroup: newCircle)
                modelContext.insert(member)
                newCircle.members.append(member)
            }
            savedCircle = newCircle
        }
        try? modelContext.save()
        dismiss()
        Task {
            // The creator must be a member of their own circle, or invite
            // joins stay invisible to them and the circle is unfindable
            // after reinstalls (all pulls are membership-based).
            await supabase.ensureMyMembership(in: savedCircle)
            await supabase.syncCircle(savedCircle)
        }
    }
}
