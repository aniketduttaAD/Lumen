import AVFoundation
import Foundation

enum MovieFastStart {
    static func optimizeInPlace(_ url: URL) async throws {
        let parent = url.deletingLastPathComponent()
        let temporary = parent.appendingPathComponent(".\(url.lastPathComponent).faststart")
        try? FileManager.default.removeItem(at: temporary)

        let asset = AVURLAsset(url: url)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
            return
        }
        session.shouldOptimizeForNetworkUse = true

        do {
            try await session.export(to: temporary, as: .mov)
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            return
        }

        let keepGroups = TemporalGroupDetector.hasTemporalScalability(at: url)
        if keepGroups && !TemporalGroupDetector.hasTemporalScalability(at: temporary) {
            try? FileManager.default.removeItem(at: temporary)
            return
        }

        try AtomicFile.copy(from: temporary, to: url)
        try? FileManager.default.removeItem(at: temporary)
    }

    static func optimizeInPlaceSync(_ url: URL) {
        let semaphore = DispatchSemaphore(value: 0)
        Task.detached(priority: .userInitiated) {
            try? await optimizeInPlace(url)
            semaphore.signal()
        }
        _ = semaphore.wait(timeout: .now() + 30)
    }
}
