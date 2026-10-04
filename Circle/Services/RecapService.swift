import Foundation

/// v1 placeholder for automatic MP4 recap reels.
///
/// Planned implementation (v2): build an `AVMutableComposition` from the
/// event's photos (Ken Burns pan/zoom via `AVMutableVideoComposition`
/// layer instructions), mix in a licensed music track with `AVAudioMix`,
/// and export with `AVAssetExportSession` to a shareable `.mp4`.
///
/// The UI surfaces `statusText(for:)` so the feature has a home until
/// the exporter lands.
enum RecapService {
    static func statusText(for event: Event) -> String {
        if event.photos.isEmpty {
            return "Add photos to the album to unlock your recap reel."
        }
        return "Recap reels are coming soon — your \(event.photos.count) photos are saved and ready."
    }
}
