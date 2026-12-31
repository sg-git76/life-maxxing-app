import Foundation
import PlannerStore

/// One copy of everything, kept inside the app. It is made before an update opens the data and before a
/// restore replaces it. iOS shares the storage of copied files, so it takes almost no extra space at first.
/// Deleting the app deletes it too.
enum SafetyCopy {
    enum Reason: String, Codable {
        case update, restore
    }

    struct Info: Codable {
        let createdAt: Date
        let reason: Reason
    }

    private static let openedBuildKey = "openedBuild"
    private static let isUnprovenKey = "safetyCopyIsUnproven"
    private static let storeName = "default.store"

    private static var folder: URL {
        URL.applicationSupportDirectory.appending(path: "SafetyCopy", directoryHint: .isDirectory)
    }
    private static var infoURL: URL { folder.appending(path: "info.json") }
    private static var mediaFolder: URL { folder.appending(path: "Media", directoryHint: .isDirectory) }

    private static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
    }

    /// Nil when there is no copy.
    static var info: Info? {
        (try? Data(contentsOf: infoURL)).flatMap { try? JSONDecoder().decode(Info.self, from: $0) }
    }

    // MARK: Updates

    /// Copies the data the first time a new build starts. If an update could not open the data, the copy
    /// from before it is kept, however many builds follow, until one of them works.
    static func prepareForUpdate() {
        let defaults = UserDefaults.standard
        guard defaults.string(forKey: openedBuildKey) != build, !defaults.bool(forKey: isUnprovenKey),
              FileManager.default.fileExists(atPath: PlannerContainer.storeURL.path) else { return }
        // A full phone must not stop the app from opening, so a failed copy is not an error here.
        guard (try? make(.update)) != nil else { return }
        defaults.set(true, forKey: isUnprovenKey)
    }

    static func updateSucceeded() {
        UserDefaults.standard.set(build, forKey: openedBuildKey)
        UserDefaults.standard.set(false, forKey: isUnprovenKey)
    }

    // MARK: Making and using a copy

    /// Replaces the earlier copy, but only once the new one is complete.
    static func make(_ reason: Reason) throws {
        let manager = FileManager.default
        let fresh = URL.applicationSupportDirectory.appending(path: "SafetyCopy.new", directoryHint: .isDirectory)
        try? manager.removeItem(at: fresh)
        do {
            try manager.createDirectory(at: fresh, withIntermediateDirectories: true)
            try copyStore(from: PlannerContainer.storeURL, to: fresh.appending(path: storeName))
            if manager.fileExists(atPath: MediaStore.folder.path) {
                try manager.copyItem(at: MediaStore.folder, to: fresh.appending(path: "Media"))
            }
            try JSONEncoder().encode(Info(createdAt: Date(), reason: reason))
                .write(to: fresh.appending(path: "info.json"))
            if manager.fileExists(atPath: folder.path) { try manager.removeItem(at: folder) }
            try manager.moveItem(at: fresh, to: folder)
        } catch {
            try? manager.removeItem(at: fresh)
            throw error
        }
    }

    /// Reads a copy of the copy, so the original stays as it was.
    @MainActor
    static func open(in workFolder: URL) throws -> RestoreCandidate {
        guard let info else { throw CocoaError(.fileReadNoSuchFile) }
        let manager = FileManager.default
        let store = workFolder.appending(path: storeName)
        try copyStore(from: folder.appending(path: storeName), to: store)
        let media = workFolder.appending(path: "Media", directoryHint: .isDirectory)
        if manager.fileExists(atPath: mediaFolder.path) {
            try manager.copyItem(at: mediaFolder, to: media)
        } else {
            try manager.createDirectory(at: media, withIntermediateDirectories: true)
        }
        let state = try PlannerRepository(container: PlannerContainer.open(at: store)).load()
        return RestoreCandidate(state: state, mediaFolder: media, createdAt: info.createdAt, isBackupFile: false)
    }

    static func delete() throws {
        try FileManager.default.removeItem(at: folder)
    }

    /// The space deleting the copy would free: files that are no longer in the app itself.
    static var extraBytes: Int {
        let files = (try? FileManager.default.contentsOfDirectory(at: mediaFolder, includingPropertiesForKeys: nil)) ?? []
        return files.reduce(0) { total, file in
            let original = MediaStore.folder.appending(path: file.lastPathComponent)
            guard !FileManager.default.fileExists(atPath: original.path) else { return total }
            return total + (MediaStore.byteCount(of: file) ?? 0)
        }
    }

    /// The database is up to three files. The second holds the newest changes.
    private static func copyStore(from source: URL, to target: URL) throws {
        let manager = FileManager.default
        try manager.copyItem(at: source, to: target)
        for suffix in ["-wal", "-shm"] where manager.fileExists(atPath: source.path + suffix) {
            try manager.copyItem(atPath: source.path + suffix, toPath: target.path + suffix)
        }
    }
}
