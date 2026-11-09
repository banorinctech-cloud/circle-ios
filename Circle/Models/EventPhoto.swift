import Foundation
import SwiftData

/// A photo in an event's shared album.
@Model
final class EventPhoto {
    @Attribute(.unique) var id: UUID
    @Attribute(.externalStorage) var imageData: Data?
    var caption: String
    var addedBy: String
    var addedAt: Date
    /// Public URL after the photo is shared (nil = local-only, not yet uploaded).
    var remoteURL: String?
    /// Server-side uploader (event_photos.added_by_user_id). Drives the
    /// client-side photo-delete gate: the uploader may delete their own
    /// photo even when they can't manage the event.
    var addedByUserId: UUID?
    var event: Event?

    init(
        id: UUID = UUID(),
        imageData: Data? = nil,
        caption: String = "",
        addedBy: String = "",
        addedByUserId: UUID? = nil,
        addedAt: Date = Date(),
        remoteURL: String? = nil,
        event: Event? = nil
    ) {
        self.id = id
        self.imageData = imageData
        self.caption = caption
        self.addedBy = addedBy
        self.addedByUserId = addedByUserId
        self.addedAt = addedAt
        self.remoteURL = remoteURL
        self.event = event
    }
}
