import SwiftData
import SwiftUI

struct CircleDetailView: View {
    let circle: CircleGroup
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var supabase: SupabaseService
    @State private var showingEdit = false
    @State private var showingDeleteConfirm = false
    @State private var showingLeaveConfirm = false
    @State private var showingInviteQR = false

    @Query private var invites: [EventInvite]
    @Query private var allRSVPs: [RSVP]
    @State private var pendingRemoval: CircleMember?
    @State private var pendingRemovalRSVPCount: Int = 0
    @State private var showingRSVPRemovalConfirm: Bool = false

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

    /// The invite link: opening it on another device joins this circle and
    /// links the joiner's profile as a member.
    private var inviteURL: URL { circle.inviteURL }

    @State private var joinRequests: [JoinRequestDTO] = []
    @State private var showingTransferFirstAlert = false

    /// Owners and admins act on join requests.
    private var canReviewRequests: Bool { isOwner || isAdmin }

    /// My linked user id, if this device has joined the circle.
    private var myUserId: UUID? {
        circle.members.first(where: { $0.isMe })?.userId
    }

    /// Am I the circle's owner?
    private var isOwner: Bool {
        guard let myUserId else { return false }
        // Nil ownerId means "created on this device before owner tracking"
        // — treat as mine; joined circles always carry the server owner.
        guard let ownerId = circle.ownerId else { return true }
        return ownerId == myUserId
    }

    /// Am I an admin of this circle? Owners outrank admins and are not
    /// counted here.
    private var isAdmin: Bool {
        circle.members.first(where: { $0.isMe })?.role == "admin"
    }

    /// Who may invite: owners and admins always; any member when the
    /// invite policy is public.
    private var canInvite: Bool {
        guard circle.members.contains(where: { $0.isMe }) else { return false }
        return isOwner || isAdmin || circle.invitePolicy == "public"
    }

    /// Can I remove this member? Owners can remove anyone but themselves;
    /// admins can remove regular members only.
    private func canRemove(_ member: CircleMember) -> Bool {
        guard !member.isMe else { return false }
        if isOwner { return true }
        return isAdmin && member.role == "member"
    }

    private var privacyCaption: String {
        if circle.visibility == "public" {
            return "Public · anyone with the link can join"
        }
        return circle.invitePolicy == "public"
            ? "Private · any member can invite"
            : "Private · owner and admins can invite"
    }

    /// Badge for privileged roles; nil for regular members.
    private func roleBadge(for member: CircleMember) -> String? {
        if member.role == "owner" { return "Owner" }
        if member.role == "admin" { return "Admin" }
        return nil
    }

    var body: some View {
        List {
            if isOwner {
                PrivacySection(circle: circle)
            }

            Section {
                HStack(spacing: 14) {
                    CircleThumbnail(name: circle.name, colorHex: circle.colorHex,
                                    photoURL: circle.photoURL, size: 56)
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
                        Text(privacyCaption)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }

            if canReviewRequests && !joinRequests.isEmpty {
                Section("Join requests") {
                    ForEach(joinRequests) { request in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(request.name)
                                Text(request.requested_at, style: .date)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Decline") {
                                Task {
                                    await supabase.declineJoinRequest(request)
                                    joinRequests.removeAll { $0.id == request.id }
                                }
                            }
                            .buttonStyle(.bordered)
                            Button("Approve") {
                                Task {
                                    await supabase.approveJoinRequest(request, in: circle)
                                    joinRequests.removeAll { $0.id == request.id }
                                }
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                }
            }

            Section("Members") {
                ForEach(sortedMembers) { member in
                    NavigationLink(value: member) {
                        HStack {
                            AvatarView(name: member.name, colorHex: circle.colorHex, size: 36,
                                       imageURL: member.avatarURL.flatMap(URL.init(string:)))
                            VStack(alignment: .leading) {
                                Text(member.name)
                                if !member.handle.isEmpty {
                                    Text(member.handle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if let badge = roleBadge(for: member) {
                                Text(badge)
                                    .font(.caption.bold())
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.orange.opacity(0.15))
                                    .foregroundStyle(.orange)
                                    .clipShape(Capsule())
                            }
                            if member.isMe {
                                Text("You")
                                    .font(.caption.bold())
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.accentColor.opacity(0.15))
                                    .clipShape(Capsule())
                            } else if member.userId != nil {
                                Text("Linked")
                                    .font(.caption.bold())
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.green.opacity(0.15))
                                    .foregroundStyle(.green)
                                    .clipShape(Capsule())
                            }
                        }
                    }
                }
                .onDelete(perform: (isOwner || isAdmin) ? deleteMembers : nil)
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
        .task {
            if canReviewRequests {
                joinRequests = await supabase.fetchJoinRequests(for: circle)
            }
        }
        .alert("Transfer ownership first", isPresented: $showingTransferFirstAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("You're the owner of this circle. Make another member the owner before leaving — open their profile to transfer it.")
        }
        .navigationDestination(for: CircleMember.self) { member in
            MemberDetailView(member: member, circle: circle)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    if canInvite {
                        ShareLink(item: inviteURL,
                                  preview: SharePreview("Join \(circle.name) on Circle")) {
                            Label("Invite people", systemImage: "person.badge.plus")
                        }
                        Button {
                            showingInviteQR = true
                        } label: {
                            Label("Show invite QR code", systemImage: "qrcode")
                        }
                    }
                    if isOwner {
                        Button("Edit circle") { showingEdit = true }
                        Button("Delete circle", role: .destructive) {
                            showingDeleteConfirm = true
                        }
                    } else {
                        Button("Leave circle", role: .destructive) {
                            if isOwner && circle.members.contains(where: { !$0.isMe }) {
                                showingTransferFirstAlert = true
                            } else {
                                showingLeaveConfirm = true
                            }
                        }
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
        .sheet(isPresented: $showingInviteQR) {
            CircleInviteQRView(circle: circle)
        }
        .confirmationDialog(
            "Delete this circle?",
            isPresented: $showingDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                let id = circle.id
                modelContext.delete(circle)
                try? modelContext.save()
                dismiss()
                Task { await supabase.deleteCircle(id: id) }
            }
        }
        .confirmationDialog(
            "Leave this circle?",
            isPresented: $showingLeaveConfirm,
            titleVisibility: .visible
        ) {
            Button("Leave", role: .destructive) {
                let id = circle.id
                dismiss()
                Task { await supabase.leaveCircle(id: id) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
            "Guest has RSVP'd to your events",
            isPresented: $showingRSVPRemovalConfirm,
            titleVisibility: .visible
        ) {
            if let member = pendingRemoval {
                Button("Remove from events too", role: .destructive) {
                    confirmRemoveMember(member, removeFromEvents: true)
                }
                Button("Keep on guest lists") {
                    confirmRemoveMember(member, removeFromEvents: false)
                }
            }
            Button("Cancel", role: .cancel) {
                pendingRemoval = nil
            }
        } message: {
            if let member = pendingRemoval {
                Text("\(member.name) has RSVP'd to \(pendingRemovalRSVPCount) upcoming event\(pendingRemovalRSVPCount == 1 ? "" : "s"). Do you want to take them off the list too?")
            }
        }
    }

    private func deleteMembers(at offsets: IndexSet) {
        let now = Date()
        for index in offsets {
            let member = sortedMembers[index]
            // Owners remove anyone but themselves; admins remove regular
            // members only.
            guard canRemove(member) else { continue }
            let upcomingRSVPs = allRSVPs.filter {
                $0.guestName == member.name
                    && $0.status == .going
                    && ($0.event?.startsAt ?? .distantPast) > now
            }
            if upcomingRSVPs.isEmpty {
                modelContext.delete(member)
            } else {
                // Ask whether to also pull them from upcoming guest lists.
                pendingRemoval = member
                pendingRemovalRSVPCount = upcomingRSVPs.count
                showingRSVPRemovalConfirm = true
            }
        }
        try? modelContext.save()
        Task { await supabase.syncCircle(circle) }
    }

    /// Deletes the member, optionally also removing their RSVPs from upcoming events.
    private func confirmRemoveMember(_ member: CircleMember, removeFromEvents: Bool) {
        // Events whose guest lists change: their RSVP deletions must reach
        // the server too, or the removed RSVPs reappear on the next pull.
        // The actor here is the circle's owner/admin (deleteMembers is
        // gated to them) and this circle is invited to each of these
        // events, so can_manage_event holds for every one of them —
        // syncEvent's delete-missing is safe to run for these rows.
        var affectedEvents: [Event] = []
        if removeFromEvents {
            let now = Date()
            for rsvp in allRSVPs where rsvp.guestName == member.name
                && (rsvp.event?.startsAt ?? .distantPast) > now {
                if let event = rsvp.event, !affectedEvents.contains(where: { $0.id == event.id }) {
                    affectedEvents.append(event)
                }
                modelContext.delete(rsvp)
            }
        }
        modelContext.delete(member)
        try? modelContext.save()
        pendingRemoval = nil
        Task {
            await supabase.syncCircle(circle)
            for event in affectedEvents {
                await supabase.syncEvent(event)
            }
        }
    }
}

/// Privacy controls, extracted so CircleDetailView's body stays
/// within the type checker's limits.
private struct PrivacySection: View {
    let circle: CircleGroup
    @EnvironmentObject private var supabase: SupabaseService
    @State private var showingPublicInviteConfirm = false
    @State private var showingPublicVisibilityConfirm = false

    var body: some View {
        Section("Privacy") {
            Picker("Visibility", selection: visibilityBinding) {
                Text("Private").tag("private")
                Text("Public").tag("public")
            }
            .pickerStyle(.segmented)
            .alert("Make this circle public?", isPresented: $showingPublicVisibilityConfirm) {
                Button("Make public") {
                    Task { await supabase.setVisibility("public", for: circle) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Your circle will show up in Discover for people nearby, and anyone with the invite link or QR code can join. You can switch back to private anytime.")
            }
            Text(circle.visibility == "private"
                 ? "Invite-only. Only you and your admins can add people."
                 : "Anyone nearby can find it in Discover, and anyone with the invite link or QR code can join.")
                .font(.caption)
                .foregroundStyle(.secondary)

            if circle.visibility == "private" {
                Toggle("Approve new members", isOn: approvalBinding)
                Text("When on, people who scan your QR code send a request instead of joining right away.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        Section("Invite code") {
            HStack {
                Text(circle.inviteCode ?? "No code")
                Spacer()
                Button(circle.inviteCode == nil ? "Create code" : "Rotate") {
                    Task { await supabase.rotateInviteCode(for: circle) }
                }
            }
            if circle.inviteCode != nil {
                Button("Remove code", role: .destructive) {
                    Task { await supabase.clearInviteCode(for: circle) }
                }
            }
            Text("While a code is set, old QR codes and links stop working. The QR code updates automatically.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        Section("Who can invite") {
            Picker("Invites", selection: policyBinding) {
                Text("Admins only").tag("private")
                Text("Any member").tag("public")
            }
            .pickerStyle(.segmented)
            .alert("Make invites public?", isPresented: $showingPublicInviteConfirm) {
                Button("Make public") {
                    Task { await supabase.setInvitePolicy("public", for: circle) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Anyone in this circle will be able to invite new people instantly — you won't approve each invite. You can switch back to private anytime.")
            }
            Text(circle.invitePolicy == "private"
                 ? "Only you and your admins can invite people to this circle."
                 : "Anyone in the circle can invite new people.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// Private -> public is held behind a confirmation, like the invite
    /// policy below: going public puts the circle in Discover, so it
    /// must never happen from one accidental tap. The stored visibility
    /// is unchanged until "Make public" is tapped, so the picker snaps
    /// back to private on cancel. Public -> private applies immediately.
    private var visibilityBinding: Binding<String> {
        Binding(
            get: { circle.visibility },
            set: { newValue in
                if newValue == "public" && circle.visibility == "private" {
                    showingPublicVisibilityConfirm = true
                } else {
                    Task { await supabase.setVisibility(newValue, for: circle) }
                }
            }
        )
    }

    private var approvalBinding: Binding<Bool> {
        Binding(
            get: { circle.requireApproval },
            set: { newValue in Task { await supabase.setRequireApproval(newValue, for: circle) } }
        )
    }

    /// Private -> public is held behind a confirmation; the stored policy
    /// is unchanged until "Make public" is tapped, so the picker snaps
    /// back to private on cancel. Public -> private applies immediately.
    private var policyBinding: Binding<String> {
        Binding(
            get: { circle.invitePolicy },
            set: { newValue in
                if newValue == "public" && circle.invitePolicy == "private" {
                    showingPublicInviteConfirm = true
                } else {
                    Task { await supabase.setInvitePolicy(newValue, for: circle) }
                }
            }
        )
    }
}
