import PhotosUI
import SwiftData
import SwiftUI

struct EventAlbumView: View {
    let event: Event

    @Query private var photos: [EventPhoto]
    @EnvironmentObject private var supabase: SupabaseService

    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showingPicker = false
    @State private var selectedPhoto: EventPhoto?
    @State private var photoSubscription: SupabaseRealtime.Subscription?
    @State private var uploadingCount = 0
    @State private var uploadError: String?

    private let columns = [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]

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
                    LazyVGrid(columns: columns, spacing: 6) {
                        ForEach(photos) { photo in
                            Button {
                                selectedPhoto = photo
                            } label: {
                                AlbumThumbnail(photo: photo)
                            }
                        }
                    }
                    .padding(.top, 8)
                }
            }
        }
        .navigationTitle("Shared Album")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color(.systemBackground), for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                ZStack {
                    Button {
                        showingPicker = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    if uploadingCount > 0 {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
            }
        }
        .alert("Couldn't share photos", isPresented: .constant(uploadError != nil)) {
            Button("OK") { uploadError = nil }
        } message: {
            Text(uploadError ?? "")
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
        .task {
            await supabase.pullEventPhotos(eventId: event.id)
            photoSubscription = await supabase.subscribeEventPhotos(eventId: event.id)
        }
        .onDisappear {
            if let sub = photoSubscription {
                Task { await supabase.unsubscribe(sub) }
                photoSubscription = nil
            }
        }
    }

    private func addPhotos(from items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        uploadingCount += items.count
        uploadError = nil
        for item in items {
            Task {
                defer {
                    uploadingCount -= 1
                }
                guard let data = try? await item.loadTransferable(type: Data.self) else {
                    uploadError = "Couldn't read one of the photos. Try again."
                    return
                }
                // shareEventPhoto returns nil when the upload or metadata
                // write failed — surface it instead of leaving the user
                // wondering why the grid never updated.
                if await supabase.shareEventPhoto(data, event: event) == nil {
                    uploadError = "Couldn't share a photo. Check your connection and try again."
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
            } else if let urlString = photo.remoteURL, let url = URL(string: urlString) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        Color.secondary.opacity(0.2)
                    }
                }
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
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var supabase: SupabaseService

    var body: some View {
        NavigationStack {
            VStack {
                if let data = photo.imageData, let uiImage = UIImage(data: data) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFit()
                } else if let urlString = photo.remoteURL, let url = URL(string: urlString) {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFit()
                        default:
                            ProgressView()
                        }
                    }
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
                    // photos_delete allows the uploader or an event
                    // manager. Anyone else would delete locally and watch
                    // the photo come back on the next pull.
                    if supabase.canDeletePhoto(photo) {
                        Button("Delete", role: .destructive) {
                            let doomed = photo
                            dismiss()
                            Task { await supabase.deleteEventPhoto(doomed) }
                        }
                    }
                }
            }
        }
    }
}
