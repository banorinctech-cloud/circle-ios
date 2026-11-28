import SwiftData
import SwiftUI

/// Segmented RSVP picker for the local user. Nothing is selected until
/// the user answers, so an unanswered event never looks like a "Maybe".
struct RSVPControl: View {
    let event: Event
    let viewModel: EventDetailViewModel
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var supabase: SupabaseService

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("RSVP", selection: Binding(
                get: { event.myRSVP == .none ? nil : event.myRSVP },
                set: { newValue in
                    if let newValue {
                        viewModel.setRSVP(newValue, context: modelContext)
                        Task { await supabase.syncEvent(event) }
                    }
                }
            )) {
                Text("Going").tag(RSVPStatus?.some(.going))
                Text("Maybe").tag(RSVPStatus?.some(.maybe))
                Text("Can't go").tag(RSVPStatus?.some(.declined))
            }
            .pickerStyle(.segmented)
            if event.myRSVP == .none {
                Text("You haven't answered yet — tap to RSVP.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
