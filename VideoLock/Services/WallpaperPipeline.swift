import AVFoundation
import Foundation

enum ApplyOutcome: Equatable {
    case applied
    case installedNeedsPicker
}

enum WallpaperPipeline {
    static func apply(
        info: VideoInfo,
        targets: WallpaperTarget,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> ApplyOutcome {
        guard AerialCatalogService.catalogExists else {
            throw VideoLockError.catalogMissing
        }
        guard targets.isValid else {
            throw VideoLockError.noTargetSelected
        }

        try BackupStore.prepareDirectories()
        let staging = BackupStore.rootURL.appendingPathComponent("Staging", isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        let stagedVideo = staging.appendingPathComponent("wallpaper.mov")
        let stagedThumb = staging.appendingPathComponent("thumbnail.png")
        let stagedDesktop = staging.appendingPathComponent("desktop.png")
        try? FileManager.default.removeItem(at: stagedVideo)
        try? FileManager.default.removeItem(at: stagedThumb)
        try? FileManager.default.removeItem(at: stagedDesktop)

        try await prepareVideo(info: info, destination: stagedVideo, progress: progress)
        guard TemporalGroupDetector.hasTemporalScalability(at: stagedVideo) else {
            throw VideoLockError.encodeFailed("The wallpaper file is missing the temporal layers macOS needs to keep it moving.")
        }
        progress(0.94)
        try await ThumbnailGenerator.generate(
            from: info.url,
            to: stagedThumb,
            maxSize: CGSize(width: 428, height: 260)
        )
        try await ThumbnailGenerator.generate(
            from: info.url,
            to: stagedDesktop,
            maxSize: CGSize(width: 1920, height: 1080)
        )

        let entriesURL = AerialCatalogService.manifestURL
        let indexURL = AerialCatalogService.indexURL
        try BackupStore.captureOriginalsIfNeeded(entries: entriesURL, index: indexURL)
        try BackupStore.savePersistedMedia(
            video: stagedVideo,
            thumbnail: stagedThumb,
            desktop: stagedDesktop
        )
        // Desktop + Lock both play via macOS Aerials (Linked). No desktop.mov overlay.
        progress(0.97)

        return try installPersisted(
            title: info.displayName,
            sourcePath: info.url.path,
            targets: targets,
            closeSettings: true,
            progress: progress
        )
    }

    static func repairFromLogin() {
        guard let record = BackupStore.loadApplied(), BackupStore.hasPersistedMedia else {
            return
        }
        let targets = WallpaperTarget(desktop: record.desktop, lockScreen: record.lockScreen)
        let indexOK = WallpaperIndexService.usesExpectedWallpaper(
            assetID: VideoLockIDs.assetID,
            targets: targets,
            indexURL: AerialCatalogService.indexURL
        )
        let catalogOK = !targets.lockScreen || AerialCatalogService.hasInstalledAsset
        let videoOK = !targets.lockScreen || AerialCatalogService.installedVideoMatchesPersisted
        let appleOK = !targets.lockScreen || AerialCatalogService.hasOfficialAppleAsset
        if indexOK && catalogOK && videoOK && appleOK {
            return
        }

        for attempt in 0..<8 {
            if attempt > 0 {
                Thread.sleep(forTimeInterval: 2)
            }
            guard AerialCatalogService.catalogExists else {
                continue
            }
            do {
                _ = try installPersisted(
                    title: record.title,
                    sourcePath: record.sourcePath,
                    targets: targets,
                    closeSettings: false,
                    progress: { _ in }
                )
                return
            } catch {
                continue
            }
        }
    }

    static func restore() throws {
        guard BackupStore.hasOriginalBackup else {
            throw VideoLockError.backupMissing
        }
        WallpaperAgentReloader.prepareForWrite(closeSettings: true)
        do {
            if AerialCatalogService.catalogExists {
                try AerialCatalogService.removeInstalledAsset()
            }
            try WallpaperIndexService.restoreOriginal(
                from: BackupStore.originalIndexURL,
                to: AerialCatalogService.indexURL
            )
            BackupStore.clearApplied()
            LoginRepairService.uninstall()
            WallpaperAgentReloader.reload(closeSettings: true)
        } catch let error as VideoLockError {
            WallpaperAgentReloader.reload(closeSettings: true)
            throw error
        } catch {
            WallpaperAgentReloader.reload(closeSettings: true)
            throw VideoLockError.restoreFailed(error.localizedDescription)
        }
    }

    static func canRestore() -> Bool {
        BackupStore.hasOriginalBackup || AerialCatalogService.hasInstalledAsset || BackupStore.hasPersistedMedia
    }

    private static func installPersisted(
        title: String,
        sourcePath: String,
        targets: WallpaperTarget,
        closeSettings: Bool,
        progress: @escaping @Sendable (Double) -> Void
    ) throws -> ApplyOutcome {
        guard BackupStore.hasPersistedMedia else {
            throw VideoLockError.catalogWriteFailed("The prepared wallpaper files are missing.")
        }

        WallpaperAgentReloader.prepareForWrite(closeSettings: closeSettings)

        // Desktop + Lock: macOS WallpaperAerialsExtension (Linked Aerials), same as
        // System Settings. Lumen agent only repairs catalog/index — no AVPlayer overlay.
        if targets.lockScreen {
            do {
                try AerialCatalogService.installAsset(
                    title: title,
                    videoURL: BackupStore.persistedVideoURL,
                    thumbnailURL: BackupStore.persistedThumbnailURL
                )
            } catch {
                WallpaperAgentReloader.reload(closeSettings: closeSettings)
                throw error
            }
        } else if AerialCatalogService.hasInstalledAsset {
            try? AerialCatalogService.removeInstalledAsset()
        }

        let record = AppliedRecord(
            assetID: VideoLockIDs.assetID,
            title: title,
            sourcePath: sourcePath,
            appliedAt: Date(),
            desktop: targets.desktop,
            lockScreen: targets.lockScreen
        )

        do {
            try WallpaperIndexService.apply(
                aerialID: VideoLockIDs.assetID,
                targets: targets,
                indexURL: AerialCatalogService.indexURL
            )
            try BackupStore.saveApplied(record)
            LoginRepairService.install()
            WallpaperAgentReloader.reload(closeSettings: closeSettings)
            // Give launchd a moment to bring WallpaperAgent + Lumen repair agent back.
            Thread.sleep(forTimeInterval: 0.6)
            LoginRepairService.ensureAgentRunning()
            notifyAgentApplied()
            progress(1)
            try? FileManager.default.removeItem(
                at: BackupStore.rootURL.appendingPathComponent("Staging", isDirectory: true)
            )
            return .applied
        } catch {
            try BackupStore.saveApplied(record)
            LoginRepairService.install()
            WallpaperAgentReloader.reload(closeSettings: closeSettings)
            Thread.sleep(forTimeInterval: 0.6)
            LoginRepairService.ensureAgentRunning()
            notifyAgentApplied()
            progress(1)
            return .installedNeedsPicker
        }
    }

    private static func notifyAgentApplied() {
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name("com.aniketdutta.Lumen.wallpaperDidApply"),
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )
    }

    private static func prepareVideo(
        info: VideoInfo,
        destination: URL,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        if canUseSourceDirectly(info) {
            try await copyOrRemux(from: info.url, to: destination)
            if TemporalGroupDetector.hasTemporalScalability(at: destination) {
                progress(0.9)
                return
            }
            try? FileManager.default.removeItem(at: destination)
        }
        try await TemporalHEVCEncoder.encode(from: info.url, to: destination, progress: progress)
    }

    private static func canUseSourceDirectly(_ info: VideoInfo) -> Bool {
        info.hasTemporalScalability
            && info.width <= 1920
            && info.height <= 1080
            && info.duration >= TemporalHEVCEncoder.minimumReadyDuration
            && info.frameRate <= Double(TemporalHEVCEncoder.maximumFrameRate) + 1
    }

    private static func copyOrRemux(from source: URL, to destination: URL) async throws {
        if source.pathExtension.lowercased() == "mov" {
            try FileManager.default.copyItem(at: source, to: destination)
            return
        }

        let asset = AVURLAsset(url: source)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
            throw VideoLockError.encodeFailed("Could not remux the movie into .mov.")
        }
        try? FileManager.default.removeItem(at: destination)
        do {
            try await session.export(to: destination, as: .mov)
        } catch {
            throw VideoLockError.encodeFailed(error.localizedDescription)
        }
    }

}

enum ReencodeCommand {
    static func runAndExit() -> Never {
        Task.detached(priority: .userInitiated) {
            do {
                guard let record = BackupStore.loadApplied() else {
                    throw VideoLockError.encodeFailed("No wallpaper has been applied yet.")
                }
                let source = URL(fileURLWithPath: record.sourcePath)
                guard FileManager.default.fileExists(atPath: source.path) else {
                    throw VideoLockError.encodeFailed("The original video is no longer at \(source.path).")
                }
                let info = try await VideoInspector.inspect(source)
                let targets = WallpaperTarget(desktop: record.desktop, lockScreen: record.lockScreen)
                _ = try await WallpaperPipeline.apply(info: info, targets: targets) { fraction in
                    let line = String(format: "progress %.0f\n", fraction * 100)
                    try? FileHandle.standardError.write(contentsOf: Data(line.utf8))
                }
                try? FileHandle.standardError.write(contentsOf: Data("wallpaper updated\n".utf8))
                exit(EXIT_SUCCESS)
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                try? FileHandle.standardError.write(contentsOf: Data("\(message)\n".utf8))
                exit(EXIT_FAILURE)
            }
        }
        dispatchMain()
    }
}
