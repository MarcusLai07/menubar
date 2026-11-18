//
//  VisualizerAudio.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import Accelerate
import AudioToolbox
import CoreAudio
import Foundation
import OSLog
import Synchronization

/// Lock-free ring of mono samples with one writer (the audio thread) and one
/// reader (the drawing). Allocated once; nothing is allocated per callback.
final class VisualizerSampleRing: @unchecked Sendable {
    private static let capacity = 1 << 14
    private let mask = VisualizerSampleRing.capacity - 1
    private let storage: UnsafeMutablePointer<Float>
    private let written = Atomic<Int>(0)

    init() {
        storage = .allocate(capacity: Self.capacity)
        storage.initialize(repeating: 0, count: Self.capacity)
    }

    /// Audio thread: mixes every channel down to mono and appends it.
    func ingest(_ list: UnsafePointer<AudioBufferList>) {
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: list))
        guard let first = buffers.first, let firstData = first.mData else { return }
        var cursor = written.load(ordering: .relaxed)
        if buffers.count == 1 {
            // Interleaved: L R L R …
            let channels = max(1, Int(first.mNumberChannels))
            let frames = Int(first.mDataByteSize) / (MemoryLayout<Float>.size * channels)
            let data = firstData.assumingMemoryBound(to: Float.self)
            let scale = 1 / Float(channels)
            for frame in 0 ..< frames {
                var sum: Float = 0
                for channel in 0 ..< channels {
                    sum += data[frame * channels + channel]
                }
                storage[cursor & mask] = sum * scale
                cursor &+= 1
            }
        } else {
            // One buffer per channel.
            let count = buffers.count
            let frames = Int(first.mDataByteSize) / MemoryLayout<Float>.size
            let scale = 1 / Float(count)
            for frame in 0 ..< frames {
                var sum: Float = 0
                for index in 0 ..< count {
                    if let data = buffers[index].mData {
                        sum += data.assumingMemoryBound(to: Float.self)[frame]
                    }
                }
                storage[cursor & mask] = sum * scale
                cursor &+= 1
            }
        }
        written.store(cursor, ordering: .releasing)
    }

    /// Copies the newest `count` samples, oldest first.
    func copyLatest(_ count: Int, into destination: UnsafeMutablePointer<Float>) {
        let end = written.load(ordering: .acquiring)
        for index in 0 ..< count {
            let sample = end - count + index
            destination[index] = sample >= 0 ? storage[sample & mask] : 0
        }
    }
}

struct VisualizerTapError: Error, CustomStringConvertible {
    let description: String
}

/// What every app is playing, mixed, through a Core Audio process tap
/// (macOS 14.2 and later), with no virtual audio driver. macOS asks once
/// whether this helper may record system audio; until it may, the tap
/// delivers silence.
@MainActor
final class VisualizerAudioTap {
    let ring = VisualizerSampleRing()
    private(set) var sampleRate: Double = 48000
    private(set) var isRunning = false
    private(set) var failure: String?

    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "visualizer.audio", qos: .userInteractive)
    private var watchingOutput = false
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "ThawExtraHelper", category: "visualizer")

    func start() {
        guard !isRunning else { return }
        do {
            if aggregateID == kAudioObjectUnknown {
                try build()
            }
            try check(AudioDeviceStart(aggregateID, procID), "start the tap")
            isRunning = true
            failure = nil
        } catch {
            failure = "\(error)"
            logger.error("\(String(describing: error), privacy: .public)")
            teardown()
        }
        watchOutputDevice()
    }

    func stop() {
        guard isRunning else { return }
        AudioDeviceStop(aggregateID, procID)
        isRunning = false
    }

    private func build() throws {
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        description.uuid = UUID()
        description.name = "Visualizer"
        description.isPrivate = true
        description.muteBehavior = .unmuted

        var tap = AudioObjectID(kAudioObjectUnknown)
        try check(AudioHardwareCreateProcessTap(description, &tap), "create the process tap")
        tapID = tap

        var format = AudioStreamBasicDescription()
        try read(tap, kAudioTapPropertyFormat, into: &format)
        if format.mSampleRate > 0 {
            sampleRate = format.mSampleRate
        }

        var output = AudioObjectID(kAudioObjectUnknown)
        try read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, into: &output)
        let outputUID = try deviceUID(output)

        let settings: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Visualizer Tap",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapDriftCompensationKey: true,
                kAudioSubTapUIDKey: description.uuid.uuidString,
            ]],
        ]
        var aggregate = AudioObjectID(kAudioObjectUnknown)
        try check(AudioHardwareCreateAggregateDevice(settings as CFDictionary, &aggregate), "create the aggregate device")
        aggregateID = aggregate

        var proc: AudioDeviceIOProcID?
        try check(AudioDeviceCreateIOProcIDWithBlock(&proc, aggregate, queue, Self.ioBlock(ring: ring)), "attach the audio callback")
        procID = proc
    }

    /// Made outside the main actor: the block runs on the audio queue, and a
    /// closure formed in a main-actor method would trap there.
    private nonisolated static func ioBlock(ring: VisualizerSampleRing) -> AudioDeviceIOBlock {
        { _, input, _, _, _ in ring.ingest(input) }
    }

    private func teardown() {
        if aggregateID != kAudioObjectUnknown {
            if isRunning {
                AudioDeviceStop(aggregateID, procID)
            }
            if let procID {
                AudioDeviceDestroyIOProcID(aggregateID, procID)
            }
            AudioHardwareDestroyAggregateDevice(aggregateID)
        }
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
        }
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        tapID = AudioObjectID(kAudioObjectUnknown)
        procID = nil
        isRunning = false
    }

    /// Switching to AirPods and back replaces the device the tap is clocked
    /// from, so it's rebuilt.
    private func watchOutputDevice() {
        guard !watchingOutput else { return }
        watchingOutput = true
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, Self.outputListener(self))
    }

    private nonisolated static func outputListener(_ tap: VisualizerAudioTap) -> AudioObjectPropertyListenerBlock {
        { [weak tap] _, _ in
            Task { @MainActor in tap?.outputChanged() }
        }
    }

    private func outputChanged() {
        let wasRunning = isRunning
        teardown()
        if wasRunning {
            start()
        }
    }

    private func check(_ status: OSStatus, _ what: String) throws {
        if status != noErr {
            throw VisualizerTapError(description: "Couldn't \(what) (\(status))")
        }
    }

    private func read<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, into value: inout T) throws {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<T>.size)
        let status = withUnsafeMutableBytes(of: &value) {
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0.baseAddress!)
        }
        try check(status, "read audio property \(selector)")
    }

    private func deviceUID(_ device: AudioObjectID) throws -> String {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceUID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var uid: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutableBytes(of: &uid) {
            AudioObjectGetPropertyData(device, &address, 0, nil, &size, $0.baseAddress!)
        }
        try check(status, "read the output device's ID")
        guard let value = uid?.takeRetainedValue() else {
            throw VisualizerTapError(description: "The output device has no ID")
        }
        return value as String
    }
}

/// What every visualizer draws from, for one frame.
struct VisualizerFrame {
    /// 0…1, low to high.
    var bands: [Float]
    /// Each band's recent peak, falling slowly.
    var peaks: [Float]
    /// About 21 ms of the signal, -1…1 at a steady size.
    var wave: [Float]
    /// Overall loudness, 0…1.
    var level: Float
    /// Below about 160 Hz, 0…1.
    var bass: Float
    /// 1 on a kick, falling to 0.
    var beat: Float
}

/// One FFT per frame over the newest 2048 samples, folded into 48 bands
/// spaced evenly in octaves from 35 Hz to 16 kHz, each smoothed (quick to
/// rise, slow to fall) to 0…1, plus the waveform, loudness and beat. Every
/// buffer is allocated once. Every visualizer in the helper shares one, so
/// it runs at most once per display frame however many draw.
@MainActor
final class VisualizerAnalyzer {
    static let bandCount = 48
    static let waveCount = 256

    private let size = 2048
    private let log2Size: vDSP_Length = 11
    private let setup: FFTSetup
    private let window: UnsafeMutablePointer<Float>
    private let samples: UnsafeMutablePointer<Float>
    private let real: UnsafeMutablePointer<Float>
    private let imag: UnsafeMutablePointer<Float>
    private let power: UnsafeMutablePointer<Float>
    private var binLow = [Float](repeating: 0, count: bandCount)
    private var binHigh = [Float](repeating: 0, count: bandCount)
    private var tilt = [Float](repeating: 0, count: bandCount)
    private var configuredRate = 0.0
    private var lastUpdate: CFTimeInterval = 0
    private var bassEnd = 8
    private var bassAverage: Float = 0
    private var lastBeat: CFTimeInterval = 0
    private var waveGain: Float = 1

    private(set) var bands = [Float](repeating: 0, count: bandCount)
    private(set) var peaks = [Float](repeating: 0, count: bandCount)
    private(set) var wave = [Float](repeating: 0, count: waveCount)
    private(set) var level: Float = 0
    private(set) var bass: Float = 0
    private(set) var beat: Float = 0
    private(set) var loudestBand: Float = 0
    private(set) var silentFor: Double = 0

    var frame: VisualizerFrame {
        VisualizerFrame(bands: bands, peaks: peaks, wave: wave, level: level, bass: bass, beat: beat)
    }

    private static func buffer(_ count: Int) -> UnsafeMutablePointer<Float> {
        let pointer = UnsafeMutablePointer<Float>.allocate(capacity: count)
        pointer.initialize(repeating: 0, count: count)
        return pointer
    }

    init() {
        setup = vDSP_create_fftsetup(11, FFTRadix(kFFTRadix2))!
        window = Self.buffer(2048)
        samples = Self.buffer(2048)
        real = Self.buffer(1024)
        imag = Self.buffer(1024)
        power = Self.buffer(1024)
        vDSP_blkman_window(window, vDSP_Length(size), 0)
    }

    private func configure(sampleRate: Double) {
        configuredRate = sampleRate
        let binHz = sampleRate / Double(size)
        let low = 35.0
        let high = min(16000, sampleRate * 0.45)
        bassEnd = 1
        for band in 0 ..< Self.bandCount {
            let f0 = low * pow(high / low, Double(band) / Double(Self.bandCount))
            let f1 = low * pow(high / low, Double(band + 1) / Double(Self.bandCount))
            binLow[band] = Float(f0 / binHz)
            binHigh[band] = Float(f1 / binHz)
            // Music has far less energy up high; lift it ~3 dB an octave so the right side moves too.
            tilt[band] = Float(3 * log2(max(sqrt(f0 * f1), 60) / 100))
            if f1 <= 160 {
                bassEnd = band + 1
            }
        }
    }

    func update(now: CFTimeInterval, ring: VisualizerSampleRing, sampleRate: Double) {
        guard now - lastUpdate > 0.004 else { return } // another visualizer did this frame already
        let dt = Float(lastUpdate == 0 ? 1.0 / 30 : min(0.2, now - lastUpdate))
        lastUpdate = now
        if sampleRate != configuredRate {
            configure(sampleRate: sampleRate)
        }
        ring.copyLatest(size, into: samples)

        var rms: Float = 0
        vDSP_rmsqv(samples.advanced(by: size - 1024), 1, &rms, 1024)
        silentFor = rms < 0.0004 ? silentFor + Double(dt) : 0
        level += (min(1, rms * 5) - level) * min(1, dt * 12)

        updateWave(dt: dt) // before spectrum(), which windows the samples in place
        spectrum()
        fold(dt: dt)
        updateBeat(dt: dt, now: now)
    }

    /// ~21 ms of signal, started at a rising zero crossing so the line holds
    /// still, each point the average of four samples so hiss doesn't spike.
    private func updateWave(dt: Float) {
        var peak: Float = 0
        vDSP_maxmgv(samples.advanced(by: size - 1024), 1, &peak, 1024)
        let target: Float = peak > 0.01 ? min(6, 0.85 / peak) : waveGain
        waveGain += (target - waveGain) * min(1, dt * 2)
        var start = 0
        for index in 0 ..< 1000 where samples[index] <= 0 && samples[index + 1] > 0 {
            start = index
            break
        }
        for index in 0 ..< Self.waveCount {
            let base = start + index * 4 // at most 999 + 1020 + 3, inside the window
            let sample = (samples[base] + samples[base + 1] + samples[base + 2] + samples[base + 3]) * 0.25 * waveGain
            wave[index] += (sample - wave[index]) * 0.5
        }
    }

    private func updateBeat(dt: Float, now: CFTimeInterval) {
        bass = bands[0 ..< bassEnd].reduce(0, +) / Float(bassEnd)
        bassAverage += (bass - bassAverage) * min(1, dt * 1.5)
        if bass > 0.2, bass > bassAverage * 1.3, now - lastBeat > 0.22 {
            beat = 1
            lastBeat = now
        } else {
            beat = max(0, beat - dt * 4)
        }
    }

    /// Power in decibels for each FFT bin.
    private func spectrum() {
        let half = size / 2
        vDSP_vmul(samples, 1, window, 1, samples, 1, vDSP_Length(size))
        var split = DSPSplitComplex(realp: real, imagp: imag)
        samples.withMemoryRebound(to: DSPComplex.self, capacity: half) {
            vDSP_ctoz($0, 2, &split, 1, vDSP_Length(half))
        }
        vDSP_fft_zrip(setup, &split, 1, log2Size, FFTDirection(FFT_FORWARD))
        vDSP_zvmags(&split, 1, power, 1, vDSP_Length(half))
        var scale = 1 / Float(size * size)
        vDSP_vsmul(power, 1, &scale, power, 1, vDSP_Length(half))
        var floorPower: Float = 1e-12
        vDSP_vsadd(power, 1, &floorPower, power, 1, vDSP_Length(half))
        var reference: Float = 1
        vDSP_vdbcon(power, 1, &reference, power, 1, vDSP_Length(half), 0)
    }

    private func fold(dt: Float) {
        let floorDb: Float = -80
        let ceilingDb: Float = -22
        let attack = min(1, dt * 28)
        let release = min(1, dt * 6)
        let lastBin = size / 2 - 1
        var loudest: Float = 0
        for band in 0 ..< Self.bandCount {
            let low = binLow[band]
            let high = binHigh[band]
            var db: Float
            if high - low < 1 {
                // Narrower than one bin (the low end): interpolate between bins.
                let centre = max(1, (low + high) * 0.5)
                let index = min(Int(centre), lastBin - 1)
                let fraction = centre - Float(index)
                db = power[index] * (1 - fraction) + power[index + 1] * fraction
            } else {
                let first = max(1, Int(low))
                let last = max(first, min(Int(high), lastBin))
                db = -200
                for index in first ... last {
                    db = max(db, power[index])
                }
            }
            var value = min(1, max(0, (db + tilt[band] - floorDb) / (ceilingDb - floorDb)))
            value = value * value * (1.6 - 0.6 * value) // quiet bands stay low, loud ones reach the top
            let current = bands[band]
            let next = current + (value - current) * (value > current ? attack : release)
            bands[band] = next
            peaks[band] = max(next, peaks[band] - dt * 0.35)
            loudest = max(loudest, next)
        }
        loudestBand = loudest
    }
}
