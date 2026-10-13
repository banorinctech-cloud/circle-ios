import SwiftData
import SwiftUI

struct EventDetailView: View {
    let event: Event

    @Environment(\.modelContext) private var modelContext
    @AppStorage("circle.displayName") private var displayName = "You"

    @State private var viewModel: EventDetailViewModel
    @State private var locationService = LocationCheckInService()
    @State private var showingScanner = false
    @State private var scannedCode: String?
    @State private var guestName = ""
    @State private var showingGuestNamePrompt = false
    @State private var wrongCodeScanned = false

    init(event: Event) {
        self.event = event
        let name = UserDefaults.standard.string(forKey: "circle.displayName") ?? "You"
        _viewModel = State(initialValue: EventDetailViewModel(event: event, myName: name))
    }

    var body: some View {
        List {
            // MARK: Info
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(event.title)
                        .font(.title2.bold())
                    if !event.details.isEmpty {
                        Text(event.details)
                            .foregroundStyle(.secondary)
                    }
                    Label(event.startsAt.formatted(date: .abbreviated, time: .shortened), systemImage: "calendar")
                    Label(event.endsAt.formatted(date: .abbreviated, time: .shortened), systemImage: "clock")
                    if !event.locationName.isEmpty {
                        Label(event.locationName, systemImage: "mappin")
                    }
                    if !event.invitedCircleNames.isEmpty {
                        Label(event.invitedCircleNames, systemImage: "person.3.fill")
                    }
                    if let badge = event.recurrence.badge {
                        Label(badge, systemImage: "repeat")
                    }
                }
                .padding(.vertical, 4)
            }

            // MARK: My RSVP
            Section("My RSVP") {
                RSVPControl(event: event, viewModel: viewModel)
                Text("RSVP means you're assumed in — check in at the venue to confirm.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            // MARK: Check-in
            Section("Check-in") {
                if viewModel.isCheckedIn {
                    Label("You're checked in", systemImage: "person.fill.checkmark")
                        .foregroundStyle(.green)
                } else {
                    if locationService.insideRegion {
                        Button {
                            viewModel.checkIn(method: .geofence, context: modelContext)
                        } label: {
                            Label("Check in with location", systemImage: "location.fill")
                        }
                    } else {
                        Button {
                            viewModel.checkIn(method: .manual, context: modelContext)
                        } label: {
                            Label("Check in manually", systemImage: "hand.tap.fill")
                        }
                        if locationService.authorization == .denied {
                            Text("Location is off — enable it in Settings for automatic check-in.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                NavigationLink {
                    AdmissionQRView(event: event)
                } label: {
                    Label("Show admission QR", systemImage: "qrcode")
                }

                Button {
                    showingScanner = true
                } label: {
                    Label("Scan guest QR", systemImage: "qrcode.viewfinder")
                }

                NavigationLink {
                    AttendanceView(event: event, viewModel: viewModel)
                } label: {
                    Label("\(event.attendees.count) checked in", systemImage: "list.bullet")
                }
            }

            // MARK: Guests
            Section("Guests (\(viewModel.goingRSVPs.count) going)") {
                if event.rsvps.isEmpty {
                    Text("No RSVPs yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(event.rsvps.sorted { $0.guestName < $1.guestName }) { rsvp in
                        GuestRow(rsvp: rsvp, event: event, viewModel: viewModel)
                    }
                }
            }

            // MARK: More
            Section {
                NavigationLink {
                    EventAlbumView(event: event)
                } label: {
                    Label("Shared album (\(event.photos.count))", systemImage: "photo.on.rectangle")
                }
                NavigationLink {
                    EventChatView(event: event)
                } label: {
                    Label("Event chat", systemImage: "bubble.left.and.bubble.right")
                }
                NavigationLink {
                    CostSplitView(event: event)
                } label: {
                    Label("Split costs", systemImage: "dollarsign.circle")
                }
            }

            if event.isPast {
                Section("Recap") {
                    Label(RecapService.statusText(for: event), systemImage: "film")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Event")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingScanner) {
            QRScannerView(
                onScanned: { code in
                    showingScanner = false
                    handleScannedCode(code)
                },
                onCancel: { showingScanner = false }
            )
        }
        .alert("Guest name", isPresented: $showingGuestNamePrompt) {            TextField("Name", text: $guestName)
            Button("Check in") {
                let name = guestName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return }
                viewModel.checkIn(method: .qr, context: modelContext, guestName: name)
                guestName = ""
                scannedCode = nil
            }
            Button("Cancel", role: .cancel) {
                guestName = ""
                scannedCode = nil
            }
        } message: {
            Text("Enter the guest's name to admit them with this QR code.")
        }
        .modifier(WrongCodeAlert(isPresented: $wrongCodeScanned, onRetry: { showingScanner = true }))
        .onAppear {
            viewModel.myName = displayName
            locationService.requestPermission()
            locationService.startMonitoring(event: event)
        }
        .onDisappear {
            locationService.stopMonitoring(event: event)
        }
    }

    private func handleScannedCode(_ code: String) {
        // A wrong code used to be a silent dead-end: the scanner dismissed
        // and the user had no idea why nothing happened.
        guard code == event.admissionCode else {
            wrongCodeScanned = true
            return
        }
        scannedCode = code
        showingGuestNamePrompt = true
    }
}

/// One RSVP row with vouch-to-membership for plus-ones/guests.
private struct GuestRow: View {
    let rsvp: RSVP
    let event: Event
    let viewModel: EventDetailViewModel

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \CircleGroup.name, order: .forward) private var circles: [CircleGroup]
    @State private var showingVouchPicker = false

    private var invitedCircles: [CircleGroup] {
        let invited = Set(event.invites.compactMap { $0.circleGroup?.id })
        return circles.filter { invited.contains($0.id) }
    }

    var body: some View {
        HStack {
            AvatarView(name: rsvp.guestName, colorHex: "#2B6BA3", size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(rsvp.guestName)
                HStack(spacing: 6) {
                    Text(rsvp.status.label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if rsvp.plusOneCount > 0 {
                        Text("+\(rsvp.plusOneCount)")
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                    }
                    if rsvp.vouched {
                        Text("Vouched")
                            .font(.caption.bold())
                            .foregroundStyle(.green)
                    }
                }
            }
            Spacer()
            if !rsvp.vouched && !invitedCircles.isEmpty {
                Button("Vouch") { showingVouchPicker = true }
                    .font(.caption.bold())
                    .buttonStyle(.bordered)
            }
        }
        .confirmationDialog("Vouch \(rsvp.guestName) into a circle", isPresented: $showingVouchPicker) {
            ForEach(invitedCircles) { circle in
                Button(circle.name) {
                    viewModel.vouch(rsvp, into: circle, context: modelContext)
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }
}

#Preview {
    let container = PreviewHelper.container()
    let event = (try? container.mainContext.fetch(FetchDescriptor<Event>()).first)
        ?? Event(title: "Preview Cookout")
    return NavigationStack {
        EventDetailView(event: event)
    }
    .modelContainer(container)
    .environmentObject(MainActor.assumeIsolated { SupabaseService.shared })
}

/// Wrong-QR-code alert, extracted as a ViewModifier so the EventDetailView
/// body stays within the type checker's limits.
private struct WrongCodeAlert: ViewModifier {
    @Binding var isPresented: Bool
    var onRetry: () -> Void

    func body(content: Content) -> some View {
        content.alert("Wrong code", isPresented: $isPresented) {
            Button("Try again", action: onRetry)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("That QR code isn't for this event. Make sure you're scanning the guest's admission code.")
        }
    }
}
