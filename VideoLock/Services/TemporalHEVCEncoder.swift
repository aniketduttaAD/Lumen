import AVFoundation
import CoreMedia
import CoreVideo
import Foundation
import VideoToolbox

enum TemporalHEVCEncoder {
    static let sourceClipLimit: TimeInterval = 30
    /// macOS Aerials do not loop. Idle also plays while unlocked, so short files
    /// freeze on the last frame before you even lock. Match Apple-length clips.
    static let targetDuration: TimeInterval = 600
    static let minimumReadyDuration: TimeInterval = 8
    static let maximumFrameRate: Float = 30

    static func encode(
        from source: URL,
        to destination: URL,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try encodeBlocking(from: source, to: destination, progress: progress)
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private static func encodeBlocking(
        from source: URL,
        to destination: URL,
        progress: @escaping @Sendable (Double) -> Void
    ) throws {
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.createDirectory(
            at: destination.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        let asset = AVURLAsset(url: source)
        let track = try loadVideoTrack(from: asset)
        let duration = try loadDuration(from: asset)
        let naturalSize = try loadNaturalSize(from: track)
        let transform = try loadTransform(from: track)
        let frameRate = try loadFrameRate(from: track)

        let rendered = naturalSize.applying(transform)
        var width = max(2, Int(abs(rendered.width).rounded()) & ~1)
        var height = max(2, Int(abs(rendered.height).rounded()) & ~1)
        clampResolution(&width, &height)

        let sourceFPS = frameRate > 1 ? frameRate : 24
        let fps = min(sourceFPS, maximumFrameRate)
        let clipSeconds = min(max(CMTimeGetSeconds(duration), 0.5), sourceClipLimit)
        let limitedDuration = CMTime(seconds: clipSeconds, preferredTimescale: 600)
        let loopCount = loopCount(forClipDuration: clipSeconds)
        let sourceFrameDuration = CMTime(value: 1, timescale: CMTimeScale(max(1, fps.rounded())))
        let estimatedFrames = max(1, Int((clipSeconds * Double(fps)).rounded()) * loopCount)

        let writer = SampleWriter(url: destination)
        let session = try makeCompressionSession(
            width: width,
            height: height,
            fps: fps,
            writer: writer
        )
        defer { VTCompressionSessionInvalidate(session) }

        let videoComposition = makeComposition(
            track: track,
            naturalSize: naturalSize,
            preferredTransform: transform,
            renderSize: CGSize(width: width, height: height),
            frameDuration: sourceFrameDuration
        )

        var submitted = 0
        let timescale = CMTimeScale(max(1, fps.rounded()))
        for loopIndex in 0..<loopCount {
            let reader = try AVAssetReader(asset: asset)
            reader.timeRange = CMTimeRange(start: .zero, duration: limitedDuration)
            let output = AVAssetReaderVideoCompositionOutput(
                videoTracks: [track],
                videoSettings: [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
                ]
            )
            output.alwaysCopiesSampleData = true
            output.videoComposition = videoComposition
            guard reader.canAdd(output) else {
                throw VideoLockError.encodeFailed("Could not read frames from the video.")
            }
            reader.add(output)
            guard reader.startReading() else {
                throw VideoLockError.encodeFailed(reader.error?.localizedDescription ?? "The video reader failed to start.")
            }

            while let sample = output.copyNextSampleBuffer() {
                guard let imageBuffer = CMSampleBufferGetImageBuffer(sample) else {
                    continue
                }
                var pts = CMSampleBufferGetPresentationTimeStamp(sample)
                if !pts.isValid {
                    pts = CMTime(value: CMTimeValue(submitted), timescale: timescale)
                } else {
                    pts = CMTimeAdd(pts, CMTimeMultiply(limitedDuration, multiplier: Int32(loopIndex)))
                }
                let retainedSample = Unmanaged.passRetained(sample).toOpaque()
                var flags = VTEncodeInfoFlags()
                let status = VTCompressionSessionEncodeFrame(
                    session,
                    imageBuffer: imageBuffer,
                    presentationTimeStamp: pts,
                    duration: sourceFrameDuration,
                    frameProperties: nil,
                    sourceFrameRefcon: retainedSample,
                    infoFlagsOut: &flags
                )
                if status != noErr {
                    Unmanaged<CMSampleBuffer>.fromOpaque(retainedSample).release()
                    throw VideoLockError.encodeFailed("VideoToolbox encode failed (\(status)).")
                }
                submitted += 1
                if submitted == 1 || submitted % 12 == 0 {
                    let fraction = min(0.95, Double(submitted) / Double(estimatedFrames))
                    progress(fraction)
                }
            }

            if reader.status == .failed {
                throw VideoLockError.encodeFailed(reader.error?.localizedDescription ?? "Frame reading failed.")
            }
        }
        if submitted == 0 {
            throw VideoLockError.encodeFailed("The video produced no frames to encode.")
        }

        let complete = VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid)
        if complete != noErr {
            throw VideoLockError.encodeFailed("Could not finish the HEVC encode (\(complete)).")
        }
        try writer.finish()

        let produced = try mediaDuration(at: destination)
        let expected = Double(loopCount) * clipSeconds
        if produced + 1 < expected * 0.9 {
            throw VideoLockError.encodeFailed(
                "The looping wallpaper was cut short at \(Int(produced.rounded())) seconds."
            )
        }

        guard TemporalGroupDetector.hasTemporalScalability(at: destination) else {
            throw VideoLockError.encodeFailed("The encoder did not write the temporal layers macOS needs to keep the wallpaper moving.")
        }
        progress(1)
    }

    private static func mediaDuration(at url: URL) throws -> TimeInterval {
        let asset = AVURLAsset(url: url)
        let duration = try loadSync { try await asset.load(.duration) }
        let seconds = CMTimeGetSeconds(duration)
        guard seconds.isFinite else {
            throw VideoLockError.encodeFailed("The encoded wallpaper has no duration.")
        }
        return seconds
    }

    static func loopCount(forClipDuration seconds: TimeInterval) -> Int {
        let clip = max(seconds, 0.5)
        return max(1, Int(ceil(targetDuration / clip)))
    }

    private static func clampResolution(_ width: inout Int, _ height: inout Int) {
        let maxWidth = 1920
        let maxHeight = 1080
        if width <= maxWidth && height <= maxHeight {
            return
        }
        let scale = min(Double(maxWidth) / Double(width), Double(maxHeight) / Double(height))
        width = max(2, Int((Double(width) * scale).rounded()) & ~1)
        height = max(2, Int((Double(height) * scale).rounded()) & ~1)
    }

    private static func makeCompressionSession(
        width: Int,
        height: Int,
        fps: Float,
        writer: SampleWriter
    ) throws -> VTCompressionSession {
        let callback: VTCompressionOutputCallback = { refCon, sourceFrameRefcon, status, _, sampleBuffer in
            if let sourceFrameRefcon {
                Unmanaged<CMSampleBuffer>.fromOpaque(sourceFrameRefcon).release()
            }
            guard status == noErr, let sampleBuffer, let refCon else { return }
            Unmanaged<SampleWriter>.fromOpaque(refCon).takeUnretainedValue().append(sampleBuffer)
        }

        let specifications: [[CFString: Any]] = [
            [
                kVTVideoEncoderSpecification_EnableHardwareAcceleratedVideoEncoder: true,
                kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder: true
            ],
            [
                kVTVideoEncoderSpecification_EnableHardwareAcceleratedVideoEncoder: true
            ],
            [:]
        ]

        var session: VTCompressionSession?
        var lastStatus: OSStatus = -1
        for specification in specifications {
            session = nil
            lastStatus = VTCompressionSessionCreate(
                allocator: kCFAllocatorDefault,
                width: Int32(width),
                height: Int32(height),
                codecType: kCMVideoCodecType_HEVC,
                encoderSpecification: specification as CFDictionary,
                imageBufferAttributes: nil,
                compressedDataAllocator: nil,
                outputCallback: callback,
                refcon: Unmanaged.passUnretained(writer).toOpaque(),
                compressionSessionOut: &session
            )
            if lastStatus == noErr, session != nil {
                break
            }
        }
        guard lastStatus == noErr, let session else {
            throw VideoLockError.encodeFailed("Could not create a VideoToolbox compression session (\(lastStatus)).")
        }

        let bitrate = width >= 1600 ? 8_000_000 : 6_000_000
        try setRequired(session, kVTCompressionPropertyKey_ProfileLevel, kVTProfileLevel_HEVC_Main10_AutoLevel)
        try setRequired(session, kVTCompressionPropertyKey_AllowTemporalCompression, kCFBooleanTrue)
        try setRequired(session, kVTCompressionPropertyKey_AllowFrameReordering, kCFBooleanTrue)
        try setRequired(
            session,
            kVTCompressionPropertyKey_BaseLayerFrameRate,
            NSNumber(value: Double(fps) / 2.0)
        )
        set(session, kVTCompressionPropertyKey_RealTime, kCFBooleanFalse)
        set(session, kVTCompressionPropertyKey_ExpectedFrameRate, NSNumber(value: fps))
        set(session, kVTCompressionPropertyKey_MaxKeyFrameInterval, NSNumber(value: Int(max(fps, 1) * 5)))
        set(session, kVTCompressionPropertyKey_AverageBitRate, NSNumber(value: bitrate))
        set(session, kVTCompressionPropertyKey_ColorPrimaries, kCVImageBufferColorPrimaries_ITU_R_709_2)
        set(session, kVTCompressionPropertyKey_TransferFunction, kCVImageBufferTransferFunction_ITU_R_709_2)
        set(session, kVTCompressionPropertyKey_YCbCrMatrix, kCVImageBufferYCbCrMatrix_ITU_R_709_2)
        VTCompressionSessionPrepareToEncodeFrames(session)
        return session
    }

    private static func set(_ session: VTCompressionSession, _ key: CFString, _ value: CFTypeRef) {
        VTSessionSetProperty(session, key: key, value: value)
    }

    private static func setRequired(
        _ session: VTCompressionSession,
        _ key: CFString,
        _ value: CFTypeRef
    ) throws {
        let status = VTSessionSetProperty(session, key: key, value: value)
        if status != noErr {
            throw VideoLockError.encodeFailed("Could not configure \(key as String) (\(status)).")
        }
    }

    private static func makeComposition(
        track: AVAssetTrack,
        naturalSize: CGSize,
        preferredTransform: CGAffineTransform,
        renderSize: CGSize,
        frameDuration: CMTime
    ) -> AVVideoComposition {
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: CMTime.positiveInfinity)

        let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
        layer.setTransform(
            transformFor(naturalSize: naturalSize, preferred: preferredTransform, renderSize: renderSize),
            at: .zero
        )
        instruction.layerInstructions = [layer]

        let composition = AVMutableVideoComposition()
        composition.renderSize = renderSize
        composition.frameDuration = frameDuration
        composition.instructions = [instruction]
        return composition
    }

    private static func transformFor(
        naturalSize: CGSize,
        preferred: CGAffineTransform,
        renderSize: CGSize
    ) -> CGAffineTransform {
        let rendered = CGRect(origin: .zero, size: naturalSize).applying(preferred)
        let sourceWidth = abs(rendered.width)
        let sourceHeight = abs(rendered.height)
        guard sourceWidth > 0, sourceHeight > 0 else {
            return preferred
        }
        let originZero = preferred.concatenating(
            CGAffineTransform(translationX: -rendered.origin.x, y: -rendered.origin.y)
        )
        let scale = max(renderSize.width / sourceWidth, renderSize.height / sourceHeight)
        let scaled = CGSize(width: sourceWidth * scale, height: sourceHeight * scale)
        let translate = CGAffineTransform(
            translationX: (renderSize.width - scaled.width) / 2,
            y: (renderSize.height - scaled.height) / 2
        )
        return originZero
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(translate)
    }

    private static func loadVideoTrack(from asset: AVURLAsset) throws -> AVAssetTrack {
        let tracks: [AVAssetTrack] = try loadSync { try await asset.loadTracks(withMediaType: .video) }
        guard let track = tracks.first else {
            throw VideoLockError.noVideoTrack
        }
        return track
    }

    private static func loadDuration(from asset: AVURLAsset) throws -> CMTime {
        try loadSync { try await asset.load(.duration) }
    }

    private static func loadNaturalSize(from track: AVAssetTrack) throws -> CGSize {
        try loadSync { try await track.load(.naturalSize) }
    }

    private static func loadTransform(from track: AVAssetTrack) throws -> CGAffineTransform {
        try loadSync { try await track.load(.preferredTransform) }
    }

    private static func loadFrameRate(from track: AVAssetTrack) throws -> Float {
        try loadSync { try await track.load(.nominalFrameRate) }
    }

    private static func loadSync<T: Sendable>(_ work: @escaping @Sendable () async throws -> T) throws -> T {
        let semaphore = DispatchSemaphore(value: 0)
        var result: Result<T, Error>!
        Task {
            do {
                result = .success(try await work())
            } catch {
                result = .failure(error)
            }
            semaphore.signal()
        }
        semaphore.wait()
        return try result.get()
    }
}

private final class SampleWriter: @unchecked Sendable {
    private let url: URL
    private let lock = NSLock()
    private var writer: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private var started = false
    private var failed = false
    private var failureMessage = "Could not write the encoded movie."

    init(url: URL) {
        self.url = url
    }

    func append(_ sampleBuffer: CMSampleBuffer) {
        lock.lock()
        defer { lock.unlock() }
        guard !failed, CMSampleBufferDataIsReady(sampleBuffer) else { return }

        if !started {
            guard let format = CMSampleBufferGetFormatDescription(sampleBuffer) else { return }
            do {
                let assetWriter = try AVAssetWriter(outputURL: url, fileType: .mov)
                let writerInput = AVAssetWriterInput(
                    mediaType: .video,
                    outputSettings: nil,
                    sourceFormatHint: format
                )
                writerInput.expectsMediaDataInRealTime = false
                guard assetWriter.canAdd(writerInput) else {
                    failed = true
                    failureMessage = "The encoded stream could not be stored as a movie."
                    return
                }
                assetWriter.add(writerInput)
                assetWriter.startWriting()
                assetWriter.startSession(atSourceTime: CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
                writer = assetWriter
                input = writerInput
                started = true
            } catch {
                failed = true
                failureMessage = error.localizedDescription
                return
            }
        }

        guard let input else { return }
        while !input.isReadyForMoreMediaData {
            usleep(500)
        }
        if !input.append(sampleBuffer) {
            failed = true
            failureMessage = writer?.error?.localizedDescription ?? "Appending an encoded frame failed."
        }
    }

    func finish() throws {
        lock.lock()
        let assetWriter = writer
        let writerInput = input
        let didFail = failed
        let message = failureMessage
        let didStart = started
        lock.unlock()

        guard didStart, let assetWriter, let writerInput else {
            throw VideoLockError.encodeFailed("The encoder produced no frames.")
        }
        if didFail {
            throw VideoLockError.encodeFailed(message)
        }

        writerInput.markAsFinished()
        let semaphore = DispatchSemaphore(value: 0)
        assetWriter.finishWriting { semaphore.signal() }
        semaphore.wait()

        if assetWriter.status != .completed {
            throw VideoLockError.encodeFailed(assetWriter.error?.localizedDescription ?? "Finishing the movie failed.")
        }
    }
}
