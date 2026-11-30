//
//  LiveWallpaperRule.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import CoreGraphics

/// The live wallpaper's decisions, kept apart from AppKit and AVFoundation
/// so they can be tested without a screen or a video.
nonisolated enum LiveWallpaperRule {
    /// How much of a video goes to the lock screen. Longer clips only make a
    /// bigger file in Apple's folder; the aerial loops anyway.
    static let maxSeconds: Double = 60

    /// What can stop the video on the desktop.
    struct Conditions: Equatable {
        var isOn = false
        var hasVideo = false
        /// Some part of a live wallpaper window shows on some display.
        var isSeen = false
        var screensAsleep = false
        var isLocked = false
        /// False while another person's login has the screen.
        var sessionActive = true
        var lowPowerMode = false
        var onBattery = false
        var pausesOnBattery = true
    }

    /// Whether the desktop video plays. It rests whenever nobody could see
    /// it, and to save the battery when asked.
    static func plays(_ conditions: Conditions) -> Bool {
        conditions.isOn
            && conditions.hasVideo
            && conditions.isSeen
            && !conditions.screensAsleep
            && !conditions.isLocked
            && conditions.sessionActive
            && !conditions.lowPowerMode
            && !(conditions.onBattery && conditions.pausesOnBattery)
    }

    /// How a video is re-encoded for the lock screen.
    struct EncodePlan: Equatable {
        var width: Int
        var height: Int
        var frameRate: Int
        var baseLayerRate: Double
        var bitRate: Int
        var seconds: Double
    }

    /// The largest the lock screen gets, the size of Apple's own aerials.
    static let maxSize = CGSize(width: 3840, height: 2160)
    /// Apple's aerials are 240 frames a second. The lock screen speeds the
    /// video up as it locks and slows it to a still as it unlocks by stepping
    /// through its temporal layers (15, 30, 60, 120 and 240 frames a second),
    /// so a slower video stutters there. Frames are made up to fill the gaps.
    static let frameRate = 240
    /// The hardware encoder makes at most four layers at 240 frames a second
    /// (30, 60, 120 and 240); Apple's have a fifth at 15.
    static let baseLayerRate: Double = 30

    static func encodePlan(size: CGSize, seconds: Double, maxSeconds: Double = maxSeconds) -> EncodePlan {
        let scale = min(1, maxSize.width / max(size.width, 1), maxSize.height / max(size.height, 1))
        // HEVC wants even dimensions.
        let width = max(2, Int(size.width * scale) / 2 * 2)
        let height = max(2, Int(size.height * scale) / 2 * 2)
        // About 15 Mbit/s for 4K, near Apple's 12; made-up frames cost little. Never under 4 or over 30.
        let bits = Double(width * height * frameRate) * 0.0075
        let bitRate = Int(min(max(bits, 4_000_000), 30_000_000))
        let length = seconds.isFinite && seconds > 0 ? min(seconds, maxSeconds) : maxSeconds
        return EncodePlan(width: width, height: height, frameRate: frameRate, baseLayerRate: baseLayerRate, bitRate: bitRate, seconds: length)
    }

    /// One of the lock screen's frames, placed by FrameSlots.
    struct FrameSlot: Equatable {
        /// The frame's number, from 0 at the start.
        var index: Int
        /// How far it lies from the earlier frame toward the later one;
        /// 0 is the earlier frame as it is.
        var phase: Double
    }

    /// Lays the lock screen's frames, evenly spaced at the frame rate, over
    /// the video's own. Each one is either the video's frame just before it
    /// or made between that frame and the next.
    struct FrameSlots {
        let interval: Double
        private var next = 0

        init(frameRate: Int) {
            interval = 1 / Double(max(frameRate, 1))
        }

        /// The slots from the video's frame at `from` up to its next one at
        /// `to`, in order. Frames must come in order. A video faster than the
        /// frame rate leaves some frames without a slot, dropping them.
        mutating func between(_ from: Double, _ to: Double) -> [FrameSlot] {
            let span = to - from
            var slots: [FrameSlot] = []
            while time(of: next) < to - interval * 0.01 {
                var phase = span > 0 ? (time(of: next) - from) / span : 0
                // Close enough to the frame itself, or nothing to make between
                // frames that come at least as often as the slots.
                if phase < 0.02 || span <= interval * 1.01 {
                    phase = 0
                }
                slots.append(FrameSlot(index: next, phase: min(max(phase, 0), 1)))
                next += 1
            }
            return slots
        }

        /// The slots the last frame holds until `end`.
        mutating func through(_ end: Double) -> [Int] {
            var slots: [Int] = []
            while time(of: next) < end - interval * 0.01 {
                slots.append(next)
                next += 1
            }
            return slots
        }

        private func time(of index: Int) -> Double {
            Double(index) * interval
        }
    }
}
