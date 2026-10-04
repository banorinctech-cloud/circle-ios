import PhotosUI
import SwiftData
import SwiftUI

struct EventAlbumView: View {
    let event: Event

    @Query private var photos: [EventPhoto]
    @Environment(\.modelContext) private var modelContext
    @AppStorage("circle.displayName") private var displayName = "You"

    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showingPicker = false
    @State private var selectedPhoto: EventPhoto?

    private let columns = [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]

    init(event: Event) {
        self.event = event
        let eventID = event.id
        _photos = Query(
            filter: #Predicate<EventPhoto> { $0.event?.id == eventID },
            sort: \EventPhoto.addedAt,
            order: .reverse
        )
    }

    var body: some View {
        Group {
            if photos.isEmpty {
                EmptyStateView(
                    systemImage: "photo.on.rectangle",
                    title: "No photos yet",
                    subtitle: "Everyone at the event shares to this album."
                )
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 3) {
                        ForEach(photos) { photo in
                            Button {
                                selectedPhoto = photo
                            } label: {
                                AlbumThumbnail(photo: photo)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Shared Album")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showingPicker = true
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .photosPicker(
            isPresented: $showingPicker,
            selection: $pickerItems,
            matching: .images,
            photoLibrary: .shared()
        )
        .onChange(of: pickerItems) { _, items in
            addPhotos(from: items)
            pickerItems = []
        }
        .sheet(item: $selectedPhoto) { photo in
            PhotoDetailView(photo: photo)
        }
    }

    private func addPhotos(from items: [PhotosPickerItem]) {
        for item in items {
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
                await MainActor.run {
                    let photo = EventPhoto(imageData: data, addedBy: displayName, event: event)
                    modelContext.insert(photo)
                    event.photos.append(photo)
                    try? modelContext.save()
                }
            }
        }
    }
}

private struct AlbumThumbnail: View {
    let photo: EventPhoto

    var body: some View {
        Group {
            if let data = photo.imageData, let uiImage = UIImage(data: data) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
            } else {
                Color.secondary.opacity(0.2)
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity)
        .aspectRatio(1, contentMode: .fill)
        .clipped()
    }
}

private struct PhotoDetailView: View {
    let photo: EventPhoto
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack {
                if let data = photo.imageData, let uiImage = UIImage(data: data) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFit()
                }
                Text("Added by \(photo.addedBy) · \(photo.addedAt, style: .date)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding()
                Spacer()
            }
            .navigationTitle("Photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .destructiveAction) {
                    Button("Delete", role: .destructive) {
                        modelContext.delete(photo)
                        try? modelContext.save()
                        dismiss()
                    }
                }
            }
        }
    }
}
