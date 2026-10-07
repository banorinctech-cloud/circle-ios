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
    var event: Event?

    init(
        id: UUID = UUID(),
        imageData: Data? = nil,
        caption: String = "",
        addedBy: String = "",
        addedAt: Date = Date(),
        remoteURL: String? = nil,
        event: Event? = nil
    ) {
        self.id = id
        self.imageData = imageData
        self.caption = caption
        self.addedBy = addedBy
        self.addedAt = addedAt
        self.remoteURL = remoteURL
        self.event = event
    }
}
