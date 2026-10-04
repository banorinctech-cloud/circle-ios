import SwiftData
import SwiftUI

/// Verified attendance list for an event.
struct AttendanceView: View {
    let event: Event
    let viewModel: EventDetailViewModel

    @Query private var attendees: [Attendee]

    init(event: Event, viewModel: EventDetailViewModel) {
        self.event = event
        self.viewModel = viewModel
        let eventID = event.id
        _attendees = Query(
            filter: #Predicate<Attendee> { $0.event?.id == eventID },
            sort: \Attendee.checkedInAt,
            order: .forward
        )
    }

    var body: some View {
        List {
            Section {
                HStack {
                    Text("Checked in")
                    Spacer()
                    Text("\(attendees.count)")
                        .font(.headline)
                }
                HStack {
                    Text("RSVP'd going")
                    Spacer()
                    Text("\(viewModel.goingRSVPs.count)")
                        .foregroundStyle(.secondary)
                }
            }

            Section("Attendees") {
                if attendees.isEmpty {
                    Text("Nobody checked in yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(attendees) { attendee in
                        HStack {
                            AvatarView(name: attendee.guestName, colorHex: "#2B6BA3", size: 36)
                            VStack(alignment: .leading) {
                                Text(attendee.guestName)
                                Text(attendee.checkedInAt, style: .time)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Label(attendee.method.label, systemImage: attendee.method.systemImage)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Attendance")
        .navigationBarTitleDisplayMode(.inline)
    }
}
