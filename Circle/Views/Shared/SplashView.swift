import SwiftUI

/// Launch splash: concentric-circle mark, app name, a tagline at the bottom
/// and "Powered by Banorinc". Shown as an overlay by CircleApp for ~1.8 s.
struct SplashView: View {
    static let tagline = "Your people. Your plans."

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: "#2B6BA3"), Color(hex: "#16365A")],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer()

                ZStack {
                    ForEach(0..<3, id: \.self) { ring in
                        Circle()
                            .stroke(.white.opacity(0.9 - Double(ring) * 0.25), lineWidth: 6)
                            .frame(width: 60 + CGFloat(ring) * 44,
                                   height: 60 + CGFloat(ring) * 44)
                    }
                    Circle()
                        .fill(.white)
                        .frame(width: 28, height: 28)
                }
                .scaleEffect(appeared ? 1 : 0.8)
                .accessibilityHidden(true)

                Text("Circle")
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.top, 28)

                Spacer()

                VStack(spacing: 10) {
                    Text(Self.tagline)
                        .font(.title3.weight(.medium))
                        .foregroundStyle(.white)
                    Text("Powered by Banorinc")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.7))
                }
                .multilineTextAlignment(.center)
                .padding(.bottom, 48)
            }
            .padding(.horizontal, 24)
            .opacity(appeared ? 1 : 0)
        }
        .onAppear {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.6)) { appeared = true }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Circle. \(Self.tagline) Powered by Banorinc.")
    }
}

#Preview {
    SplashView()
}
