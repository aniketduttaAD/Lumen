import AppKit
import Darwin
import Foundation

enum LoginRepairService {
    static let label = "com.aniketdutta.Lumen.repair"

    static var agentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static var isAgentProcess: Bool {
        CommandLine.arguments.contains("--agent")
    }

    static func install() {
        let executable = installedExecutableURL() ?? Bundle.main.executableURL
        guard let executable else { return }

        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": [executable.path, "--agent"],
            "RunAtLoad": true,
            "KeepAlive": [
                "SuccessfulExit": false
            ],
            "ThrottleInterval": 10,
            "ProcessType": "Background",
            "LimitLoadToSessionType": "Aqua",
            // Shows under System Settings → General → Login Items → Background Items
            "AssociatedBundleIdentifiers": ["com.aniketdutta.Lumen"]
        ]

        do {
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try FileManager.default.createDirectory(
                at: agentURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: agentURL, options: .atomic)
        } catch {
            return
        }

        if isAgentProcess {
            return
        }

        bootout()
        runLaunchctl(["bootstrap", "gui/\(getuid())", agentURL.path])
        runLaunchctl(["enable", "gui/\(getuid())/\(label)"])
        runLaunchctl(["kickstart", "-k", "gui/\(getuid())/\(label)"])
        for _ in 0..<5 {
            Thread.sleep(forTimeInterval: 0.25)
            if isAgentRunning() { return }
            runLaunchctl(["kickstart", "-k", "gui/\(getuid())/\(label)"])
        }
    }

    static func ensureAgentRunning() {
        guard FileManager.default.fileExists(atPath: agentURL.path) else {
            install()
            return
        }
        if isAgentRunning() { return }
        runLaunchctl(["kickstart", "-k", "gui/\(getuid())/\(label)"])
        for _ in 0..<4 {
            Thread.sleep(forTimeInterval: 0.25)
            if isAgentRunning() { return }
            runLaunchctl(["kickstart", "-k", "gui/\(getuid())/\(label)"])
        }
        install()
    }

    private static func isAgentRunning() -> Bool {
        let identifier = Bundle.main.bundleIdentifier ?? "com.aniketdutta.Lumen"
        return NSRunningApplication.runningApplications(withBundleIdentifier: identifier).contains { app in
            LumenProcess.arguments(for: app.processIdentifier).contains("--agent")
        }
    }

    static func uninstall() {
        bootout()
        try? FileManager.default.removeItem(at: agentURL)
    }

    private static func installedExecutableURL() -> URL? {
        let url = URL(fileURLWithPath: "/Applications/Lumen.app/Contents/MacOS/Lumen")
        return FileManager.default.isExecutableFile(atPath: url.path) ? url : nil
    }

    private static func bootout() {
        runLaunchctl(["bootout", "gui/\(getuid())/\(label)"])
    }

    private static func runLaunchctl(_ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
        process.waitUntilExit()
    }
}

/// Background repair daemon — does not decode video.
/// Desktop and Lock motion come from macOS WallpaperAerialsExtension.
final class AgentRuntime: NSObject {
    private let stateLock = NSLock()
    private var screenLocked = false
    private var repairWorkItem: DispatchWorkItem?

    func start() {
        // Nice the agent so it stays below interactive UI / WallpaperAgent.
        setpriority(PRIO_PROCESS, 0, 10)
        ProcessInfo.processInfo.disableAutomaticTermination("Lumen wallpaper repair agent")
        DesktopWallpaperPlayer.shared.clearOverlay()
        observeApplyChanges()
        observeScreenLock()
        observeSessionLifecycle()
        scheduleRepair()
    }

    private func observeApplyChanges() {
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.aniketdutta.Lumen.wallpaperDidApply"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            DesktopWallpaperPlayer.shared.clearOverlay()
            self?.scheduleRepair()
        }
    }

    private func observeScreenLock() {
        let center = DistributedNotificationCenter.default()
        center.addObserver(
            forName: Notification.Name("com.apple.screenIsLocked"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleScreenLocked()
        }
        center.addObserver(
            forName: Notification.Name("com.apple.screenIsUnlocked"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleScreenUnlocked()
        }
    }

    private func observeSessionLifecycle() {
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            if ScreenLock.isLocked {
                self.handleScreenLocked()
            } else {
                self.handleScreenUnlocked()
            }
        }
        workspace.addObserver(
            forName: NSWorkspace.sessionDidBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            if ScreenLock.isLocked {
                self.handleScreenLocked()
            } else {
                self.handleScreenUnlocked()
            }
        }
    }

    private func handleScreenLocked() {
        stateLock.lock()
        screenLocked = true
        stateLock.unlock()
        // Clear any leftover overlay so Lock Aerials are not covered.
        DesktopWallpaperPlayer.shared.hideForLockScreen()
        // Do not kill WallpaperAgent — Linked Aerials already drive Lock playback.
    }

    private func handleScreenUnlocked() {
        stateLock.lock()
        screenLocked = false
        stateLock.unlock()
        DesktopWallpaperPlayer.shared.clearOverlay()
        scheduleRepair()
    }

    private func scheduleRepair() {
        repairWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.repairInBackground()
        }
        repairWorkItem = work
        // Debounce rapid lock/unlock/apply storms.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    private func repairInBackground() {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let activity = ProcessInfo.processInfo.beginActivity(
                options: [.background],
                reason: "Repairing Lumen Aerial wallpaper catalog"
            )
            defer { ProcessInfo.processInfo.endActivity(activity) }
            WallpaperPipeline.repairFromLogin()
            guard let self, !self.isScreenLocked() else { return }
            DesktopWallpaperPlayer.shared.clearOverlay()
        }
    }

    private func isScreenLocked() -> Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return screenLocked
    }
}

private enum ScreenLock {
    static var isLocked: Bool {
        if sessionReportsLocked { return true }
        if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.loginwindow" {
            return true
        }
        return false
    }

    private static var sessionReportsLocked: Bool {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGSessionCopyCurrentDictionary") else {
            return false
        }
        typealias CopySession = @convention(c) () -> Unmanaged<CFDictionary>?
        let copy = unsafeBitCast(symbol, to: CopySession.self)
        guard let dictionary = copy()?.takeRetainedValue() as? [String: Any] else {
            return false
        }
        if let locked = dictionary["CGSSessionScreenIsLocked"] as? Bool {
            return locked
        }
        if let locked = dictionary["CGSSessionScreenIsLocked"] as? NSNumber {
            return locked.boolValue
        }
        return false
    }
}
