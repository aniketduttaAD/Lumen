import AppKit
import Foundation

/// Legacy Desktop overlay clearer.
/// Desktop and Lock motion both come from macOS Aerials (WallpaperAerialsExtension).
/// This type only tears down leftover overlay windows from older Lumen builds.
final class DesktopWallpaperPlayer {
    static let shared = DesktopWallpaperPlayer()

    private init() {}

    /// Clears any leftover overlay windows/players. Does not start playback.
    func clearOverlay() {
        let work = {
            self.closeLegacyOverlayWindows()
        }
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }

    /// Same as `clearOverlay` — kept so lock/unlock call sites stay readable.
    func hideForLockScreen() {
        clearOverlay()
    }

    func stop() {
        clearOverlay()
    }

    private func closeLegacyOverlayWindows() {
        let legacyIDs: Set<String> = ["LumenDesktop", "VideoLockDesktop", "LoopLockDesktop"]
        for window in NSApp.windows {
            let id = window.identifier?.rawValue ?? ""
            if legacyIDs.contains(id) {
                window.orderOut(nil)
                window.close()
            }
        }
    }
}
