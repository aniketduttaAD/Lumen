import AppKit
import Darwin
import SwiftUI

extension Notification.Name {
    static let loopLockRevealMainWindow = Notification.Name("com.aniketdutta.Lumen.revealMainWindow")
}

@main
enum LumenEntry {
    static func main() {
        let arguments = CommandLine.arguments
        if arguments.contains("--repair") {
            WallpaperPipeline.repairFromLogin()
            return
        }
        if arguments.contains("--reencode") {
            ReencodeCommand.runAndExit()
        }
        // Headless wallpaper agent — never create SwiftUI windows or a Dock icon.
        if arguments.contains("--agent") {
            AgentApplication.run()
            return
        }

        UserDefaults.standard.set(false, forKey: "NSQuitAlwaysKeepsWindows")
        UserDefaults.standard.set(true, forKey: "ApplePersistenceIgnoreState")
        VideoLockApp.main()
    }
}

/// LaunchAgent entry: accessory policy, no WindowGroup, no Dock tile.
enum AgentApplication {
    static func run() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = AgentAppDelegate()
        app.delegate = delegate
        app.run()
    }
}

final class AgentAppDelegate: NSObject, NSApplicationDelegate {
    private var runtime: AgentRuntime?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let agent = AgentRuntime()
        agent.start()
        runtime = agent
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        LumenProcess.launchUI()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

struct VideoLockApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private let model = AppModel()

    var body: some Scene {
        WindowGroup("Lumen", id: "main") {
            ContentView(model: model)
                .background(MainWindowBinder())
        }
        .windowResizability(.contentSize)
        .defaultSize(width: 720, height: 580)
        .defaultLaunchBehavior(.presented)
        .restorationBehavior(.disabled)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Choose Video…") {
                    model.handleChooseVideo()
                }
                .keyboardShortcut("o", modifiers: .command)
                .disabled(model.phase.isBusy)

                Button("Set as Wallpaper") {
                    model.handleSetWallpaper()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!model.applyEnabled)

                Divider()

                Button("Restore Previous Wallpaper") {
                    model.handleRestore()
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(!model.canRestore || model.phase.isBusy)
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    static var shared: AppDelegate?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.shared = self
        NSWindow.allowsAutomaticWindowTabbing = false
        NSApp.setActivationPolicy(.regular)

        DistributedNotificationCenter.default().addObserver(
            forName: .loopLockRevealMainWindow,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.revealMainWindow()
        }
        DispatchQueue.main.async { [weak self] in
            self?.revealMainWindow()
        }
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        false
    }

    func application(_ app: NSApplication, shouldRestoreApplicationState coder: NSCoder) -> Bool {
        false
    }

    func application(_ app: NSApplication, shouldPreserveApplicationState coder: NSCoder) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        revealMainWindow()
        return true
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
        revealMainWindow()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func configureWindow(_ window: NSWindow?) {
        guard let window, window.styleMask.contains(.titled) else { return }
        window.isRestorable = false
        window.makeKeyAndOrderFront(nil)
    }

    func revealMainWindow() {
        NSApp.setActivationPolicy(.regular)
        NSApp.unhide(nil)
        NSApp.activate(ignoringOtherApps: true)
        let uiWindows = NSApp.windows.filter { $0.styleMask.contains(.titled) }
        if uiWindows.isEmpty {
            NotificationCenter.default.post(name: .loopLockRevealMainWindow, object: nil)
        }
        DispatchQueue.main.async {
            NSApp.windows.filter { $0.styleMask.contains(.titled) }.forEach { window in
                window.isRestorable = false
                if window.isMiniaturized {
                    window.deminiaturize(nil)
                }
                window.setIsVisible(true)
                window.makeKeyAndOrderFront(nil)
            }
        }
    }
}

enum LumenProcess {
    static func launchUI() {
        if let running = runningUIApplication() {
            running.unhide()
            running.activate()
            DistributedNotificationCenter.default().postNotificationName(
                .loopLockRevealMainWindow,
                object: nil,
                userInfo: nil,
                deliverImmediately: true
            )
            return
        }
        guard let executable = Bundle.main.executableURL else { return }
        let process = Process()
        process.executableURL = executable
        process.arguments = ["--ui"]
        process.qualityOfService = .userInitiated
        try? process.run()
    }

    static func runningUIApplication() -> NSRunningApplication? {
        let identifier = Bundle.main.bundleIdentifier ?? "com.aniketdutta.Lumen"
        let myPid = ProcessInfo.processInfo.processIdentifier
        return NSRunningApplication.runningApplications(withBundleIdentifier: identifier).first { app in
            app.processIdentifier != myPid && !arguments(for: app.processIdentifier).contains("--agent")
        }
    }

    static func arguments(for pid: pid_t) -> [String] {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return [] }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else { return [] }
        let argc = buffer.prefix(4).withUnsafeBytes { $0.load(as: Int32.self) }
        var index = 4
        while index < buffer.count, buffer[index] != 0 { index += 1 }
        while index < buffer.count, buffer[index] == 0 { index += 1 }
        var args: [String] = []
        for _ in 0..<max(0, argc) {
            let start = index
            while index < buffer.count, buffer[index] != 0 { index += 1 }
            if start < index {
                args.append(String(decoding: buffer[start..<index], as: UTF8.self))
            }
            index += 1
        }
        return args
    }
}

private struct MainWindowBinder: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async {
            AppDelegate.shared?.configureWindow(view.window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
