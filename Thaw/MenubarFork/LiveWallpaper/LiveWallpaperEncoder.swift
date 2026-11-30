//
//  LiveWallpaperEncoder.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import AVFoundation
import ImageIO
import UniformTypeIdentifiers
import VideoToolbox

/// Re-encodes a video into the shape of Apple's aerial wallpapers, so the
/// lock screen and the screen saver can play it: 10-bit HEVC at 240 frames a
/// second with temporal layers. On macOS 27 the aerials extension freezes or
/// goes black after the first unlock on a video without layers, and the lock
/// screen's slow-motion steps stutter on a video with fewer frames.
///
/// The frames between the video's own are made with VideoToolbox's frame rate
/// conversion (LiveWallpaperRule.FrameSlots says where they go); on a Mac
/// without it the video's frames are repeated instead. The layers come from
/// the hardware encoder's base-layer frame rate. It tags every frame with its
/// layer, and the movie writer turns those tags into the `tscl` and `tsas`
/// sample groups that Apple's own aerials carry.
nonisolated enum LiveWallpaperEncoder {
    enum Failure: Error, Equatable {
        case noVideoTrack
        case cannotRead(String)
        case encoderUnavailable(OSStatus)
        /// The encoder took the session but not temporal layers.
        case noTemporalLayers(OSStatus)
        case encodeFailed(OSStatus)
        case cannotMakeFrames(String)
        case cannotWrite(String)
    }

    /// Writes source's first maxSeconds as an aerial-shaped movie at video,
    /// and a picture of its first frame at thumbnail. Replaces both files.
    /// progress gets 0 to 1 as frames are written. Throws CancellationError
    /// when its task is cancelled, leaving no files behind. Always runs off
    /// the caller's actor: it keeps a core busy while it works.
    @concurrent
    static func encode(
        _ source: URL,
        to video: URL,
        thumbnail: URL,
        maxSeconds: Double = LiveWallpaperRule.maxSeconds,
        progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws {
        let asset = AVURLAsset(url: source)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw Failure.noVideoTrack }
        let (size, duration) = try await track.load(.naturalSize, .timeRange)
        let plan = LiveWallpaperRule.encodePlan(size: size, seconds: duration.duration.seconds, maxSeconds: maxSeconds)
        try? FileManager.default.removeItem(at: video)
        do {
            try await transcode(track: track, of: asset, plan: plan, to: video, progress: progress)
            try await writeThumbnail(of: source, to: thumbnail)
        } catch {
            try? FileManager.default.removeItem(at: video)
            throw error
        }
    }

    // MARK: Video

    private static func transcode(
        track: AVAssetTrack,
        of asset: AVAsset,
        plan: LiveWallpaperRule.EncodePlan,
        to video: URL,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        let (reader, frames) = try startReading(track, of: asset)
        defer { reader.cancelReading() }
        let encoder = try FrameEncoder(plan)
        let interpolator = LiveWallpaperInterpolator(width: plan.width, height: plan.height)
        let writer = MovieWriter(url: video)
        var slots = LiveWallpaperRule.FrameSlots(frameRate: plan.frameRate)
        var previous: (pixels: CVPixelBuffer, seconds: Double)?
        var origin: CMTime?
        var gap = 1.0 / 30
        while let sample = try await nextFrame(frames) {
            try Task.checkCancellation()
            guard sample.sampleCount > 0, let pixels = sample.withUnsafeSampleBuffer(pixels(of:)) else { continue }
            let time = sample.presentationTimeStamp
            let start = origin ?? time
            origin = start
            let seconds = (time - start).seconds
            guard seconds < plan.seconds else { break }
            if let previous {
                gap = seconds - previous.seconds
                let between = slots.between(previous.seconds, seconds)
                try await fill(between, from: previous, to: (pixels, seconds), encoder: encoder, interpolator: interpolator)
            }
            previous = (pixels, seconds)
            try await writer.write(encoder.take())
            progress(min(seconds / plan.seconds, 1))
        }
        // The last frame lasts as long as the one before it did.
        if let previous {
            for index in slots.through(min(previous.seconds + gap, plan.seconds)) {
                try encoder.encode(previous.pixels, at: index)
            }
        }
        try await writer.write(encoder.finish())
        try await writer.finish()
        progress(1)
    }

    /// A frame's pixels, kept past the frame: the reader hands each one over
    /// and only the encoding loop holds it after.
    private static func pixels(of frame: CMSampleBuffer) -> sending CVPixelBuffer? {
        nonisolated(unsafe) let pixels = CMSampleBufferGetImageBuffer(frame)
        return pixels
    }

    /// Encodes the slots between two of the video's frames: the earlier frame
    /// as it is, then the frames made between the two, or repeats of the
    /// earlier one on a Mac that can't make them.
    private static func fill(
        _ slots: [LiveWallpaperRule.FrameSlot],
        from earlier: (pixels: CVPixelBuffer, seconds: Double),
        to later: (pixels: CVPixelBuffer, seconds: Double),
        encoder: FrameEncoder,
        interpolator: LiveWallpaperInterpolator?
    ) async throws {
        // A phase of 0 comes only first, so this keeps them in order.
        for slot in slots where slot.phase == 0 {
            try encoder.encode(earlier.pixels, at: slot.index)
        }
        let made = slots.filter { $0.phase > 0 }
        guard !made.isEmpty else { return }
        guard let interpolator else {
            for slot in made {
                try encoder.encode(earlier.pixels, at: slot.index)
            }
            return
        }
        let frames = try await interpolator.frames(between: earlier, and: later, at: made.map(\.phase))
        for (slot, pixels) in zip(made, frames) {
            try encoder.encode(pixels, at: slot.index)
        }
    }

    /// A reader of track's frames, decoded to 10-bit pixels for the encoder.
    private static func startReading(
        _ track: AVAssetTrack,
        of asset: AVAsset
    ) throws -> (AVAssetReader, AVAssetReaderOutput.Provider<CMReadySampleBuffer<CMSampleBuffer.DynamicContent>>) {
        do {
            let reader = try AVAssetReader(asset: asset)
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange,
                kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
            ])
            let frames = reader.outputProvider(for: output)
            try reader.start()
            return (reader, frames)
        } catch {
            throw Failure.cannotRead(error.localizedDescription)
        }
    }

    /// The reader's next frame, with its failure as a Failure.
    private static func nextFrame(
        _ frames: AVAssetReaderOutput.Provider<CMReadySampleBuffer<CMSampleBuffer.DynamicContent>>
    ) async throws -> CMReadySampleBuffer<CMSampleBuffer.DynamicContent>? {
        do {
            return try await frames.next()
        } catch {
            throw Failure.cannotRead(error.localizedDescription)
        }
    }

    // MARK: Thumbnail

    /// Opens source afresh, so the generator belongs to this call alone.
    private static func writeThumbnail(of source: URL, to url: URL) async throws {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: source))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 712, height: 400)
        let image = try await generator.image(at: .zero).image
        try? FileManager.default.removeItem(at: url)
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw Failure.cannotWrite(url.path)
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw Failure.cannotWrite(url.path) }
    }
}

/// The hardware HEVC encoder, taking frames by their number at the plan's
/// frame rate and handing back the finished ones.
private nonisolated final class FrameEncoder {
    private let session: VTCompressionSession
    private let encoded = EncodedFrames()
    private let timescale: CMTimeScale

    init(_ plan: LiveWallpaperRule.EncodePlan) throws {
        var made: VTCompressionSession?
        let created = VTCompressionSessionCreate(
            allocator: nil,
            width: Int32(plan.width),
            height: Int32(plan.height),
            codecType: kCMVideoCodecType_HEVC,
            encoderSpecification: [kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder: true] as CFDictionary,
            imageBufferAttributes: nil,
            compressedDataAllocator: nil,
            outputCallback: nil,
            refcon: nil,
            compressionSessionOut: &made
        )
        guard created == noErr, let session = made else { throw LiveWallpaperEncoder.Failure.encoderUnavailable(created) }
        let properties: [(CFString, CFTypeRef)] = [
            (kVTCompressionPropertyKey_ProfileLevel, kVTProfileLevel_HEVC_Main10_AutoLevel),
            (kVTCompressionPropertyKey_RealTime, kCFBooleanFalse),
            (kVTCompressionPropertyKey_ExpectedFrameRate, plan.frameRate as CFNumber),
            (kVTCompressionPropertyKey_AverageBitRate, plan.bitRate as CFNumber),
            (kVTCompressionPropertyKey_MaxKeyFrameInterval, plan.frameRate as CFNumber),
        ]
        for (key, value) in properties {
            let status = VTSessionSetProperty(session, key: key, value: value)
            guard status == noErr else {
                VTCompressionSessionInvalidate(session)
                throw LiveWallpaperEncoder.Failure.encoderUnavailable(status)
            }
        }
        let layered = VTSessionSetProperty(session, key: kVTCompressionPropertyKey_BaseLayerFrameRate, value: plan.baseLayerRate as CFNumber)
        guard layered == noErr else {
            VTCompressionSessionInvalidate(session)
            throw LiveWallpaperEncoder.Failure.noTemporalLayers(layered)
        }
        VTCompressionSessionPrepareToEncodeFrames(session)
        self.session = session
        timescale = CMTimeScale(plan.frameRate)
    }

    deinit {
        VTCompressionSessionInvalidate(session)
    }

    /// Encodes pixels as frame number index. Frames must come in order.
    func encode(_ pixels: CVPixelBuffer, at index: Int) throws {
        let encoded = encoded
        let status = VTCompressionSessionEncodeFrame(
            session,
            imageBuffer: pixels,
            presentationTimeStamp: CMTime(value: CMTimeValue(index), timescale: timescale),
            duration: CMTime(value: 1, timescale: timescale),
            frameProperties: nil,
            infoFlagsOut: nil
        ) { status, _, buffer in
            encoded.add(status: status, buffer: buffer)
        }
        guard status == noErr else { throw LiveWallpaperEncoder.Failure.encodeFailed(status) }
    }

    /// The frames finished so far.
    func take() throws -> [CMReadySampleBuffer<CMSampleBuffer.DynamicContent>] {
        try encoded.take()
    }

    /// Finishes every frame given and hands back the rest.
    func finish() throws -> [CMReadySampleBuffer<CMSampleBuffer.DynamicContent>] {
        VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid)
        return try encoded.take()
    }
}

/// Frames the encoder has finished, collected from its callback queue until
/// the encoding loop takes them, in the order they're to be decoded.
private nonisolated final class EncodedFrames: @unchecked Sendable {
    private let lock = NSLock()
    private var frames: [CMReadySampleBuffer<CMSampleBuffer.DynamicContent>] = []
    private var failure: OSStatus?

    func add(status: OSStatus, buffer: CMSampleBuffer?) {
        guard status == noErr, let buffer else {
            lock.withLock {
                if status != noErr { failure = failure ?? status }
            }
            return
        }
        TemporalLevelFlags.repair(buffer)
        // The encoder hands each finished frame over and keeps no reference to it.
        nonisolated(unsafe) let handedOver = buffer
        let frame = CMReadySampleBuffer<CMSampleBuffer.DynamicContent>(unsafeBuffer: handedOver)
        lock.withLock { frames.append(frame) }
    }

    func take() throws -> [CMReadySampleBuffer<CMSampleBuffer.DynamicContent>] {
        try lock.withLock {
            if let failure { throw LiveWallpaperEncoder.Failure.encodeFailed(failure) }
            defer { frames = [] }
            return frames
        }
    }
}

/// The hardware encoder fills each frame's temporal-level profile flags with
/// stray bytes when it reads 10-bit frames, and the movie writer copies them
/// into the `tscl` group. These put the stream's own flags there, from the
/// `hvcC` record that describes it, as Apple's aerials have.
private nonisolated enum TemporalLevelFlags {
    static func repair(_ buffer: CMSampleBuffer) {
        guard let format = CMSampleBufferGetFormatDescription(buffer),
              let atoms = CMFormatDescriptionGetExtension(
                  format, extensionKey: kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms
              ) as? [String: Any],
              let record = atoms["hvcC"] as? Data, record.count >= 13,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false) as? [NSMutableDictionary]
        else {
            return
        }
        // After the version byte and the profile byte: 4 bytes of compatibility
        // flags, then 6 of constraint flags.
        let bytes = [UInt8](record)
        let compatibility = Data(bytes[2 ..< 6])
        let constraints = Data(bytes[6 ..< 12])
        let key = kCMSampleAttachmentKey_HEVCTemporalLevelInfo as String
        for attachment in attachments {
            guard var info = attachment[key] as? [String: Any] else { continue }
            info[kCMHEVCTemporalLevelInfoKey_ProfileCompatibilityFlags as String] = compatibility
            info[kCMHEVCTemporalLevelInfoKey_ConstraintIndicatorFlags as String] = constraints
            attachment[key] = info
        }
    }
}

/// A movie file that takes encoded frames as they are. It starts with the
/// first frame, whose format describes the stream.
private nonisolated final class MovieWriter {
    private let url: URL
    private var writer: AVAssetWriter?
    private var receiver: AVAssetWriterInput.SampleBufferReceiver?

    init(url: URL) {
        self.url = url
    }

    func write(_ frames: [CMReadySampleBuffer<CMSampleBuffer.DynamicContent>]) async throws {
        for frame in frames {
            let receiver = try receiver ?? start(with: frame.formatDescription)
            do {
                try await receiver.append(frame)
            } catch {
                throw LiveWallpaperEncoder.Failure.cannotWrite(error.localizedDescription)
            }
        }
    }

    func finish() async throws {
        guard let writer, let receiver else { throw LiveWallpaperEncoder.Failure.cannotWrite("No frames were encoded") }
        receiver.finish()
        await writer.finishWriting()
        guard writer.status == .completed else {
            throw LiveWallpaperEncoder.Failure.cannotWrite(writer.error?.localizedDescription ?? url.path)
        }
    }

    private func start(with format: CMFormatDescription?) throws -> AVAssetWriterInput.SampleBufferReceiver {
        let writer: AVAssetWriter
        do {
            writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        } catch {
            throw LiveWallpaperEncoder.Failure.cannotWrite(error.localizedDescription)
        }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: format)
        let receiver = writer.inputReceiver(for: input)
        do {
            try writer.start()
        } catch {
            throw LiveWallpaperEncoder.Failure.cannotWrite(error.localizedDescription)
        }
        writer.startSession(atSourceTime: .zero)
        self.writer = writer
        self.receiver = receiver
        return receiver
    }
}
