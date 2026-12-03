import SwiftUI

/// Shared report sheet (Apple Guideline 1.2): pick a reason, submit, and
/// the content is hidden from the reporter. Used for chat messages
/// (EventChatView) and album photos (PhotoDetailView). The caller owns the
/// server call — this sheet only collects the reason and reports success.
struct ReportContentSheet: View {
    let title: String
    var onSubmit: (String) async -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var selectedReason: String?
    @State private var submitting = false
    @State private var submitError: String?

    private static let reasons = [
        "Spam",
        "Harassment or bullying",
        "Inappropriate content",
        "Something else",
    ]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(Self.reasons, id: \.self) { reason in
                        Button {
                            selectedReason = reason
                        } label: {
                            HStack {
                                Text(reason)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if selectedReason == reason {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                        }
                    }
                } footer: {
                    Text("Reports go to the Circle team for review. The content is hidden from you right away.")
                }
                if let submitError {
                    Section {
                        Text(submitError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(submitting)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Submit") { submit() }
                        .disabled(selectedReason == nil || submitting)
                }
            }
            .overlay {
                if submitting {
                    ProgressView()
                }
            }
        }
    }

    private func submit() {
        guard let reason = selectedReason else { return }
        submitting = true
        submitError = nil
        Task {
            let ok = await onSubmit(reason)
            submitting = false
            if ok {
                dismiss()
            } else {
                submitError = "Couldn't send the report. Check your connection and try again."
            }
        }
    }
}
