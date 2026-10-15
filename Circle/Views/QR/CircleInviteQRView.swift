import SwiftUI

/// Shows a circle's invite link as a scannable QR code. Scanning it with
/// the Circle app (or any camera, when the app is installed) opens the
/// same `circle://join/<id>` deep link as a shared invite.
struct CircleInviteQRView: View {
    let circle: CircleGroup
    @Environment(\.dismiss) private var dismiss

    private var inviteURL: URL {
        URL(string: "circle://join/\(circle.id.uuidString)")!
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Text("Scan to join \(circle.name)")
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                    .padding(.top, 12)

                QRCodeImageView(text: inviteURL.absoluteString)
                    .frame(width: 260, height: 260)
                    .padding(20)
                    .background(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 20))
                    .shadow(radius: 6)

                Text(circle.visibility == "public"
                     ? "Anyone who scans this code joins the circle."
                     : "Only share this with people you want in the circle — scanning it adds them right away.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)

                ShareLink(item: inviteURL,
                          preview: SharePreview("Join \(circle.name) on Circle")) {
                    Label("Share invite link", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.borderedProminent)

                Spacer()
            }
            .padding()
            .navigationTitle("Invite QR")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
