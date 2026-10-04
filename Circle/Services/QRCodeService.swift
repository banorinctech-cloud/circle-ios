import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

/// QR code generation using only CoreImage (no dependencies).
enum QRCodeService {
    /// Renders a sharp QR code image for the given string.
    static func image(from string: String, size: CGFloat = 512) -> UIImage? {
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scale = size / output.extent.width
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }
}

/// SwiftUI view that renders a QR code, with a graceful fallback.
struct QRCodeImageView: View {
    let text: String

    var body: some View {
        if let uiImage = QRCodeService.image(from: text) {
            Image(uiImage: uiImage)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
        } else {
            Image(systemName: "qrcode")
                .resizable()
                .scaledToFit()
                .foregroundStyle(.secondary)
        }
    }
}
