import Foundation
import SwiftData

/// Form state + validation for the create-event flow.
@Observable
final class CreateEventViewModel {
    var title = ""
    var details = ""
    var startsAt: Date = CreateEventViewModel.nextTopOfHour()
    var endsAt: Date = CreateEventViewModel.nextTopOfHour().addingTimeInterval(3 * 3600)
    var locationName = ""
    var latitudeText = ""
    var longitudeText = ""
    var geofenceRadius = 100.0
    var plusOnesAllowed = true
    var recurrence: Recurrence = .none
    var selectedCircleIDs: Set<UUID> = []
    var errorMessage: String?

    var isValid: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && endsAt > startsAt
            && !selectedCircleIDs.isEmpty
    }

    /// Persists the event plus one invite per selected circle.
    /// Returns the new event, or nil and sets `errorMessage`.
    func save(context: ModelContext) -> Event? {
        guard isValid else {
            if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                errorMessage = "Give your event a title."
            } else if selectedCircleIDs.isEmpty {
                errorMessage = "Invite at least one circle."
            } else {
                errorMessage = "The end time must be after the start time."
            }
            return nil
        }
        let latitude = Double(latitudeText) ?? 0
        let longitude = Double(longitudeText) ?? 0
        let event = Event(
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            details: details.trimmingCharacters(in: .whitespacesAndNewlines),
            startsAt: startsAt,
            endsAt: endsAt,
            locationName: locationName.trimmingCharacters(in: .whitespacesAndNewlines),
            latitude: latitude,
            longitude: longitude,
            geofenceRadius: geofenceRadius,
            plusOnesAllowed: plusOnesAllowed,
            recurrence: recurrence
        )
        context.insert(event)
        for circleID in selectedCircleIDs {
            let id = circleID
            let descriptor = FetchDescriptor<CircleGroup>(
                predicate: #Predicate { $0.id == id }
            )
            if let circle = try? context.fetch(descriptor).first {
                let invite = EventInvite(event: event, circleGroup: circle)
                context.insert(invite)
                event.invites.append(invite)
            }
        }
        do {
            try context.save()
            return event
        } catch {
            errorMessage = "Couldn't save the event. Try again."
            return nil
        }
    }
    /// Next top of the hour from now.
    private static func nextTopOfHour() -> Date {
        let cal = Calendar.current
        let components = cal.dateComponents([.year, .month, .day, .hour], from: Date())
        guard let hour = cal.date(from: components) else { return Date() }
        return cal.date(byAdding: .hour, value: 1, to: hour) ?? Date()
    }
}
