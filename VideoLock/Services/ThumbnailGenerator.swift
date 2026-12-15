import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum ThumbnailGenerator {
    /// Grab a representative frame. Frame 0 is often black on fades/intros, which
    /// made the Desktop underlay look like a blank screen when the overlay died.
    static func generate(from url: URL, to destination: URL, maxSize: CGSize) async throws {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = maxSize
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.25, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.25, preferredTimescale: 600)

        let duration = try await asset.load(.duration)
        let seconds = duration.seconds.isFinite ? max(duration.seconds, 0) : 0
        let candidates: [Double]
        if seconds <= 0.05 {
            candidates = [0]
        } else if seconds < 3 {
            candidates = [seconds * 0.5, seconds * 0.25, 0]
        } else {
            candidates = [
                min(max(seconds * 0.2, 1), seconds - 0.05),
                min(max(seconds * 0.5, 1), seconds - 0.05),
                min(1, seconds - 0.05),
                0
            ]
        }

        var lastError: Error?
        var bestImage: CGImage?
        var bestBrightness: Double = -1

        for value in candidates {
            let time = CMTime(seconds: value, preferredTimescale: 600)
            do {
                let image = try await generateImage(generator: generator, time: time)
                let brightness = meanBrightness(of: image)
                if brightness > bestBrightness {
                    bestBrightness = brightness
                    bestImage = image
                }
                // Bright enough — stop searching.
                if brightness >= 12 {
                    break
                }
            } catch {
                lastError = error
            }
        }

        guard let cgImage = bestImage else {
            throw lastError ?? VideoLockError.thumbnailFailed
        }

        try FileManager.default.createDirectory(
            at: destination.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try? FileManager.default.removeItem(at: destination)
        guard let imageDestination = CGImageDestinationCreateWithURL(
            destination as CFURL,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            throw VideoLockError.thumbnailFailed
        }
        CGImageDestinationAddImage(imageDestination, cgImage, nil)
        guard CGImageDestinationFinalize(imageDestination) else {
            throw VideoLockError.thumbnailFailed
        }
    }

    private static func generateImage(
        generator: AVAssetImageGenerator,
        time: CMTime
    ) async throws -> CGImage {
        try await withCheckedThrowingContinuation { continuation in
            generator.generateCGImageAsynchronously(for: time) { image, _, error in
                if let image {
                    continuation.resume(returning: image)
                } else {
                    continuation.resume(throwing: error ?? VideoLockError.thumbnailFailed)
                }
            }
        }
    }

    private static func meanBrightness(of image: CGImage) -> Double {
        let width = min(image.width, 64)
        let height = min(image.height, 64)
        guard width > 0, height > 0 else { return 0 }
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return 0
        }
        context.interpolationQuality = .low
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data else { return 0 }
        let pointer = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        var total = 0
        let count = width * height
        for index in 0..<count {
            let offset = index * 4
            total += Int(pointer[offset]) + Int(pointer[offset + 1]) + Int(pointer[offset + 2])
        }
        return Double(total) / Double(count * 3)
    }
}
