import SwiftData
import SwiftUI

struct EventsListView: View {
    @EnvironmentObject private var supabase: SupabaseService
    @State private var selectedTab = 0

    var body: some View {
        NavigationStack {
            Group {
                if selectedTab == 0 {
                    UpcomingEventsView()
                } else {
                    PastEventsView()
                }
            }
            .refreshable {
                await supabase.syncNow()
            }
            .navigationTitle("Events")
            .navigationDestination(for: Event.self) { event in
                EventDetailView(event: event)
            }
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("Events", selection: $selectedTab) {
                        Text("Upcoming").tag(0)
                        Text("Past").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 220)
                }
            }
        }
    }
}

private struct UpcomingEventsView: View {
    @Query(sort: \Event.startsAt, order: .forward)
    private var events: [Event]

    var body: some View {
        EventRowList(events: events.filter { $0.endsAt >= Date.now }) {
            EmptyStateView(
                systemImage: "calendar.badge.plus",
                title: "No upcoming events",
                subtitle: "Tap Create to plan something with your circles."
            )
        }
    }
}

private struct PastEventsView: View {
    @Query(sort: \Event.startsAt, order: .reverse)
    private var events: [Event]

    var body: some View {
        EventRowList(events: events.filter { $0.endsAt < Date.now }) {
            EmptyStateView(
                systemImage: "calendar",
                title: "No past events",
                subtitle: "Your event history will show up here."
            )
        }
    }
}

private struct EventRowList<Empty: View>: View {
    let events: [Event]
    @ViewBuilder let empty: () -> Empty

    var body: some View {
        if events.isEmpty {
            empty()
        } else {
            List(events) { event in
                NavigationLink(value: event) {
                    EventRow(event: event)
                }
            }
            .listStyle(.plain)
        }
    }
}

struct EventRow: View {
    let event: Event

    var body: some View {
        HStack(spacing: 14) {
            VStack {
                Text(event.startsAt, format: .dateTime.day())
                    .font(.title2.bold())
                Text(event.startsAt, format: .dateTime.month(.abbreviated))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(width: 48)

            VStack(alignment: .leading, spacing: 3) {
                Text(event.title)
                    .font(.headline)
                if !event.locationName.isEmpty {
                    Label(event.locationName, systemImage: "mappin")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 6) {
                    if event.myRSVP != .none {
                        Label(event.myRSVP.label, systemImage: event.myRSVP.systemImage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let badge = event.recurrence.badge {
                        Label(badge, systemImage: "repeat")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if !event.attendees.isEmpty {
                        Label("\(event.attendees.count) checked in", systemImage: "person.fill.checkmark")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }
}
