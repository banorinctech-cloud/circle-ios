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
    var event: Event?

    init(
        id: UUID = UUID(),
        imageData: Data? = nil,
        caption: String = "",
        addedBy: String = "",
        addedAt: Date = Date(),
        event: Event? = nil
    ) {
        self.id = id
        self.imageData = imageData
        self.caption = caption
        self.addedBy = addedBy
        self.addedAt = addedAt
        self.event = event
    }
}
