import CryptoKit
import Foundation
import PlannerCore

public enum BackupError: LocalizedError, Equatable {
    case notABackup
    case newerVersion
    case damaged
    case fileChanged(String)

    public var errorDescription: String? {
        switch self {
        case .notABackup: return "This is not a Life-Maxxing backup."
        case .newerVersion: return "This backup was made by a newer version of the app. Install that version first."
        case .damaged: return "This backup is damaged or incomplete, so nothing was changed. Try another copy of it."
        case .fileChanged(let name): return "\(name) changed while the backup was being made. Try again."
        }
    }
}

/// Everything in a backup except the photo and video files themselves.
public struct BackupManifest: Codable, Sendable {
    public struct Mark: Codable, Sendable {
        public let taskID: UUID
        public let day: Day
        public let mark: OccurrenceMark
    }

    public struct File: Codable, Sendable {
        public let name: String
        public let byteCount: Int

        public init(name: String, byteCount: Int) {
            self.name = name
            self.byteCount = byteCount
        }
    }

    /// Raise this when an older app could no longer read the file correctly.
    public static let currentVersion = 1

    public let version: Int
    public let createdAt: Date
    public let tasks: [PlannedTask]
    public let marks: [Mark]
    public let goals: [Goal]
    /// In the order they follow in the backup.
    public let files: [File]

    public init(state: PlannerState, createdAt: Date, files: [File]) {
        version = Self.currentVersion
        self.createdAt = createdAt
        tasks = Array(state.tasks.values)
        marks = state.marks.map { Mark(taskID: $0.key.taskID, day: $0.key.day, mark: $0.value) }
        goals = Array(state.goals.values)
        self.files = files
    }

    public var state: PlannerState {
        PlannerState(
            tasks: tasks,
            marks: Dictionary(
                marks.map { (OccurrenceKey(taskID: $0.taskID, day: $0.day), $0.mark) },
                uniquingKeysWith: { _, last in last }
            ),
            goals: goals
        )
    }
}

/// One file: a heading, the length of the manifest, the manifest, then every photo and video.
/// A SHA-256 checksum follows the manifest and each file. Large files are never held in memory whole.
public enum BackupFile {
    private struct VersionOnly: Decodable {
        let version: Int
    }

    private static let heading = Data("LIFEMAXXING-BACKUP\n".utf8)
    private static let lengthSize = 8
    private static let checksumSize = 32
    private static let chunkSize = 1 << 20

    /// `progress` goes from 0 to 1.
    public static func write(
        _ manifest: BackupManifest, mediaFolder: URL, to url: URL, progress: (Double) -> Void = { _ in }
    ) throws {
        let body = try JSONEncoder().encode(manifest)
        try Data().write(to: url)
        let output = try FileHandle(forWritingTo: url)
        defer { try? output.close() }

        try output.write(contentsOf: heading)
        var length = UInt64(body.count).bigEndian
        try output.write(contentsOf: withUnsafeBytes(of: &length) { Data($0) })
        try output.write(contentsOf: body)
        try output.write(contentsOf: Data(SHA256.hash(data: body)))

        let total = max(1, manifest.files.reduce(0) { $0 + $1.byteCount })
        var written = 0
        for file in manifest.files {
            let input = try FileHandle(forReadingFrom: mediaFolder.appending(path: file.name))
            defer { try? input.close() }
            do {
                try copy(file.byteCount, from: input, to: output) {
                    written += $0
                    progress(Double(written) / Double(total))
                }
            } catch BackupError.damaged {
                throw BackupError.fileChanged(file.name)
            }
        }
        try output.synchronize()
    }

    /// Checks the whole backup and copies its photos and videos into `folder`, which must be empty.
    public static func read(
        from url: URL, mediaTo folder: URL, progress: (Double) -> Void = { _ in }
    ) throws -> BackupManifest {
        let input = try FileHandle(forReadingFrom: url)
        defer { try? input.close() }
        let size = try input.seekToEnd()
        try input.seek(toOffset: 0)

        guard size >= UInt64(heading.count + lengthSize + checksumSize),
              try exactly(heading.count, from: input) == heading else { throw BackupError.notABackup }
        let length = try exactly(lengthSize, from: input).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        let afterLength = size - UInt64(heading.count + lengthSize + checksumSize)
        guard length <= afterLength else { throw BackupError.damaged }

        let body = try exactly(Int(length), from: input)
        guard try exactly(checksumSize, from: input) == Data(SHA256.hash(data: body)) else { throw BackupError.damaged }
        guard let version = try? JSONDecoder().decode(VersionOnly.self, from: body).version else {
            throw BackupError.damaged
        }
        guard version <= BackupManifest.currentVersion else { throw BackupError.newerVersion }
        guard let manifest = try? JSONDecoder().decode(BackupManifest.self, from: body) else {
            throw BackupError.damaged
        }

        // Names become paths, so only plain file names are allowed.
        let names = manifest.files.map(\.name) + manifest.goals.flatMap(\.media).map(\.fileName)
        guard names.allSatisfy(isPlainName), Set(manifest.files.map(\.name)).count == manifest.files.count,
              manifest.files.allSatisfy({ $0.byteCount >= 0 && UInt64($0.byteCount) <= afterLength }) else {
            throw BackupError.damaged
        }
        let expected = manifest.files.reduce(UInt64(0)) { $0 + UInt64($1.byteCount + checksumSize) }
        guard expected == afterLength - length else { throw BackupError.damaged }

        var read = 0
        for file in manifest.files {
            let target = folder.appending(path: file.name)
            try Data().write(to: target)
            let output = try FileHandle(forWritingTo: target)
            defer { try? output.close() }
            let checksum = try copyWithoutChecksum(file.byteCount, from: input, to: output) {
                read += $0
                progress(Double(read) / Double(max(1, expected)))
            }
            guard try exactly(checksumSize, from: input) == checksum else { throw BackupError.damaged }
        }
        return manifest
    }

    private static func isPlainName(_ name: String) -> Bool {
        !name.isEmpty && !name.hasPrefix(".") && !name.contains("/") && !name.contains("\0")
    }

    private static func copy(
        _ count: Int, from input: FileHandle, to output: FileHandle, onChunk: (Int) -> Void
    ) throws {
        let checksum = try copyWithoutChecksum(count, from: input, to: output, onChunk: onChunk)
        try output.write(contentsOf: checksum)
    }

    /// Returns the checksum of what was copied.
    private static func copyWithoutChecksum(
        _ count: Int, from input: FileHandle, to output: FileHandle, onChunk: (Int) -> Void
    ) throws -> Data {
        var hasher = SHA256()
        var left = count
        while left > 0 {
            // Without a pool, every chunk would stay in memory until the end.
            try autoreleasepool {
                let chunk = try exactly(min(left, chunkSize), from: input)
                hasher.update(data: chunk)
                try output.write(contentsOf: chunk)
                left -= chunk.count
                onChunk(chunk.count)
            }
        }
        return Data(hasher.finalize())
    }

    private static func exactly(_ count: Int, from input: FileHandle) throws -> Data {
        var data = Data()
        while data.count < count {
            guard let more = try input.read(upToCount: count - data.count), !more.isEmpty else {
                throw BackupError.damaged
            }
            data.append(more)
        }
        return data
    }
}
