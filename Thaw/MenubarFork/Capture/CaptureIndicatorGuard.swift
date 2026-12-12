//
//  CaptureIndicatorGuard.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import CoreGraphics
import MenuBarModel
import os

/// Keeps macOS's screen-recording indicator out of item pictures (Thaw issue #1454).
///
/// Thaw photographs the menu bar with ScreenCaptureKit, which makes macOS show
/// its purple recording indicator. When the indicator appears after Thaw has
/// read where the items are, it pushes them aside, so the crops are cut from
/// the wrong places. One item's crop then holds part of the purple pill, and
/// its neighbours' crops hold slices of the icons beside them. The pill is easy
/// to recognise, so a capture with it in some item's crop is turned back
/// whole, and each item keeps the picture it had.
///
/// Crops that sit a fixed distance off their items, holding the end of one icon
/// and the start of the next, are turned back too (isShifted(_:), isStraddle(_:)).
/// They were first put down to the indicator, but the indicator sits right of
/// Wi-Fi, whose picture was never cut. They came from positions and pixels read
/// from two different desktops' bars; DrawnSeating says how that was fixed. These
/// checks stay as a backstop.
nonisolated enum CaptureIndicatorGuard {
    /// The pill's colour, about RGB 116, 124, 244, measured on macOS 27.2.
    static let indicatorRed = 116
    static let indicatorGreen = 124
    static let indicatorBlue = 244
    /// How far each channel may be from it, which keeps out similar blues such as Discord's.
    static let channelTolerance = 20
    /// The share of a picture's solid pixels that have to be the pill's colour.
    static let minimumShare = 0.3
    /// Fewest pill-coloured pixels, so a speck of that colour in an icon doesn't count.
    static let minimumPixels = 40
    /// Fewest pill-coloured pixels in the first or last column: the pill shows
    /// up cut off by the crop, where an icon of that colour has a margin.
    static let minimumEdgePixels = 4

    /// Whether a picture already kept should give way to any new one: it
    /// holds a piece of the indicator (showsIndicator(_:)) or the ends of two
    /// icons (isStraddle(_:)). Thaw asks this about the same kept pictures each
    /// time it weighs a new one, up to 30 times a second while the Menubar Bar,
    /// search or Settings is open, so each picture's answer is remembered.
    static func isSpoiled(_ kept: MenuBarItemGlyphCapture) -> Bool {
        let image = kept.cgImage
        let key = ObjectIdentifier(image)
        if let known = keptChecks.withLock({ $0[key] }), known.image === image, known.scale == kept.scale {
            return known.isSpoiled
        }
        let spoiled = showsIndicator(image) || isStraddle(kept)
        keptChecks.withLock { checks in
            if checks.count >= keptCheckLimit {
                checks.removeAll()
            }
            checks[key] = KeptCheck(image: image, scale: kept.scale, isSpoiled: spoiled)
        }
        return spoiled
    }

    /// One kept picture's answer. The picture is held with it, so while it's
    /// remembered no new picture can take its identity.
    private struct KeptCheck: @unchecked Sendable {
        let image: CGImage
        let scale: CGFloat
        let isSpoiled: Bool
    }

    /// More pictures than a menu bar has; past it, every answer is forgotten at once.
    static let keptCheckLimit = 128
    private static let keptChecks = OSAllocatedUnfairLock(initialState: [ObjectIdentifier: KeptCheck]())

    /// Whether image holds a cut-off piece of the recording indicator.
    static func showsIndicator(_ image: CGImage) -> Bool {
        let width = image.width
        let height = image.height
        guard let context = rgbaContext(image), let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return false }
        var solid = 0
        var pill = 0
        var pillAtEdge = 0
        for y in 0 ..< height {
            for x in 0 ..< width {
                let pixel = (y * width + x) * 4
                guard data[pixel + 3] > 200 else { continue }
                solid += 1
                guard isIndicatorColor(red: Int(data[pixel]), green: Int(data[pixel + 1]), blue: Int(data[pixel + 2])) else { continue }
                pill += 1
                if x == 0 || x == width - 1 {
                    pillAtEdge += 1
                }
            }
        }
        return pill >= minimumPixels && Double(pill) >= Double(solid) * minimumShare && pillAtEdge >= minimumEdgePixels
    }

    /// A context with image drawn into it as RGBA bytes, four to a pixel, row by
    /// row, or nil when the image is under three pixels wide or has no height.
    private static func rgbaContext(_ image: CGImage) -> CGContext? {
        guard image.width > 2, image.height > 0,
              let context = CGContext(
                  data: nil,
                  width: image.width,
                  height: image.height,
                  bitsPerComponent: 8,
                  bytesPerRow: image.width * 4,
                  space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else {
            return nil
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return context
    }

    static func isIndicatorColor(red: Int, green: Int, blue: Int) -> Bool {
        abs(red - indicatorRed) <= channelTolerance
            && abs(green - indicatorGreen) <= channelTolerance
            && abs(blue - indicatorBlue) <= channelTolerance
    }

    /// Fewest crops cut on both sides before a source counts as shifted, so
    /// one icon that really draws edge to edge doesn't turn a capture back.
    static let minimumShiftedCrops = 2

    /// Whether capture's ink runs into both sides of its crop: the end of one
    /// icon and the start of the next. No real item measured on 2026-11-19
    /// did; the battery and the clock touch one side.
    static func isCutBothSides(_ capture: MenuBarItemGlyphCapture) -> Bool {
        MenuBarItemImageCache.isClippedAtLeadingEdge(capture) && MenuBarItemImageCache.isClippedAtTrailingEdge(capture)
    }

    /// Whether at least half of one source's crops, and at least two, are cut on both sides.
    static func isShifted(_ crops: [MenuBarItemGlyphCapture]) -> Bool {
        let cut = crops.count(where: isCutBothSides)
        return cut >= minimumShiftedCrops && cut * 2 >= crops.count
    }

    /// Fewest points of empty columns between the two pieces of a crop that holds parts of two icons.
    static let minimumStraddleGap: CGFloat = 3

    /// Whether capture runs into both of its sides with an empty band between: the end
    /// of one icon and the start of the next. One icon drawn edge to edge has no such
    /// band. The four measured on 2026-11-19 on a 1x display had bands of 13 to 18 points.
    ///
    /// isShifted(_:) needs two such crops from one source, but Capture Hidden Items
    /// also took them from sources with one, so a straddle counts on its own.
    static func isStraddle(_ capture: MenuBarItemGlyphCapture) -> Bool {
        guard capture.scale > 0, isCutBothSides(capture) else { return false }
        return CGFloat(widestInnerGap(capture.cgImage)) / capture.scale >= minimumStraddleGap
    }

    /// The widest run of columns with no ink between the first and the last inked
    /// column, in pixels. Ink is what MenuBarItemImageCache.inkBounds(of:) counts.
    static func widestInnerGap(_ image: CGImage) -> Int {
        let width = image.width
        let height = image.height
        guard let context = rgbaContext(image), let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return 0 }
        let inked = (0 ..< width).map { column in
            (0 ..< height).contains { data[($0 * width + column) * 4 + 3] > 12 }
        }
        guard let first = inked.firstIndex(of: true), let last = inked.lastIndex(of: true) else { return 0 }
        var widest = 0
        var run = 0
        for column in first ... last {
            run = inked[column] ? 0 : run + 1
            widest = max(widest, run)
        }
        return widest
    }

    /// Whether capture's ink runs into its left or right side.
    static func runsIntoASide(_ capture: MenuBarItemGlyphCapture) -> Bool {
        MenuBarItemImageCache.isClippedAtLeadingEdge(capture) || MenuBarItemImageCache.isClippedAtTrailingEdge(capture)
    }

    /// One capture source's verdicts, with every crop turned back to "keep the
    /// prior picture" when one of them caught the indicator, or when the
    /// crops show the bar shifted under them.
    ///
    /// A source with a straddle (see isStraddle(_:)) but not enough of them for
    /// that loses only its crops that run into a side: they were cut from the same
    /// shifted picture, as a one-sided slice of an icon. Its clean crops stay.
    ///
    /// - Parameter isIndicator: Whether an item is the indicator itself, whose
    ///   own picture would hold the pill rightly.
    static func screened<Item>(
        _ verdicts: [(item: Item, verdict: AXCropRules.Verdict)],
        isIndicator: (Item) -> Bool
    ) -> [(item: Item, verdict: AXCropRules.Verdict)] {
        let crops = verdicts.compactMap { item, verdict -> MenuBarItemGlyphCapture? in
            guard !isIndicator(item), case let .cropped(glyph, _) = verdict else { return nil }
            return glyph
        }
        let caught = crops.contains { showsIndicator($0.cgImage) }
        if caught || isShifted(crops) {
            MenuBarItemImageCache.diagLog.debug(
                caught
                    ? "axBoundsCapture: the recording indicator appeared in an item's crop, so the bar moved mid-capture; " +
                    "keeping every prior picture from this source"
                    : "axBoundsCapture: most crops run into both of their sides, so the bar shifted under them; " +
                    "keeping every prior picture from this source"
            )
            return verdicts.map { item, verdict in
                if case .cropped = verdict {
                    return (item, .rejected(.keepPrior))
                }
                return (item, verdict)
            }
        }
        guard crops.contains(where: isStraddle) else { return verdicts }
        MenuBarItemImageCache.diagLog.debug(
            "axBoundsCapture: a crop holds the ends of two icons, so the bar shifted under it; " +
                "keeping the prior picture of every crop from this source that runs into a side"
        )
        return verdicts.map { item, verdict in
            guard !isIndicator(item), case let .cropped(glyph, _) = verdict, runsIntoASide(glyph) else {
                return (item, verdict)
            }
            return (item, .rejected(.keepPrior))
        }
    }
}

/// Saved pictures that are cut: an earlier build's that run into a side of
/// their crop, and any build's that hold the ends of two icons (see
/// CaptureIndicatorGuard.isStraddle(_:)). An icon that fills its crop from
/// side to side has no gap in it and stays.
///
/// Thaw keeps a hidden item's picture from an earlier build until it takes a
/// new one. Before beta 7 it saved pictures cut off mid-slide, and Capture
/// Hidden Items never retakes some items, such as Wi-Fi, which Control Center
/// manages, so their slices stayed for good. Without its picture an item
/// shows its app or symbol icon until a good picture is taken.
@MainActor
enum EarlierBuildPictures {
    /// Drops the cut ones from cache and saves it.
    /// - Returns: How many were dropped.
    @discardableResult
    static func dropCut(from cache: MenuBarItemImageCache) -> Int {
        let cut = cutKeys(in: cache.capturesByTag)
        guard !cut.isEmpty else { return 0 }
        for tag in cut {
            cache.removeCapture(for: tag)
        }
        cache.saveToDisk()
        MenuBarItemImageCache.diagLog.info("Dropped \(cut.count) cut picture(s) saved by an earlier build")
        return cut.count
    }

    nonisolated static func cutKeys<Key: Hashable>(in captures: [Key: MenuBarItemGlyphCapture]) -> [Key] {
        captures.compactMap { key, capture in
            if CaptureIndicatorGuard.isStraddle(capture) {
                return key // pieces of two icons, whichever build took it
            }
            guard capture.isFromEarlierBuild else { return nil }
            return CaptureIndicatorGuard.runsIntoASide(capture) ? key : nil
        }
    }
}
