import CoreLocation
import SwiftData
import SwiftUI

/// Circle avatar: the circle's photo when it has one, otherwise the colored
/// disc with the first letter of the name.
struct CircleThumbnail: View {
    let name: String
    let colorHex: String
    var photoURL: String? = nil
    var size: CGFloat = 44

    var body: some View {
        Group {
            if let photoURL, let url = URL(string: photoURL) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        letterDisc
                    }
                }
                .id(url)   // a new URL (new photo) always triggers a fresh load
            } else {
                letterDisc
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }

    private var letterDisc: some View {
        Circle()
            .fill(Color(hex: colorHex))
            .frame(width: size, height: size)
            .overlay {
                Text(String(name.prefix(1)).uppercased())
                    .font(.system(size: size * 0.4, weight: .semibold))
                    .foregroundStyle(.white)
            }
    }
}

struct CirclesListView: View {
    @Query(sort: \CircleGroup.name, order: .forward) private var circles: [CircleGroup]

    @EnvironmentObject private var supabase: SupabaseService
    @Environment(\.modelContext) private var modelContext
    @State private var path = NavigationPath()
    @State private var showingForm = false
    @State private var showingScanner = false
    @State private var showingJoinWithCode = false
    @State private var scanError: String?
    @State private var showingScanError = false
    @State private var browseTab: BrowseTab = .mine
    @State private var publicCircles: [CircleDTO] = []
    @State private var loadingPublic = false

    /// Discover radius in miles (set in Profile; default 25).
    @AppStorage("circle.discoverRadiusMiles") private var discoverRadiusMiles = 25

    @State private var locationProvider = OneShotLocationProvider()

    private enum BrowseTab {
        case mine, discover
    }

    /// Public circles I'm not already in.
    private var discoverable: [CircleDTO] {
        let mine = Set(circles.map { $0.id })
        return publicCircles.filter { !mine.contains($0.id) }
    }

    /// True once a fix has arrived and distance filtering is actually applied.
    private var filteringActive: Bool { locationProvider.location != nil }

    /// Discover rows with their distance when known. With a fix, only circles
    /// that have a location and fall within the set radius are shown, nearest
    /// first. Without a fix, everything shows unfiltered (see the note).
    private var displayedDiscoverable: [(dto: CircleDTO, distanceMiles: Double?)] {
        guard let me = locationProvider.location else {
            return discoverable.map { ($0, nil) }
        }
        return discoverable.compactMap { dto in
            guard let latitude = dto.latitude, let longitude = dto.longitude else { return nil }
            let miles = CLLocation(latitude: latitude, longitude: longitude)
                .distance(from: me) / 1609.34
            guard miles <= Double(discoverRadiusMiles) else { return nil }
            return (dto, miles)
        }
        .sorted { ($0.distanceMiles ?? 0) < ($1.distanceMiles ?? 0) }
    }

    /// Shown when distance filtering can't run (denied, or the fix failed) —
    /// the list below is the unfiltered one. Hidden while a fix is still
    /// being requested, so the note doesn't flash on every visit.
    private var showLocationNote: Bool {
        !filteringActive && !locationProvider.requesting
            && (locationProvider.error != nil
                || locationProvider.authorization == .denied
                || locationProvider.authorization == .restricted)
    }

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                Picker("Browse", selection: $browseTab) {
                    Text("My circles").tag(BrowseTab.mine)
                    Text("Discover").tag(BrowseTab.discover)
                }
                .pickerStyle(.segmented)
                .padding()

                if browseTab == .mine {
                    myCirclesList
                } else {
                    discoverList
                }
            }
            .navigationTitle("Circles")
            .navigationDestination(for: CircleGroup.self) { circle in
                CircleDetailView(circle: circle)
            }
            // Target for a tapped push that carries an event id (see consumeRoute).
            .navigationDestination(for: Event.self) { event in
                EventDetailView(event: event)
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button {
                            showingForm = true
                        } label: {
                            Label("New circle", systemImage: "plus")
                        }
                        Button {
                            showingScanner = true
                        } label: {
                            Label("Scan to join", systemImage: "qrcode.viewfinder")
                        }
                        Button {
                            showingJoinWithCode = true
                        } label: {
                            Label("Join with code", systemImage: "keyboard")
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showingForm) {
                NavigationStack {
                    CircleFormView()
                }
            }
            .sheet(isPresented: $showingScanner) {
                QRScannerView(
                    onScanned: { code in
                        showingScanner = false
                        joinFromScannedCode(code)
                    },
                    onCancel: { showingScanner = false }
                )
            }
            .sheet(isPresented: $showingJoinWithCode) {
                JoinWithCodeView()
            }
            .alert("Not a Circle invite", isPresented: $showingScanError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(scanError ?? "That QR code isn't a Circle invite.")
            }
            .task(id: browseTab) {
                if browseTab == .discover {
                    locationProvider.requestLocation()
                    await loadPublicCircles()
                }
            }
            // A tapped push notification that targets a circle or an event.
            .onChange(of: supabase.pendingRoute) { _, route in consumeRoute(route) }
            .onAppear { consumeRoute(supabase.pendingRoute) }
        }
    }

    private func consumeRoute(_ route: PushRoute?) {
        guard let route else { return }

        // Event routes (event / chat / RSVP / reminder pushes) open the event.
        if let eventID = route.eventID {
            if let event = localEvent(id: eventID) {
                openEvent(event)
            } else {
                // The push can arrive before the event has synced to this
                // device: pull once, then retry. If it still isn't here,
                // drop the route so it can't linger.
                Task {
                    await supabase.syncNow()
                    if let event = localEvent(id: eventID) {
                        openEvent(event)
                    } else if supabase.pendingRoute == route {
                        supabase.pendingRoute = nil
                    }
                }
            }
            return
        }

        // Circle-only routes (unchanged behavior).
        guard let circleID = route.circleID,
              let circle = circles.first(where: { $0.id == circleID }) else { return }
        browseTab = .mine
        path = NavigationPath()
        path.append(circle)
        supabase.pendingRoute = nil
    }

    private func localEvent(id: UUID) -> Event? {
        var descriptor = FetchDescriptor<Event>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? modelContext.fetch(descriptor).first
    }

    private func openEvent(_ event: Event) {
        browseTab = .mine
        path = NavigationPath()
        path.append(event)
        supabase.pendingRoute = nil
    }

    private var myCirclesList: some View {
        Group {
            if circles.isEmpty {
                EmptyStateView(
                    systemImage: "person.3.fill",
                    title: "No circles yet",
                    subtitle: "Create your first circle — family, party crew, work friends."
                )
            } else {
                List(circles) { circle in
                    NavigationLink(value: circle) {
                        HStack(spacing: 12) {
                            CircleThumbnail(name: circle.name, colorHex: circle.colorHex,
                                            photoURL: circle.photoURL)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(circle.name)
                                    .font(.headline)
                                Text("\(circle.members.count) members")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
        }
    }

    private var discoverList: some View {
        Group {
            if loadingPublic {
                ProgressView("Finding public circles…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if displayedDiscoverable.isEmpty {
                if filteringActive, !discoverable.isEmpty {
                    EmptyStateView(
                        systemImage: "location.slash",
                        title: "No public circles within \(discoverRadiusMiles) mi",
                        subtitle: "Try a larger radius in Profile, or check back later."
                    )
                } else {
                    EmptyStateView(
                        systemImage: "globe",
                        title: "No public circles",
                        subtitle: "When someone makes a circle public, it'll show up here."
                    )
                }
            } else {
                VStack(spacing: 0) {
                    if showLocationNote {
                        Text("Distance filtering needs location access — showing all public circles.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal)
                            .padding(.vertical, 6)
                    } else if filteringActive {
                        Text("Within \(discoverRadiusMiles) mi of you")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal)
                            .padding(.vertical, 6)
                    }
                    List(displayedDiscoverable, id: \.dto.id) { row in
                        HStack(spacing: 12) {
                            CircleThumbnail(name: row.dto.name, colorHex: row.dto.color_hex,
                                            photoURL: row.dto.photo_url)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.dto.name)
                                    .font(.headline)
                                if !row.dto.detail.isEmpty {
                                    Text(row.dto.detail)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                                if let miles = row.distanceMiles {
                                    Text(String(format: "%.1f mi", miles))
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Button("Join") {
                                Task {
                                    await supabase.joinCircle(id: row.dto.id)
                                    await loadPublicCircles()
                                }
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        .padding(.vertical, 4)
                    }
                    .refreshable {
                        await loadPublicCircles()
                    }
                }
            }
        }
    }

    private func loadPublicCircles() async {
        loadingPublic = true
        defer { loadingPublic = false }
        publicCircles = await supabase.publicCircles()
    }

    /// Routes a scanned QR code through the same deep-link join flow as a
    /// tapped invite link.
    private func joinFromScannedCode(_ code: String) {
        guard let url = URL(string: code),
              url.scheme == "circle",
              url.host == "join",
              let idString = url.pathComponents.dropFirst().first,
              UUID(uuidString: idString) != nil
        else {
            scanError = "That QR code isn't a Circle invite. Ask the owner for a fresh one."
            showingScanError = true
            return
        }
        Task { await supabase.handleInviteURL(url) }
    }
}

#Preview {
    CirclesListView()
        .modelContainer(PreviewHelper.container())
}
