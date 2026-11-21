import CoreLocation
import PhotosUI
import SwiftData
import SwiftUI
import UIKit

/// Create or edit a circle, including its photo and member roster.
struct CircleFormView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var supabase: SupabaseService

    var circle: CircleGroup?

    @State private var name: String
    @State private var detail: String
    @State private var colorHex: String
    @State private var invitePolicy: String
    /// All local circles, for the member directory: people are picked from
    /// other circles, never typed in as bare names.
    @Query(sort: \CircleGroup.name, order: .forward) private var allCircles: [CircleGroup]
    /// Members of the circle as shown in the form. userId is set for real
    /// app users picked from the directory; nil only for placeholder rows
    /// created before directory-only adding (they can be removed, never added).
    @State private var formMembers: [FormMember]
    /// Directory search text.
    @State private var directorySearch = ""
    @State private var showingPublicConfirm = false
    @State private var photoItem: PhotosPickerItem?
    @State private var pickedPhotoData: Data?
    @State private var photoReadFailed = false
    /// Optional location (Discover by distance). Coordinates come from
    /// "Use my current location" or from geocoding the typed place name.
    @State private var locationName: String
    @State private var locationLatitude: Double?
    @State private var locationLongitude: Double?
    /// The place name the current coordinates belong to. When the user edits
    /// the name away from this, the coordinates no longer match and the new
    /// name is geocoded on save instead.
    @State private var coordsName: String?
    @State private var locationProvider = OneShotLocationProvider()

    private let palette = ["#2B6BA3", "#7C3AED", "#DB2777", "#059669", "#EA580C", "#CA8A04"]

    /// One member row in the form. id is the underlying CircleMember id for
    /// existing rows, a fresh UUID for directory picks not yet saved.
    private struct FormMember: Identifiable, Equatable {
        var id: UUID
        var userId: UUID?
        var name: String
        var handle: String
        var avatarURL: String?
    }

    /// One real app user found in the member directory (other circles).
    private struct DirectoryPerson: Identifiable {
        var userId: UUID
        var name: String
        var handle: String
        var avatarURL: String?
        var id: UUID { userId }
    }

    init(circle: CircleGroup? = nil) {
        self.circle = circle
        _name = State(initialValue: circle?.name ?? "")
        _detail = State(initialValue: circle?.detail ?? "")
        _colorHex = State(initialValue: circle?.colorHex ?? "#2B6BA3")
        _invitePolicy = State(initialValue: circle?.invitePolicy ?? "private")
        _formMembers = State(initialValue: circle?.members.map {
            FormMember(id: $0.id, userId: $0.userId, name: $0.name, handle: $0.handle, avatarURL: $0.avatarURL)
        } ?? [])
        _locationName = State(initialValue: circle?.locationName ?? "")
        _locationLatitude = State(initialValue: circle?.latitude)
        _locationLongitude = State(initialValue: circle?.longitude)
        _coordsName = State(initialValue: circle?.latitude != nil ? circle?.locationName : nil)
    }

    private var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Only the owner may change who can invite (otherwise any member
    /// could flip a private circle to public) or the circle photo.
    /// Always allowed when creating.
    private var canEditPolicy: Bool {
        guard let circle else { return true }
        guard let myId = circle.members.first(where: { $0.isMe })?.userId else { return false }
        guard let ownerId = circle.ownerId else { return true }
        return ownerId == myId
    }

    /// Saving an existing private circle with the picker on public.
    private var isSwitchingToPublic: Bool {
        guard let circle else { return false }
        return circle.invitePolicy == "private" && invitePolicy == "public"
    }

    private var hasPhoto: Bool {
        pickedPhotoData != nil || circle?.photoURL != nil
    }

    /// My own Supabase user id, from my membership row in any local circle.
    /// Nil on a fresh install with no circles yet (the directory is empty then).
    private var myUserId: UUID? {
        allCircles.flatMap(\.members).first(where: { $0.isMe })?.userId
    }

    /// The member directory: real app users (linked rows only) found in my
    /// other circles, deduplicated by userId, excluding myself and anyone
    /// already in this circle's member list.
    private var directory: [DirectoryPerson] {
        let alreadyAdded = Set(formMembers.compactMap { $0.userId })
        var seen = Set<UUID>()
        var people: [DirectoryPerson] = []
        for circle in allCircles {
            for member in circle.members {
                guard let uid = member.userId, !member.isMe, uid != myUserId else { continue }
                guard !alreadyAdded.contains(uid), !seen.contains(uid) else { continue }
                seen.insert(uid)
                people.append(DirectoryPerson(userId: uid, name: member.name,
                                              handle: member.handle, avatarURL: member.avatarURL))
            }
        }
        return people.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Directory matches for the current search text (whole directory when
    /// the search is empty).
    private var directoryMatches: [DirectoryPerson] {
        let query = directorySearch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return directory }
        return directory.filter {
            $0.name.localizedCaseInsensitiveContains(query)
                || $0.handle.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        Form {
            Section("Circle") {
                TextField("Name (e.g. Family)", text: $name)
                TextField("Description (optional)", text: $detail)
            }

            Section("Location") {
                TextField("Place (e.g. Piedmont Park)", text: $locationName)
                Button {
                    locationProvider.requestLocation()
                } label: {
                    HStack {
                        if locationProvider.requesting { ProgressView().controlSize(.small) }
                        Text(locationProvider.requesting
                             ? "Getting your location…"
                             : "Use my current location")
                    }
                }
                .disabled(locationProvider.requesting)
                if let locationError = locationProvider.error {
                    Text(locationError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                if locationLatitude != nil, locationLongitude != nil {
                    Text("Location set — Discover will show this circle to people nearby.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text("Optional — circles without a location don't appear in distance-filtered Discover.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if canEditPolicy {
                Section("Photo") {
                    HStack(spacing: 14) {
                        photoPreview
                        PhotosPicker(selection: $photoItem, matching: .images) {
                            Text(hasPhoto ? "Change photo" : "Choose photo")
                        }
                    }
                    Text("Shown instead of the letter in lists and on the circle page.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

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
                ForEach(formMembers) { member in
                    HStack(spacing: 12) {
                        CircleThumbnail(name: member.name, colorHex: "#2B6BA3",
                                        photoURL: member.avatarURL, size: 32)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(member.name)
                            if !member.handle.isEmpty {
                                Text(member.handle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .onDelete { formMembers.remove(atOffsets: $0) }

                // Directory-only adding: pick a real person from your other
                // circles. No free-text names — a typed name would create an
                // unlinked placeholder row, which is what this replaces.
                TextField("Search people from your circles", text: $directorySearch)
                    .autocorrectionDisabled(true)
                    .textInputAutocapitalization(.never)

                if directory.isEmpty {
                    Text("No one to add yet — people you share circles with will appear here. New people join with your invite link.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if directoryMatches.isEmpty {
                    Text("No one in your circles matches that name.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(directoryMatches) { person in
                        Button {
                            formMembers.append(FormMember(id: UUID(), userId: person.userId,
                                                          name: person.name, handle: person.handle,
                                                          avatarURL: person.avatarURL))
                            directorySearch = ""
                        } label: {
                            HStack(spacing: 12) {
                                CircleThumbnail(name: person.name, colorHex: "#2B6BA3",
                                                photoURL: person.avatarURL, size: 32)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(person.name)
                                        .foregroundStyle(.primary)
                                    if !person.handle.isEmpty {
                                        Text(person.handle)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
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
                Button("Save") {
                    if isSwitchingToPublic {
                        showingPublicConfirm = true
                    } else {
                        save()
                    }
                }
                .disabled(!isValid)
            }
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    pickedPhotoData = data
                } else {
                    photoReadFailed = true
                }
                photoItem = nil
            }
        }
        .onChange(of: locationProvider.location?.timestamp) { _, _ in
            guard let fix = locationProvider.location else { return }
            locationLatitude = fix.coordinate.latitude
            locationLongitude = fix.coordinate.longitude
            Task {
                // Reverse-geocode the fix for the display name; a failure
                // leaves a typed name alone and falls back to "Current location".
                if let placemark = try? await CLGeocoder().reverseGeocodeLocation(fix).first {
                    let display = placemark.name ?? placemark.locality ?? "Current location"
                    locationName = display
                    coordsName = display
                } else if locationName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    locationName = "Current location"
                    coordsName = "Current location"
                }
            }
        }
        .alert("Couldn't read that photo", isPresented: $photoReadFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Try a different one.")
        }
        .alert("Make invites public?", isPresented: $showingPublicConfirm) {
            Button("Make public") { save() }
            Button("Cancel", role: .cancel) {
                // Leave the circle private: put the picker back too, so a
                // later Save doesn't silently carry the change.
                invitePolicy = circle?.invitePolicy ?? "private"
            }
        } message: {
            Text("Anyone in this circle will be able to invite new people instantly — you won't approve each invite. You can switch back to private anytime.")
        }
    }

    @ViewBuilder
    private var photoPreview: some View {
        if let data = pickedPhotoData, let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 56, height: 56)
                .clipShape(Circle())
        } else {
            CircleThumbnail(name: name.isEmpty ? "?" : name, colorHex: colorHex,
                            photoURL: circle?.photoURL, size: 56)
        }
    }

    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedLocationName = locationName.trimmingCharacters(in: .whitespacesAndNewlines)
        // Coordinates only count when they belong to the name being saved;
        // otherwise the name is geocoded in the Task below. An empty name
        // clears the location entirely. Location never blocks saving.
        let hasLocationName = !trimmedLocationName.isEmpty
        let coordsMatchName = hasLocationName && locationLatitude != nil
            && coordsName == trimmedLocationName
        let savedLatitude = coordsMatchName ? locationLatitude : nil
        let savedLongitude = coordsMatchName ? locationLongitude : nil
        let savedLocationName = hasLocationName ? trimmedLocationName : nil
        let savedCircle: CircleGroup
        if let circle {
            circle.name = trimmedName
            circle.detail = detail.trimmingCharacters(in: .whitespacesAndNewlines)
            circle.colorHex = colorHex
            circle.invitePolicy = invitePolicy
            circle.latitude = savedLatitude
            circle.longitude = savedLongitude
            circle.locationName = savedLocationName
            // Remove members no longer listed (matched by row id, not name).
            for member in circle.members where !formMembers.contains(where: { $0.id == member.id }) {
                modelContext.delete(member)
            }
            // Add new members. Directory picks always carry a userId, so
            // these are linked rows, never placeholders.
            let existingIDs = Set(circle.members.map { $0.id })
            for formMember in formMembers where !existingIDs.contains(formMember.id) {
                let member = CircleMember(name: formMember.name, handle: formMember.handle,
                                          userId: formMember.userId, avatarURL: formMember.avatarURL,
                                          circleGroup: circle)
                modelContext.insert(member)
                circle.members.append(member)
            }
            savedCircle = circle
        } else {
            let newCircle = CircleGroup(
                name: trimmedName,
                detail: detail.trimmingCharacters(in: .whitespacesAndNewlines),
                colorHex: colorHex,
                invitePolicy: invitePolicy,
                latitude: savedLatitude,
                longitude: savedLongitude,
                locationName: savedLocationName
            )
            modelContext.insert(newCircle)
            for formMember in formMembers {
                let member = CircleMember(name: formMember.name, handle: formMember.handle,
                                          userId: formMember.userId, avatarURL: formMember.avatarURL,
                                          circleGroup: newCircle)
                modelContext.insert(member)
                newCircle.members.append(member)
            }
            savedCircle = newCircle
        }
        try? modelContext.save()
        let photoData = pickedPhotoData
        dismiss()
        Task {
            // A typed place name still needs coordinates: geocode it now so
            // the server gets a real location. A failed geocode keeps the
            // typed name with no coordinates — the circle still saves.
            if savedCircle.locationName != nil, savedCircle.latitude == nil,
               let locationText = savedCircle.locationName {
                if let placemark = try? await CLGeocoder().geocodeAddressString(locationText).first,
                   let fix = placemark.location {
                    savedCircle.latitude = fix.coordinate.latitude
                    savedCircle.longitude = fix.coordinate.longitude
                    try? modelContext.save()
                }
            }
            // Create/update the circle on the server FIRST (create_circle makes
            // the circle and my owner membership atomically); only then make
            // sure my membership is healthy. The reverse order pushed an owner
            // row for a circle the server didn't have yet and was rejected.
            await supabase.syncCircle(savedCircle)
            await supabase.ensureMyMembership(in: savedCircle)
            if let photoData {
                do {
                    try await supabase.uploadCirclePhoto(photoData, for: savedCircle)
                } catch {
                    supabase.joinNotice = "Couldn't save the circle photo. \(error.localizedDescription)"
                }
            }
        }
    }
}
