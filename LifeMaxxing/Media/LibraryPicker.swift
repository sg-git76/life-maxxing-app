import CoreTransferable
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Chooses from Photos. Apple's picker shares only what is chosen, so it needs no permission.
struct LibraryPicker: View {
    let title: String
    let filter: PHPickerFilter
    let onPick: (PendingMedia) -> Void
    let onError: (String) -> Void

    @State private var item: PhotosPickerItem?
    @State private var isLoading = false

    var body: some View {
        PhotosPicker(selection: $item, matching: filter) {
            HStack {
                Label(title, systemImage: "photo.on.rectangle")
                if isLoading {
                    Spacer()
                    ProgressView()
                }
            }
        }
        .disabled(isLoading)
        .onChange(of: item) { _, new in
            guard let new else { return }
            isLoading = true
            Task {
                do {
                    onPick(try await Self.load(new))
                } catch {
                    onError(error.localizedDescription)
                }
                isLoading = false
                item = nil
            }
        }
    }

    private static func load(_ item: PhotosPickerItem) async throws -> PendingMedia {
        if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
            guard let movie = try await item.loadTransferable(type: PickedMovie.self) else { throw MediaError.unreadable }
            return try await MediaStore.video(at: movie.url)
        }
        guard let data = try await item.loadTransferable(type: Data.self) else { throw MediaError.unreadable }
        return try await MediaStore.photo(from: data)
    }
}

private struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            // The received file disappears after this, so take a copy.
            let type = received.file.pathExtension
            let url = MediaStore.temporaryURL(extension: type.isEmpty ? "mov" : type)
            try FileManager.default.copyItem(at: received.file, to: url)
            return PickedMovie(url: url)
        }
    }
}
