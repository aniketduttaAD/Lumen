import Foundation

struct AppliedRecord: Codable, Equatable {
    var assetID: String
    var title: String
    var sourcePath: String
    var appliedAt: Date
    var desktop: Bool
    var lockScreen: Bool

    init(
        assetID: String,
        title: String,
        sourcePath: String,
        appliedAt: Date,
        desktop: Bool,
        lockScreen: Bool
    ) {
        self.assetID = assetID
        self.title = title
        self.sourcePath = sourcePath
        self.appliedAt = appliedAt
        self.desktop = desktop
        self.lockScreen = lockScreen
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        assetID = try container.decode(String.self, forKey: .assetID)
        title = try container.decode(String.self, forKey: .title)
        sourcePath = try container.decode(String.self, forKey: .sourcePath)
        appliedAt = try container.decode(Date.self, forKey: .appliedAt)
        desktop = try container.decodeIfPresent(Bool.self, forKey: .desktop) ?? true
        lockScreen = try container.decodeIfPresent(Bool.self, forKey: .lockScreen) ?? true
    }
}

enum BackupStore {
    static var rootURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Lumen", isDirectory: true)
    }

    static var backupsURL: URL {
        rootURL.appendingPathComponent("Backups", isDirectory: true)
    }

    static var appliedURL: URL {
        rootURL.appendingPathComponent("Applied", isDirectory: true)
    }

    static var originalEntriesURL: URL {
        backupsURL.appendingPathComponent("original-entries.json")
    }

    static var originalIndexURL: URL {
        backupsURL.appendingPathComponent("original-Index.plist")
    }

    static var appliedRecordURL: URL {
        backupsURL.appendingPathComponent("applied.json")
    }

    static var persistedVideoURL: URL {
        appliedURL.appendingPathComponent("lock.mov")
    }

    /// Legacy path from older overlay builds; no longer used for playback.
    static var persistedDesktopVideoURL: URL {
        appliedURL.appendingPathComponent("desktop.mov")
    }

    static var persistedDesktopURL: URL {
        appliedURL.appendingPathComponent("desktop.png")
    }

    static var persistedThumbnailURL: URL {
        appliedURL.appendingPathComponent("thumbnail.png")
    }

    static var hasOriginalBackup: Bool {
        FileManager.default.fileExists(atPath: originalEntriesURL.path)
            && FileManager.default.fileExists(atPath: originalIndexURL.path)
    }

    static var hasPersistedMedia: Bool {
        FileManager.default.fileExists(atPath: persistedVideoURL.path)
            && FileManager.default.fileExists(atPath: persistedThumbnailURL.path)
    }

    static func prepareDirectories() throws {
        migrateLegacySupportFolderIfNeeded()
        try FileManager.default.createDirectory(
            at: backupsURL,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        try FileManager.default.createDirectory(
            at: appliedURL,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
    }

    static func captureOriginalsIfNeeded(entries: URL, index: URL) throws {
        try prepareDirectories()
        if !FileManager.default.fileExists(atPath: originalEntriesURL.path) {
            try FileManager.default.copyItem(at: entries, to: originalEntriesURL)
        }
        if !FileManager.default.fileExists(atPath: originalIndexURL.path) {
            try FileManager.default.copyItem(at: index, to: originalIndexURL)
        }
    }

    static func saveApplied(_ record: AppliedRecord) throws {
        try prepareDirectories()
        let data = try JSONEncoder().encode(record)
        try data.write(to: appliedRecordURL, options: .atomic)
    }

    static func savePersistedMedia(video: URL, thumbnail: URL, desktop: URL) throws {
        try prepareDirectories()
        try AtomicFile.copy(from: video, to: persistedVideoURL)
        try AtomicFile.copy(from: thumbnail, to: persistedThumbnailURL)
        try AtomicFile.copy(from: desktop, to: persistedDesktopURL)
        // Drop legacy overlay asset if present — Desktop plays via Aerials only.
        try? FileManager.default.removeItem(at: persistedDesktopVideoURL)
    }

    static func loadApplied() -> AppliedRecord? {
        migrateLegacySupportFolderIfNeeded()
        guard let data = try? Data(contentsOf: appliedRecordURL) else {
            return nil
        }
        return try? JSONDecoder().decode(AppliedRecord.self, from: data)
    }

    static func clearApplied() {
        try? FileManager.default.removeItem(at: appliedRecordURL)
        try? FileManager.default.removeItem(at: appliedURL)
    }

    private static func migrateLegacySupportFolderIfNeeded() {
        guard !FileManager.default.fileExists(atPath: rootURL.path) else { return }
        let home = FileManager.default.homeDirectoryForCurrentUser
        let legacyFolders = [
            home.appendingPathComponent("Library/Application Support/LoopLock", isDirectory: true),
            home.appendingPathComponent("Library/Application Support/VideoLock", isDirectory: true)
        ]
        for legacy in legacyFolders where FileManager.default.fileExists(atPath: legacy.path) {
            try? FileManager.default.moveItem(at: legacy, to: rootURL)
            return
        }
    }
}
