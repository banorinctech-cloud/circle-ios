import SwiftData
import SwiftUI

/// Segmented RSVP picker for the local user.
struct RSVPControl: View {
    let event: Event
    let viewModel: EventDetailViewModel
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var supabase: SupabaseService

    var body: some View {
        Picker("RSVP", selection: Binding(
            get: { event.myRSVP == .none ? RSVPStatus.maybe : event.myRSVP },
            set: {
                viewModel.setRSVP($0, context: modelContext)
                Task { await supabase.syncEvent(event) }
            }
        )) {
            Text("Going").tag(RSVPStatus.going)
            Text("Maybe").tag(RSVPStatus.maybe)
            Text("Can't go").tag(RSVPStatus.declined)
        }
        .pickerStyle(.segmented)
    }
}
