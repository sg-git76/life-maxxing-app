import AVFoundation
import ImageIO
import PlannerCore
import UIKit
import UniformTypeIdentifiers

/// A photo or video that is not part of a goal yet. Its file is temporary.
struct PendingMedia: Equatable {
    let url: URL
    let kind: MediaKind
    let seconds: Double?

    func discard() {
        try? FileManager.default.removeItem(at: url)
    }
}

enum MediaError: LocalizedError {
    case unreadable

    var errorDescription: String? { "That photo or video could not be read. Try another one." }
}

/// The app's own copies of photos and videos, so deleting one from Photos changes nothing here.
enum MediaStore {
    private static let largestPhotoSide = 2_400

    static var folder: URL {
        URL.applicationSupportDirectory.appending(path: "Media", directoryHint: .isDirectory)
    }

    static func url(for item: MediaItem) -> URL {
        folder.appending(path: item.fileName)
    }

    static func temporaryURL(extension pathExtension: String) -> URL {
        URL.temporaryDirectory.appending(path: "\(UUID().uuidString).\(pathExtension)")
    }

    /// Copies the file in. The temporary one stays until the goal is saved.
    static func keep(_ pending: PendingMedia, at date: Date) throws -> MediaItem {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let id = UUID()
        let fileName = "\(id.uuidString).\(pending.url.pathExtension.lowercased())"
        let destination = folder.appending(path: fileName)
        try FileManager.default.copyItem(at: pending.url, to: destination)
        let size = try destination.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        return MediaItem(
            id: id, fileName: fileName, kind: pending.kind, addedAt: date,
            seconds: pending.seconds, byteCount: size
        )
    }

    static func duplicate(_ item: MediaItem, at date: Date) throws -> MediaItem {
        try keep(PendingMedia(url: url(for: item), kind: item.kind, seconds: item.seconds), at: date)
    }

    static func delete(_ items: some Sequence<MediaItem>) {
        for item in items { try? FileManager.default.removeItem(at: url(for: item)) }
    }

    /// Moves restored files into place and returns the ones that are new here.
    /// A file that is already here, whole, is left alone. If anything fails, the new ones are taken out again.
    static func bringIn(_ items: Set<MediaItem>, from source: URL) throws -> [MediaItem] {
        let manager = FileManager.default
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        var added: [MediaItem] = []
        do {
            for item in items {
                let from = source.appending(path: item.fileName)
                let to = url(for: item)
                guard let size = byteCount(of: from), byteCount(of: to) != size else { continue }
                if manager.fileExists(atPath: to.path) {
                    _ = try manager.replaceItemAt(to, withItemAt: from)
                } else {
                    try manager.moveItem(at: from, to: to)
                    added.append(item)
                }
            }
        } catch {
            delete(added)
            throw error
        }
        return added
    }

    /// Nil when there is no such file.
    static func byteCount(of url: URL) -> Int? {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue
    }

    /// Files no goal uses, left behind when the app was closed before it could clear them.
    static func leftovers(keeping items: Set<MediaItem>) -> [URL] {
        let kept = Set(items.map(\.fileName))
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { !kept.contains($0.lastPathComponent) }
    }

    /// Saves a smaller JPEG, the right way up.
    static func photo(from data: Data) async throws -> PendingMedia {
        try await Task.detached(priority: .userInitiated) {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = scaled(source, to: largestPhotoSide) else { throw MediaError.unreadable }
            let url = temporaryURL(extension: "jpg")
            guard let destination = CGImageDestinationCreateWithURL(
                url as CFURL, UTType.jpeg.identifier as CFString, 1, nil
            ) else { throw MediaError.unreadable }
            CGImageDestinationAddImage(
                destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary
            )
            guard CGImageDestinationFinalize(destination) else { throw MediaError.unreadable }
            return PendingMedia(url: url, kind: .photo, seconds: nil)
        }.value
    }

    /// `url` must be a temporary file that belongs to this app.
    static func video(at url: URL) async throws -> PendingMedia {
        let length = try await AVURLAsset(url: url).load(.duration).seconds
        guard length.isFinite, length > 0 else { throw MediaError.unreadable }
        return PendingMedia(url: url, kind: .video, seconds: length)
    }

    static func thumbnail(of url: URL, kind: MediaKind, side: Int) async -> UIImage? {
        switch kind {
        case .photo:
            return await Task.detached(priority: .userInitiated) {
                CGImageSourceCreateWithURL(url as CFURL, nil)
                    .flatMap { scaled($0, to: side) }
                    .map { UIImage(cgImage: $0) }
            }.value
        case .video:
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: side, height: side)
            return (try? await generator.image(at: .zero)).map { UIImage(cgImage: $0.image) }
        }
    }

    private static func scaled(_ source: CGImageSource, to side: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: side,
        ] as CFDictionary)
    }
}
