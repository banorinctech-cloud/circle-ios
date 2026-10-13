import SwiftUI

/// First-launch name prompt. There is no anonymous "You" default anymore:
/// every member joins under the name entered here, so circles never fill
/// up with indistinguishable "You" rows.
struct OnboardingView: View {
    @AppStorage("circle.displayName") private var displayName = ""
    @State private var draft = ""
    @State private var attempted = false

    private var trimmed: String {
        draft.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isReservedName: Bool {
        trimmed.lowercased() == "you"
    }

    private var valid: Bool {
        !trimmed.isEmpty && !isReservedName
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Spacer()
                Image(systemName: "person.crop.circle.badge.checkmark")
                    .font(.system(size: 64))
                    .foregroundStyle(.blue)
                Text("Welcome to Circle")
                    .font(.title.bold())
                Text("What should other members call you? This is the name they'll see in every circle you join.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                TextField("Your name", text: $draft)
                    .textFieldStyle(.roundedBorder)
                    .textContentType(.name)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 32)
                if attempted && !valid {
                    Text(isReservedName
                         ? "Please use your real name — \"You\" is reserved."
                         : "Please enter your name to continue.")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                Button {
                    if valid {
                        displayName = trimmed
                    } else {
                        attempted = true
                    }
                } label: {
                    Text("Continue")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(valid ? Color.accentColor : Color.gray.opacity(0.4))
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .padding(.horizontal, 32)
                Spacer()
            }
            .navigationTitle("Get started")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
