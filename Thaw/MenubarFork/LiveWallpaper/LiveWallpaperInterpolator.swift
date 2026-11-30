//
//  LiveWallpaperInterpolator.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import CoreMedia
import CoreVideo
import VideoToolbox

/// Makes frames between two of the video's frames with VideoToolbox's frame
/// rate conversion. It works on half-float RGBA, so the video's 10-bit frames
/// go there and back, changing a pixel by at most one step in 1,024.
nonisolated final class LiveWallpaperInterpolator {
    private let processor = VTFrameProcessor()
    private let toRGB: VTPixelTransferSession
    private let toVideo: VTPixelTransferSession
    private let sources: CVPixelBufferPool
    private let destinations: CVPixelBufferPool
    private let outputs: CVPixelBufferPool
    /// The later frame of the last pair, already in RGBA, which is the
    /// earlier frame of the next.
    private var last: (frame: CVPixelBuffer, rgb: CVPixelBuffer)?
    private var matchesColours = false

    /// Nil on a Mac that can't make frames.
    init?(width: Int, height: Int) {
        guard VTFrameRateConversionConfiguration.isSupported,
              let configuration = VTFrameRateConversionConfiguration(
                  frameWidth: width,
                  frameHeight: height,
                  usePrecomputedFlow: false,
                  qualityPrioritization: .normal,
                  revision: VTFrameRateConversionConfiguration.defaultRevision
              ),
              let sources = Self.pool(configuration.sourcePixelBufferAttributes),
              let destinations = Self.pool(configuration.destinationPixelBufferAttributes),
              let outputs = Self.pool([
                  kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange,
                  kCVPixelBufferWidthKey as String: width,
                  kCVPixelBufferHeightKey as String: height,
                  kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
              ])
        else {
            return nil
        }
        var toRGB: VTPixelTransferSession?
        var toVideo: VTPixelTransferSession?
        VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &toRGB)
        VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &toVideo)
        guard let toRGB, let toVideo, (try? processor.startSession(configuration: configuration)) != nil else { return nil }
        self.toRGB = toRGB
        self.toVideo = toVideo
        self.sources = sources
        self.destinations = destinations
        self.outputs = outputs
    }

    deinit {
        processor.endSession()
        VTPixelTransferSessionInvalidate(toRGB)
        VTPixelTransferSessionInvalidate(toVideo)
    }

    /// Frames at each phase between earlier and later, as 10-bit video
    /// frames with earlier's colour tags. Pairs must come in order.
    func frames(
        between earlier: (pixels: CVPixelBuffer, seconds: Double),
        and later: (pixels: CVPixelBuffer, seconds: Double),
        at phases: [Double]
    ) async throws -> [CVPixelBuffer] {
        let from = try last.flatMap { $0.frame === earlier.pixels ? $0.rgb : nil } ?? rgb(of: earlier.pixels)
        let to = try rgb(of: later.pixels)
        last = (later.pixels, to)
        let made = try phases.map { _ in try buffer(from: destinations) }
        let span = later.seconds - earlier.seconds
        guard let parameters = try VTFrameRateConversionParameters(
            sourceFrame: Self.frame(from, at: earlier.seconds),
            nextFrame: Self.frame(to, at: later.seconds),
            opticalFlow: nil,
            interpolationPhase: phases.map { Float($0) },
            submissionMode: .sequential,
            destinationFrames: zip(made, phases).map { pixels, phase in
                try Self.frame(pixels, at: earlier.seconds + span * phase)
            }
        ) else {
            throw LiveWallpaperEncoder.Failure.cannotMakeFrames("Frames weren't accepted")
        }
        do {
            _ = try await processor.process(parameters: parameters)
        } catch {
            throw LiveWallpaperEncoder.Failure.cannotMakeFrames(error.localizedDescription)
        }
        return try made.map { try video(of: $0, like: earlier.pixels) }
    }

    private func rgb(of frame: CVPixelBuffer) throws -> CVPixelBuffer {
        let rgb = try buffer(from: sources)
        try transfer(toRGB, from: frame, to: rgb)
        return rgb
    }

    /// Back to the video's format, keeping its colours as they were.
    private func video(of rgb: CVPixelBuffer, like frame: CVPixelBuffer) throws -> CVPixelBuffer {
        if !matchesColours {
            let tags = [
                (kVTPixelTransferPropertyKey_DestinationYCbCrMatrix, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2),
                (kVTPixelTransferPropertyKey_DestinationColorPrimaries, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2),
                (kVTPixelTransferPropertyKey_DestinationTransferFunction, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2),
            ]
            for (property, key, standard) in tags {
                VTSessionSetProperty(toVideo, key: property, value: CVBufferCopyAttachment(frame, key, nil) ?? standard)
            }
            matchesColours = true
        }
        let output = try buffer(from: outputs)
        try transfer(toVideo, from: rgb, to: output)
        CVBufferPropagateAttachments(frame, output)
        return output
    }

    private func transfer(_ session: VTPixelTransferSession, from source: CVPixelBuffer, to destination: CVPixelBuffer) throws {
        let status = VTPixelTransferSessionTransferImage(session, from: source, to: destination)
        guard status == noErr else { throw LiveWallpaperEncoder.Failure.cannotMakeFrames("Conversion failed (\(status))") }
    }

    private func buffer(from pool: CVPixelBufferPool) throws -> CVPixelBuffer {
        var made: CVPixelBuffer?
        let status = CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
        guard status == kCVReturnSuccess, let made else {
            throw LiveWallpaperEncoder.Failure.cannotMakeFrames("No memory for a frame (\(status))")
        }
        return made
    }

    private static func frame(_ pixels: CVPixelBuffer, at seconds: Double) throws -> VTFrameProcessorFrame {
        guard let frame = VTFrameProcessorFrame(buffer: pixels, presentationTimeStamp: CMTime(seconds: seconds, preferredTimescale: 24000)) else {
            throw LiveWallpaperEncoder.Failure.cannotMakeFrames("Frames weren't accepted")
        }
        return frame
    }

    private static func pool(_ attributes: [String: Any]) -> CVPixelBufferPool? {
        var pool: CVPixelBufferPool?
        CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &pool)
        return pool
    }
}
