import AppKit
import Foundation
import Observation
import UniformTypeIdentifiers

@MainActor
@Observable
final class AppModel {
    var videoInfo: VideoInfo?
    var phase: PipelinePhase = .idle
    var encodeProgress: Double = 0
    var canRestore = false
    var isDropTargeted = false
    var isRestoreConfirming = false
    /// Always both — Desktop and Lock via Linked Aerials.
    var targets = WallpaperTarget.both

    var selectedURL: URL? { videoInfo?.url }

    var statusTitle: String {
        switch phase {
        case .idle:
            return videoInfo == nil
                ? "Drop a video, then set it as your wallpaper"
                : targets.readyTitle
        case .inspecting:
            return "Reading video…"
        case .encoding:
            return "Preparing Desktop and Lock Screen…"
        case .applying:
            return "Applying to Desktop and Lock Screen…"
        case .applied:
            return targets.successTitle
        case .needsManualSelect:
            return "Video is ready. Open System Settings → Wallpaper and choose Lumen."
        case .restoring:
            return "Restoring the previous wallpaper…"
        case .restored:
            return "Previous Desktop and Lock Screen restored"
        case .missingCatalog:
            return "Download any Aerial in System Settings → Wallpaper first"
        case .failed(let message):
            return message
        }
    }

    var applyEnabled: Bool {
        videoInfo != nil && !phase.isBusy && phase != .missingCatalog
    }

    init() {
        refreshRestoreState()
        if !AerialCatalogService.catalogExists {
            phase = .missingCatalog
        }
    }

    func refreshRestoreState() {
        canRestore = WallpaperPipeline.canRestore()
    }

    func handleOpen(_ url: URL) {
        Task {
            await load(url: url)
        }
    }

    func handleChooseVideo() {
        let panel = NSOpenPanel()
        panel.title = "Choose a Video"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.mpeg4Movie, .quickTimeMovie, .movie]
        panel.prompt = "Choose"
        if panel.runModal() == .OK, let url = panel.url {
            handleOpen(url)
        }
    }

    func handleSetWallpaper() {
        guard let info = videoInfo, applyEnabled else { return }
        targets = .both
        Task {
            await apply(info)
        }
    }

    func handleRestore() {
        guard canRestore, !phase.isBusy else { return }
        Task {
            await restore()
        }
    }

    func handleOpenWallpaperSettings() {
        WallpaperAgentReloader.openWallpaperSettings()
    }

    private func load(url: URL) async {
        phase = .inspecting
        do {
            let info = try await VideoInspector.inspect(url)
            videoInfo = info
            encodeProgress = 0
            if AerialCatalogService.catalogExists {
                phase = .idle
            } else {
                phase = .missingCatalog
            }
        } catch {
            videoInfo = nil
            phase = .failed(Self.friendlyMessage(from: error))
        }
    }

    private func apply(_ info: VideoInfo) async {
        guard AerialCatalogService.catalogExists else {
            phase = .missingCatalog
            return
        }
        phase = .encoding
        encodeProgress = 0
        do {
            let outcome = try await WallpaperPipeline.apply(info: info, targets: .both) { [weak self] value in
                Task { @MainActor in
                    self?.encodeProgress = value
                    if value >= 0.97 {
                        self?.phase = .applying
                    }
                }
            }
            encodeProgress = 1
            switch outcome {
            case .applied:
                phase = .applied
            case .installedNeedsPicker:
                phase = .needsManualSelect
            }
            refreshRestoreState()
        } catch {
            encodeProgress = 0
            if let videoError = error as? VideoLockError, case .catalogMissing = videoError {
                phase = .missingCatalog
            } else {
                phase = .failed(Self.friendlyMessage(from: error))
            }
        }
    }

    private func restore() async {
        phase = .restoring
        do {
            try WallpaperPipeline.restore()
            phase = .restored
            refreshRestoreState()
        } catch {
            phase = .failed(Self.friendlyMessage(from: error))
        }
    }

    private static func friendlyMessage(from error: Error) -> String {
        if let videoError = error as? VideoLockError {
            return videoError.localizedDescription
        }
        let cocoa = error as NSError
        if cocoa.domain == NSCocoaErrorDomain, cocoa.code == 512 {
            return "macOS blocked writing the wallpaper files. Close System Settings and try again."
        }
        return error.localizedDescription
    }
}
