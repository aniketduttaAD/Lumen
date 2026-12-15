import AppKit
import Darwin
import Foundation

enum WallpaperAgentReloader {
    static func closeSystemSettings() {
        let identifiers = [
            "com.apple.SystemSettings",
            "com.apple.systempreferences"
        ]
        for identifier in identifiers {
            NSRunningApplication.runningApplications(withBundleIdentifier: identifier).forEach { app in
                app.terminate()
            }
        }
    }

    static func prepareForWrite(closeSettings: Bool = true) {
        if closeSettings {
            closeSystemSettings()
        }
        // Freeze WallpaperAgent so it cannot rewrite Index.plist from memory
        // while we replace it, then kill it after the write.
        suspendWallpaperAgent()
        Thread.sleep(forTimeInterval: 0.15)
        AtomicFile.stripProtectionAttributes(at: AerialCatalogService.manifestURL)
        AtomicFile.stripProtectionAttributes(at: AerialCatalogService.indexURL)
        AtomicFile.stripProtectionAttributes(at: AerialCatalogService.videosURL)
        AtomicFile.stripProtectionAttributes(at: AerialCatalogService.thumbnailsURL)
    }

    static func reload(closeSettings: Bool = true) {
        if closeSettings {
            closeSystemSettings()
        }
        let names = [
            "WallpaperAerialsExtension",
            "WallpaperVideoExtension",
            "WallpaperImageExtension",
            "WallpaperLegacyExtension",
            "WallpaperAgent",
            "Wallpaper"
        ]
        for name in names {
            terminate(processNamed: name)
        }
        // Ensure any SIGSTOP'd agents are gone even if killall raced.
        killSuspendedWallpaperAgents()
        Thread.sleep(forTimeInterval: 0.35)
        restartWallpaperAgent()
    }

    /// Soft refresh after Index/catalog rewrites only.
    /// Do not call on routine lock/unlock — kills thrash CPU and can freeze Idle.
    static func refreshLockRenderer() {
        terminate(processNamed: "WallpaperAgent")
    }

    static func openWallpaperSettings() {
        let candidates = [
            "x-apple.systempreferences:com.apple.Wallpaper-Settings.extension",
            "x-apple.systempreferences:com.apple.preference.desktopscreeneffect"
        ]
        for candidate in candidates {
            if let url = URL(string: candidate) {
                NSWorkspace.shared.open(url)
                return
            }
        }
    }

    private static func restartWallpaperAgent() {
        terminate(processNamed: "WallpaperAgent")
    }

    private static func suspendWallpaperAgent() {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.wallpaper.agent")
        for app in apps {
            let pid = app.processIdentifier
            _ = kill(pid, SIGSTOP)
        }
    }

    private static func killSuspendedWallpaperAgents() {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.wallpaper.agent")
        for app in apps {
            let pid = app.processIdentifier
            if kill(pid, SIGKILL) != 0, errno != ESRCH {
                _ = kill(pid, SIGCONT)
                _ = kill(pid, SIGTERM)
            }
        }
    }

    private static func terminate(processNamed name: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        process.arguments = [name]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
        process.waitUntilExit()
    }
}
