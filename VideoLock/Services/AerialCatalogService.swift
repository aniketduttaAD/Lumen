import Foundation

enum AerialCatalogService {
    static var wallpaperRootURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/com.apple.wallpaper", isDirectory: true)
    }

    static var aerialsURL: URL {
        wallpaperRootURL.appendingPathComponent("aerials", isDirectory: true)
    }

    static var manifestURL: URL {
        aerialsURL.appendingPathComponent("manifest/entries.json")
    }

    static var videosURL: URL {
        aerialsURL.appendingPathComponent("videos", isDirectory: true)
    }

    static var thumbnailsURL: URL {
        aerialsURL.appendingPathComponent("thumbnails", isDirectory: true)
    }

    static var indexURL: URL {
        wallpaperRootURL.appendingPathComponent("Store/Index.plist")
    }

    static var videoFileURL: URL {
        videosURL.appendingPathComponent("\(VideoLockIDs.assetID).mov")
    }

    static var tsaVideoFileURL: URL {
        videosURL.appendingPathComponent("\(VideoLockIDs.assetID)-240fps-TSA.mov")
    }

    static var thumbnailFileURL: URL {
        thumbnailsURL.appendingPathComponent("\(VideoLockIDs.assetID).png")
    }

    static var catalogExists: Bool {
        FileManager.default.fileExists(atPath: manifestURL.path)
            && FileManager.default.fileExists(atPath: indexURL.path)
    }

    static var hasInstalledAsset: Bool {
        guard catalogExists, FileManager.default.fileExists(atPath: videoFileURL.path) else {
            return false
        }
        guard let manifest = try? loadManifest() else {
            return false
        }
        return ownsAsset(in: manifest)
    }

    static var installedVideoMatchesPersisted: Bool {
        guard FileManager.default.fileExists(atPath: videoFileURL.path),
              FileManager.default.fileExists(atPath: BackupStore.persistedVideoURL.path) else {
            return false
        }
        let installed = (try? videoFileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? -1
        let persisted = (try? BackupStore.persistedVideoURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? -2
        return installed == persisted && installed > 0
    }

    static var hasOfficialAppleAsset: Bool { true }

    static func loadManifest() throws -> [String: Any] {
        let data = try Data(contentsOf: manifestURL)
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw VideoLockError.catalogWriteFailed("The Aerial catalog is not valid JSON.")
        }
        return object
    }

    static func installAsset(title: String, videoURL: URL, thumbnailURL: URL) throws {
        guard catalogExists else { throw VideoLockError.catalogMissing }

        try FileManager.default.createDirectory(at: videosURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: thumbnailsURL, withIntermediateDirectories: true)
        AtomicFile.stripProtectionAttributes(at: videosURL)
        AtomicFile.stripProtectionAttributes(at: thumbnailsURL)
        AtomicFile.stripProtectionAttributes(at: manifestURL.deletingLastPathComponent())
        unlockInstalledFiles()

        do {
            try AtomicFile.copy(from: videoURL, to: videoFileURL)
            MovieFastStart.optimizeInPlaceSync(videoFileURL)
            try? FileManager.default.removeItem(at: tsaVideoFileURL)
            try FileManager.default.copyItem(at: videoFileURL, to: tsaVideoFileURL)
            // Do not set uchg — WallpaperAerialsExtension has failed to open
            // immutable movies and then sits on the preview still.
        } catch {
            throw VideoLockError.catalogWriteFailed("Could not copy the video into the wallpaper folder. \(error.localizedDescription)")
        }
        do {
            try AtomicFile.copy(from: thumbnailURL, to: thumbnailFileURL)
        } catch {
            throw VideoLockError.catalogWriteFailed("Could not copy the thumbnail into the wallpaper folder. \(error.localizedDescription)")
        }
        cleanupLegacyFiles()

        var manifest = try loadManifest()
        var assets = manifest["assets"] as? [[String: Any]] ?? []
        var categories = manifest["categories"] as? [[String: Any]] ?? []

        assets.removeAll { asset in
            VideoLockIDs.legacyAssetIDs.contains(asset["id"] as? String ?? "")
        }
        upsertPatchedOfficialAsset(
            &assets,
            title: title,
            videoURL: videoFileURL,
            thumbnailURL: thumbnailFileURL
        )
        categories.removeAll { isVideoLockCategory($0) }
        categories.insert(categoryRecord(thumbnailURL: thumbnailFileURL), at: 0)

        manifest["assets"] = assets
        manifest["categories"] = categories
        try writeManifest(manifest)
    }

    static func removeInstalledAsset() throws {
        guard catalogExists else { throw VideoLockError.catalogMissing }

        var manifest = try loadManifest()
        var assets = manifest["assets"] as? [[String: Any]] ?? []
        var categories = manifest["categories"] as? [[String: Any]] ?? []
        restoreOfficialAsset(&assets)
        assets.removeAll { asset in
            VideoLockIDs.legacyAssetIDs.contains(asset["id"] as? String ?? "")
        }
        categories.removeAll { isVideoLockCategory($0) }
        manifest["assets"] = assets
        manifest["categories"] = categories
        try writeManifest(manifest)

        unlockInstalledFiles()
        try? FileManager.default.removeItem(at: videoFileURL)
        try? FileManager.default.removeItem(at: tsaVideoFileURL)
        try? FileManager.default.removeItem(at: thumbnailFileURL)
        cleanupLegacyFiles()
    }

    private static func cleanupLegacyFiles() {
        for leftover in VideoLockIDs.legacyAssetIDs {
            let urls = [
                videosURL.appendingPathComponent("\(leftover).mov"),
                videosURL.appendingPathComponent("\(leftover)-240fps-TSA.mov"),
                thumbnailsURL.appendingPathComponent("\(leftover).png")
            ]
            for url in urls {
                try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: url.path)
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    private static func unlockInstalledFiles() {
        for url in [videoFileURL, tsaVideoFileURL] {
            try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: url.path)
        }
    }

    private static func upsertPatchedOfficialAsset(
        _ assets: inout [[String: Any]],
        title: String,
        videoURL: URL,
        thumbnailURL: URL
    ) {
        // Replace the whole record — merging Apple's Golden Gate entry left
        // shotID=GG_A_SUNSET and the extension sat on the preview still.
        let asset = assetRecord(title: title, videoURL: videoURL, thumbnailURL: thumbnailURL)
        if let index = assets.firstIndex(where: { $0["id"] as? String == VideoLockIDs.assetID }) {
            assets[index] = asset
        } else {
            assets.insert(asset, at: 0)
        }
    }

    private static func restoreOfficialAsset(_ assets: inout [[String: Any]]) {
        guard let original = systemAsset(id: VideoLockIDs.assetID) else {
            assets.removeAll { $0["id"] as? String == VideoLockIDs.assetID }
            return
        }
        if let index = assets.firstIndex(where: { $0["id"] as? String == VideoLockIDs.assetID }) {
            assets[index] = original
        } else {
            assets.append(original)
        }
    }

    private static func systemAsset(id: String) -> [String: Any]? {
        guard let data = try? Data(contentsOf: VideoLockIDs.systemEntriesURL),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let assets = object["assets"] as? [[String: Any]] else {
            return nil
        }
        return assets.first { $0["id"] as? String == id }
    }

    private static func writeManifest(_ manifest: [String: Any]) throws {
        do {
            let data = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
            try AtomicFile.write(data, to: manifestURL)
        } catch let error as VideoLockError {
            throw error
        } catch {
            throw VideoLockError.catalogWriteFailed(error.localizedDescription)
        }
    }

    private static func assetRecord(title: String, videoURL: URL, thumbnailURL: URL) -> [String: Any] {
        [
            "accessibilityLabel": title,
            "categories": [VideoLockIDs.categoryID, VideoLockIDs.landscapesCategoryID],
            "id": VideoLockIDs.assetID,
            "includeInShuffle": false,
            "localizedNameKey": title,
            "pointsOfInterest": [:] as [String: Any],
            "preferredOrder": 0,
            "previewImage": thumbnailURL.absoluteString,
            "shotID": VideoLockIDs.shotID,
            "showInTopLevel": true,
            "subcategories": [VideoLockIDs.subcategoryID, VideoLockIDs.landscapesSubcategoryID],
            "url-4K-SDR-240FPS": videoURL.absoluteString
        ]
    }

    private static func categoryRecord(thumbnailURL: URL) -> [String: Any] {
        [
            "id": VideoLockIDs.categoryID,
            "localizedDescriptionKey": VideoLockIDs.categoryDescription,
            "localizedNameKey": VideoLockIDs.categoryName,
            "preferredOrder": -1,
            "previewImage": thumbnailURL.absoluteString,
            "representativeAssetID": VideoLockIDs.assetID,
            "subcategories": [[
                "id": VideoLockIDs.subcategoryID,
                "localizedDescriptionKey": VideoLockIDs.categoryDescription,
                "localizedNameKey": VideoLockIDs.categoryName,
                "preferredOrder": 0,
                "previewImage": thumbnailURL.absoluteString,
                "representativeAssetID": VideoLockIDs.assetID
            ]]
        ]
    }

    private static func ownsAsset(in manifest: [String: Any]) -> Bool {
        let assets = manifest["assets"] as? [[String: Any]] ?? []
        return assets.contains { asset in
            guard asset["id"] as? String == VideoLockIDs.assetID else { return false }
            let url = asset["url-4K-SDR-240FPS"] as? String ?? ""
            return url.hasPrefix("file:")
        }
    }

    private static func isVideoLockCategory(_ category: [String: Any]) -> Bool {
        category["id"] as? String == VideoLockIDs.categoryID
    }
}
