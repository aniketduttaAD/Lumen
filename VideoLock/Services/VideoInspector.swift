import AVFoundation
import CoreMedia
import Foundation
import UniformTypeIdentifiers

enum VideoInspector {
    static let allowedExtensions: Set<String> = ["mov", "mp4", "m4v"]

    static func isSupported(url: URL) -> Bool {
        allowedExtensions.contains(url.pathExtension.lowercased())
    }

    static func inspect(_ url: URL) async throws -> VideoInfo {
        guard isSupported(url: url) else {
            throw VideoLockError.unsupportedFile
        }

        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        guard let track = tracks.first else {
            throw VideoLockError.noVideoTrack
        }

        let duration = try await asset.load(.duration)
        let naturalSize = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let frameRate = try await track.load(.nominalFrameRate)
        let formatDescriptions = try await track.load(.formatDescriptions)

        let rendered = naturalSize.applying(transform)
        let width = max(1, Int(abs(rendered.width).rounded()))
        let height = max(1, Int(abs(rendered.height).rounded()))
        let fps = frameRate > 1 ? Double(frameRate) : 24
        let seconds = CMTimeGetSeconds(duration)
        let codec = codecName(from: formatDescriptions)

        return VideoInfo(
            url: url,
            displayName: url.deletingPathExtension().lastPathComponent,
            width: width,
            height: height,
            frameRate: fps,
            duration: seconds.isFinite ? seconds : 0,
            codecName: codec,
            hasTemporalScalability: TemporalGroupDetector.hasTemporalScalability(at: url)
        )
    }

    private static func codecName(from descriptions: [CMFormatDescription]) -> String {
        guard let description = descriptions.first else {
            return "Video"
        }
        let type = CMFormatDescriptionGetMediaSubType(description)
        switch type {
        case kCMVideoCodecType_HEVC, kCMVideoCodecType_HEVCWithAlpha:
            return "HEVC"
        case kCMVideoCodecType_H264:
            return "H.264"
        case kCMVideoCodecType_AppleProRes422, kCMVideoCodecType_AppleProRes422HQ,
             kCMVideoCodecType_AppleProRes422LT, kCMVideoCodecType_AppleProRes422Proxy,
             kCMVideoCodecType_AppleProRes4444:
            return "ProRes"
        default:
            let chars: [UInt8] = [
                UInt8((type >> 24) & 0xFF),
                UInt8((type >> 16) & 0xFF),
                UInt8((type >> 8) & 0xFF),
                UInt8(type & 0xFF)
            ]
            return String(bytes: chars, encoding: .ascii) ?? "Video"
        }
    }
}
