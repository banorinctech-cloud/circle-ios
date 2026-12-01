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
    /// Stored copy of event?.id. The album's @Query used to filter on the
    /// relationship (`$0.event?.id == eventID`), a block predicate SwiftData
    /// cannot translate to SQL — it fetched the whole table and scanned it
    /// in memory on the main thread, which tripped the iOS scene-update
    /// watchdog (0x8BADF00D) on older iPads (Dec 1, 2026). Equality on this
    /// plain attribute translates to SQL. Rows written before this column
    /// existed are repaired by backfillChildForeignKeys() in start().
    var eventId: UUID = UUID()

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
        self.eventId = event?.id ?? UUID()
    }
}
