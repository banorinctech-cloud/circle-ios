import SwiftUI

/// Join a circle with the invite code the owner shared (e.g. over text or
/// a phone call). Until this screen existed, a code was useless to a new
/// user: the owner could create/rotate one, and the server enforced it, but
/// there was no place to type it — only QR scan, invite link, or a public
/// Join button (Dec 1, 2026).
///
/// The lookup goes through lookup_circle_by_code (SECURITY DEFINER) and the
/// join itself still goes through join_circle, which re-checks the code —
/// the N11 invite-code enforcement is untouched.
struct JoinWithCodeView: View {
    @EnvironmentObject private var supabase: SupabaseService
    @Environment(\.dismiss) private var dismiss

    @State private var code = ""
    @State private var errorMessage: String?
    @State private var joining = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Invite code", text: $code)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .font(.title3.monospaced())
                        .submitLabel(.join)
                        .onSubmit { join() }
                    Text("Enter the 8-character code the circle owner shared with you.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                            .font(.subheadline)
                    }
                }
            }
            .navigationTitle("Join with code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Join") { join() }
                        .disabled(code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || joining)
                }
            }
            .disabled(joining)
            .overlay {
                if joining { ProgressView() }
            }
        }
    }

    private func join() {
        let normalized = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !normalized.isEmpty, !joining else { return }
        joining = true
        errorMessage = nil
        Task {
            let result = await supabase.joinCircleByCode(normalized)
            joining = false
            switch result {
            case .joined, .requested, .alreadyIn:
                // joinNotice (MainTabView alert) confirms the outcome.
                dismiss()
            case .notFound:
                errorMessage = "No circle uses that code. Check the code and try again."
            case .invalidCode:
                errorMessage = "That code has expired. Ask the owner for a fresh one."
            case .notAvailable:
                errorMessage = "Join with code isn't set up yet. Ask the owner for a QR code or invite link instead."
            case .failed:
                errorMessage = "Couldn't reach Circle. Check your connection and try again."
            }
        }
    }
}
