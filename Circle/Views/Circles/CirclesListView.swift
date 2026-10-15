import SwiftData
import SwiftUI

struct CirclesListView: View {
    @Query(sort: \CircleGroup.name, order: .forward) private var circles: [CircleGroup]
    @EnvironmentObject private var supabase: SupabaseService
    @State private var showingForm = false
    @State private var showingScanner = false
    @State private var scanError: String?
    @State private var showingScanError = false

    var body: some View {
        NavigationStack {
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
                                Circle()
                                    .fill(Color(hex: circle.colorHex))
                                    .frame(width: 44, height: 44)
                                    .overlay {
                                        Text(String(circle.name.prefix(1)).uppercased())
                                            .font(.headline)
                                            .foregroundStyle(.white)
                                    }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(circle.name)
                                        .font(.headline)
                                    Text("\(circle.members.count) members")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
            .navigationTitle("Circles")
            .navigationDestination(for: CircleGroup.self) { circle in
                CircleDetailView(circle: circle)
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
            .alert("Not a Circle invite", isPresented: $showingScanError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(scanError ?? "That QR code isn't a Circle invite.")
            }
        }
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
