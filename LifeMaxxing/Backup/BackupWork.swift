import Foundation
import PlannerCore
import PlannerStore

/// A checked backup, unpacked and ready to replace what is in the app.
struct RestoreCandidate: Identifiable {
    let id = UUID()
    let state: PlannerState
    let mediaFolder: URL
    let createdAt: Date
    /// False for the safety copy inside the app.
    let isBackupFile: Bool

    /// Photos and videos its goals mention but it does not contain.
    var missingCount: Int {
        state.media.filter { MediaStore.byteCount(of: mediaFolder.appending(path: $0.fileName)) == nil }.count
    }
}

struct FinishedExport {
    let url: URL
    let createdAt: Date
    /// Photos and videos that were already missing from the app.
    let missingCount: Int
}

enum BackupWork {
    static let fileExtension = "lifemaxxing"

    private static var folder: URL {
        URL.temporaryDirectory.appending(path: "Backup", directoryHint: .isDirectory)
    }

    static func clear() {
        try? FileManager.default.removeItem(at: folder)
    }

    /// An empty folder. Anything left from the last time is removed.
    static func freshFolder() throws -> URL {
        clear()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    static func export(
        _ state: PlannerState, at date: Date, day: Day, progress: @escaping @Sendable (Double) -> Void
    ) async throws -> FinishedExport {
        try await Task.detached(priority: .userInitiated) {
            let target = try freshFolder().appending(path: "Life-Maxxing \(day.key).\(fileExtension)")
            let names = Set(state.media.map(\.fileName)).sorted()
            let files = names.compactMap { name in
                MediaStore.byteCount(of: MediaStore.folder.appending(path: name))
                    .map { BackupManifest.File(name: name, byteCount: $0) }
            }
            do {
                try BackupFile.write(
                    BackupManifest(state: state, createdAt: date, files: files),
                    mediaFolder: MediaStore.folder, to: target, progress: progress
                )
            } catch {
                clear()
                throw error
            }
            return FinishedExport(url: target, createdAt: date, missingCount: names.count - files.count)
        }.value
    }

    static func open(
        _ url: URL, progress: @escaping @Sendable (Double) -> Void
    ) async throws -> RestoreCandidate {
        try await Task.detached(priority: .userInitiated) {
            let isScoped = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            let media = try freshFolder().appending(path: "Media", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: media, withIntermediateDirectories: true)

            // Coordinating makes iCloud Drive download the file first if it is not on the phone.
            var coordinationError: NSError?
            var result: Result<BackupManifest, Error>?
            NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { url in
                result = Result { try BackupFile.read(from: url, mediaTo: media, progress: progress) }
            }
            do {
                guard let result else { throw (coordinationError as Error?) ?? CocoaError(.fileReadUnknown) }
                let manifest = try result.get()
                return RestoreCandidate(
                    state: manifest.state, mediaFolder: media, createdAt: manifest.createdAt, isBackupFile: true
                )
            } catch {
                clear()
                throw error
            }
        }.value
    }
}
