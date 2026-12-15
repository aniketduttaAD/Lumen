import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.scenePhase) private var scenePhase

    private var dropTargeted: Binding<Bool> {
        Binding(
            get: { model.isDropTargeted },
            set: { model.isDropTargeted = $0 }
        )
    }

    private var restoreConfirming: Binding<Bool> {
        Binding(
            get: { model.isRestoreConfirming },
            set: { model.isRestoreConfirming = $0 }
        )
    }

    private var previewActive: Bool {
        scenePhase == .active && !model.phase.isBusy
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            preview
            metadata
            controls
            StatusBanner(
                phase: model.phase,
                title: model.statusTitle,
                progress: model.encodeProgress
            )
            if model.phase == .needsManualSelect {
                Button("Open Wallpaper Settings", action: model.handleOpenWallpaperSettings)
                    .accessibilityLabel("Open Wallpaper Settings")
            }
            Text("Uses macOS Aerials for Desktop and Lock — same as Apple live wallpapers. A light repair agent stays in Background Items, not the Dock.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(22)
        .frame(width: 720, height: 580)
        .onReceive(NotificationCenter.default.publisher(for: .loopLockRevealMainWindow)) { _ in
            openWindow(id: "main")
        }
        .onDrop(of: [.fileURL], isTargeted: dropTargeted, perform: handleDrop)
        .onOpenURL { url in
            if VideoInspector.isSupported(url: url) {
                model.handleOpen(url)
            }
        }
        .confirmationDialog(
            "Restore the Desktop and Lock Screen from before Lumen?",
            isPresented: restoreConfirming,
            titleVisibility: .visible
        ) {
            Button("Restore Previous Wallpaper", role: .destructive, action: model.handleRestore)
            Button("Cancel", role: .cancel) {}
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "sun.max.fill")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(Color(red: 0.788, green: 0.635, blue: 0.153))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("Lumen")
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                Text("One video for Desktop and Lock Screen")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Choose Video", action: model.handleChooseVideo)
                .disabled(model.phase.isBusy)
                .keyboardShortcut("o", modifiers: .command)
                .accessibilityLabel("Choose Video")
        }
    }

    private var preview: some View {
        ZStack {
            if let url = model.selectedURL {
                PreviewPlayerView(url: url, isActive: previewActive)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(alignment: .bottom) {
                        LinearGradient(
                            colors: [.clear, .black.opacity(0.55)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: 72)
                        .clipShape(
                            UnevenRoundedRectangle(
                                bottomLeadingRadius: 16,
                                bottomTrailingRadius: 16,
                                style: .continuous
                            )
                        )
                    }
                    .overlay(alignment: .bottomLeading) {
                        Text(model.videoInfo?.displayName ?? url.lastPathComponent)
                            .font(.headline)
                            .foregroundStyle(.white)
                            .shadow(radius: 4)
                            .padding(14)
                    }
            } else {
                DropZoneView(isTargeted: model.isDropTargeted, onChoose: model.handleChooseVideo)
            }

            if model.phase.isBusy {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(.black.opacity(0.28))
                VStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.large)
                        .tint(.white)
                    if model.phase == .encoding {
                        Text("\(Int((model.encodeProgress * 100).rounded()))%")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.white)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 280)
    }

    @ViewBuilder
    private var metadata: some View {
        if let info = model.videoInfo {
            Text(info.summary)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .accessibilityLabel(info.summary)
        }
    }

    private var controls: some View {
        HStack(spacing: 12) {
            Button("Restore Previous") {
                model.isRestoreConfirming = true
            }
            .buttonStyle(.bordered)
            .keyboardShortcut("r", modifiers: [.command, .shift])
            .disabled(!model.canRestore || model.phase.isBusy)
            .accessibilityLabel("Restore previous wallpaper")

            Spacer()

            Button("Set as Wallpaper") {
                model.handleSetWallpaper()
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .disabled(!model.applyEnabled)
            .accessibilityLabel("Set as Wallpaper")
        }
        .controlSize(.large)
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        let currentModel = model
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            let url: URL?
            if let data = item as? Data {
                url = URL(dataRepresentation: data, relativeTo: nil)
            } else if let value = item as? URL {
                url = value
            } else if let path = item as? String {
                url = URL(fileURLWithPath: path)
            } else {
                url = nil
            }
            guard let url, VideoInspector.isSupported(url: url) else { return }
            Task { @MainActor in
                currentModel.handleOpen(url)
            }
        }
        return true
    }
}
