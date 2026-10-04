import SwiftUI

/// Displays the event's admission QR for venue entry scanning.
struct AdmissionQRView: View {
    let event: Event

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Text(event.title)
                .font(.title2.bold())
                .multilineTextAlignment(.center)
            QRCodeImageView(text: event.admissionCode)
                .frame(width: 240, height: 240)
                .padding()
                .background(.white)
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .shadow(radius: 8)
            Text(event.admissionCode)
                .font(.system(.title3, design: .monospaced).bold())
            Text("Guests scan this code at the venue to check in.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
            Spacer()
        }
        .padding()
        .navigationTitle("Admission QR")
        .navigationBarTitleDisplayMode(.inline)
    }
}
