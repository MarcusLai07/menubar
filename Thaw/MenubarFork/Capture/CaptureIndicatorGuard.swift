//
//  CaptureIndicatorGuard.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import CoreGraphics
import MenuBarModel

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
/// The bar also shifts the other way: read while the indicator shows, but
/// photographed without it. Then no crop holds the pill, and every crop sits
/// the indicator's width off its item, holding the end of one icon and the
/// start of the next (seen 2026-11-19 on every hidden item but Wi-Fi). A
/// capture where most crops run into both of their sides is turned back too.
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

    /// Whether image holds a cut-off piece of the recording indicator.
    static func showsIndicator(_ image: CGImage) -> Bool {
        let width = image.width
        let height = image.height
        guard width > 2, height > 0,
              let context = CGContext(
                  data: nil,
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bytesPerRow: width * 4,
                  space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else {
            return false
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return false }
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

    /// One capture source's verdicts, with every crop turned back to "keep the
    /// prior picture" when one of them caught the indicator, or when the
    /// crops show the bar shifted under them.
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
        guard caught || isShifted(crops) else { return verdicts }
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
}

/// Saved pictures that are cut: an earlier build's that run into a side of
/// their crop, and any build's that run into both sides (a shifted capture,
/// see CaptureIndicatorGuard).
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
            if CaptureIndicatorGuard.isCutBothSides(capture) {
                return key // pieces of two icons, whichever build took it
            }
            guard capture.isFromEarlierBuild else { return nil }
            let isCut = MenuBarItemImageCache.isClippedAtLeadingEdge(capture) || MenuBarItemImageCache.isClippedAtTrailingEdge(capture)
            return isCut ? key : nil
        }
    }
}
