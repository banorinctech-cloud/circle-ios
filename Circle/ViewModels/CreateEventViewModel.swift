import Foundation
import SwiftData

/// Form state + validation for the create/edit-event flow.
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
    /// Circles already invited when editing: shown as on and locked.
    var lockedCircleIDs: Set<UUID> = []
    var errorMessage: String?

    init() {}

    /// Pre-fills the form from an existing event.
    init(editing event: Event) {
        title = event.title
        details = event.details
        startsAt = event.startsAt
        endsAt = event.endsAt
        locationName = event.locationName
        let hasCoordinates = event.latitude != 0 || event.longitude != 0
        latitudeText = hasCoordinates ? String(event.latitude) : ""
        longitudeText = hasCoordinates ? String(event.longitude) : ""
        geofenceRadius = event.geofenceRadius
        plusOnesAllowed = event.plusOnesAllowed
        recurrence = event.recurrence
        let invited = Set(event.invites.compactMap { $0.circleGroup?.id })
        selectedCircleIDs = invited
        lockedCircleIDs = invited
    }

    var isValid: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && endsAt > startsAt
            && !selectedCircleIDs.isEmpty
    }

    /// Sets `errorMessage` and returns false when the form is invalid.
    private func validate() -> Bool {
        guard isValid else {
            if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                errorMessage = "Give your event a title."
            } else if selectedCircleIDs.isEmpty {
                errorMessage = "Invite at least one circle."
            } else {
                errorMessage = "The end time must be after the start time."
            }
            return false
        }
        return true
    }

    /// Persists the event plus one invite per selected circle.
    /// Returns the new event, or nil and sets `errorMessage`.
    func save(context: ModelContext) -> Event? {
        guard validate() else { return nil }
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
        addInvites(for: selectedCircleIDs, to: event, context: context)
        do {
            try context.save()
            return event
        } catch {
            errorMessage = "Couldn't save the event. Try again."
            return nil
        }
    }

    /// Applies the form to an EXISTING event (same id, RSVPs, chat, photos
    /// and costs stay untouched) and adds invites for newly selected
    /// circles. Already-invited circles are never removed here.
    /// Returns false and sets `errorMessage` on failure.
    func apply(to event: Event, context: ModelContext) -> Bool {
        guard validate() else { return false }
        event.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        event.details = details.trimmingCharacters(in: .whitespacesAndNewlines)
        event.startsAt = startsAt
        event.endsAt = endsAt
        event.locationName = locationName.trimmingCharacters(in: .whitespacesAndNewlines)
        event.latitude = Double(latitudeText) ?? 0
        event.longitude = Double(longitudeText) ?? 0
        event.geofenceRadius = geofenceRadius
        event.plusOnesAllowed = plusOnesAllowed
        event.recurrence = recurrence
        let alreadyInvited = Set(event.invites.compactMap { $0.circleGroup?.id })
        addInvites(for: selectedCircleIDs.subtracting(alreadyInvited), to: event, context: context)
        do {
            try context.save()
            return true
        } catch {
            errorMessage = "Couldn't save your changes. Try again."
            return false
        }
    }

    private func addInvites(for circleIDs: Set<UUID>, to event: Event, context: ModelContext) {
        for circleID in circleIDs {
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
    }

    /// Next top of the hour from now.
    private static func nextTopOfHour() -> Date {
        let cal = Calendar.current
        let components = cal.dateComponents([.year, .month, .day, .hour], from: Date())
        guard let hour = cal.date(from: components) else { return Date() }
        return cal.date(byAdding: .hour, value: 1, to: hour) ?? Date()
    }
}
