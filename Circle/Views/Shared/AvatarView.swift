import SwiftUI

/// Avatar used for members and guests: shows the profile photo thumbnail
/// when one is set, otherwise falls back to initials.
struct AvatarView: View {
    let name: String
    let colorHex: String
    var size: CGFloat = 40
    /// Public URL of the profile photo thumbnail (nil → initials).
    var imageURL: URL? = nil

    private var initials: String {
        let parts = name.split(separator: " ")
        let letters = parts.prefix(2).compactMap { $0.first }
        return String(letters).uppercased()
    }

    var body: some View {
        Group {
            if let imageURL {
                AsyncImage(url: imageURL) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        initialsView
                    }
                }
                .id(imageURL)   // new URL => brand-new load, never a reused phase
            } else {
                initialsView
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }

    private var initialsView: some View {
        Text(initials.isEmpty ? "?" : initials)
            .font(.system(size: size * 0.38, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Color(hex: colorHex))
    }
}
