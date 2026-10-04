import Foundation

/// RSVP response. `.none` means no response yet.
enum RSVPStatus: String, Codable, CaseIterable, Identifiable {
    case none
    case going
    case maybe
    case declined

    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: return "No response"
        case .going: return "Going"
        case .maybe: return "Maybe"
        case .declined: return "Can't go"
        }
    }

    var systemImage: String {
        switch self {
        case .none: return "questionmark.circle"
        case .going: return "checkmark.circle.fill"
        case .maybe: return "questionmark.circle.fill"
        case .declined: return "xmark.circle.fill"
        }
    }
}

/// Simple recurrence rule stored on the event.
/// v1: informational (badge + label). Series expansion is future work.
enum Recurrence: String, Codable, CaseIterable, Identifiable {
    case none
    case daily
    case weekly
    case monthly

    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: return "Does not repeat"
        case .daily: return "Daily"
        case .weekly: return "Weekly"
        case .monthly: return "Monthly"
        }
    }

    var badge: String? {
        switch self {
        case .none: return nil
        case .daily: return "Repeats daily"
        case .weekly: return "Repeats weekly"
        case .monthly: return "Repeats monthly"
        }
    }
}

/// How an attendee's presence was verified.
enum CheckInMethod: String, Codable, CaseIterable, Identifiable {
    case qr
    case geofence
    case manual

    var id: String { rawValue }

    var label: String {
        switch self {
        case .qr: return "QR scan"
        case .geofence: return "Location"
        case .manual: return "Manual"
        }
    }

    var systemImage: String {
        switch self {
        case .qr: return "qrcode"
        case .geofence: return "location.fill"
        case .manual: return "hand.tap.fill"
        }
    }
}
