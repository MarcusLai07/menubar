//
//  CaptureIndicatorGuardTests.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import CoreGraphics
import Testing
@testable import Thaw

@Suite("Recording indicator in item pictures")
@MainActor
struct CaptureIndicatorGuardTests {
    private static let pill = CGColor(srgbRed: 116 / 255, green: 124 / 255, blue: 244 / 255, alpha: 1)
    private static let white = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)

    /// A transparent picture, 2x like a Retina crop, with draw's shapes on it.
    private func picture(width: Int = 54, height: Int = 48, _ draw: (CGContext) -> Void) throws -> CGImage {
        let context = try #require(CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        draw(context)
        return try #require(context.makeImage())
    }

    /// The pill as it appeared in Planner's picture: starting halfway in and cut off by the right edge.
    private func cutPill() throws -> CGImage {
        try picture { context in
            context.setFillColor(Self.pill)
            context.addPath(CGPath(roundedRect: CGRect(x: 28, y: 4, width: 60, height: 40), cornerWidth: 20, cornerHeight: 20, transform: nil))
            context.fillPath()
            context.setFillColor(Self.white)
            context.fill(CGRect(x: 44, y: 16, width: 8, height: 16))
        }
    }

    private func whiteGlyph() throws -> CGImage {
        try picture { context in
            context.setFillColor(Self.white)
            context.fill(CGRect(x: 0, y: 10, width: 54, height: 6))
            context.fill(CGRect(x: 20, y: 10, width: 6, height: 28))
        }
    }

    @Test("A cut-off piece of the purple pill is the indicator")
    func cutPillIsIndicator() throws {
        #expect(CaptureIndicatorGuard.showsIndicator(try cutPill()))
    }

    @Test("An icon of that colour with a margin, a white glyph, and a similar blue are not")
    func lookalikesAreNot() throws {
        let inside = try picture { context in
            context.setFillColor(Self.pill)
            context.fillEllipse(in: CGRect(x: 10, y: 6, width: 34, height: 36))
        }
        #expect(!CaptureIndicatorGuard.showsIndicator(inside), "Doesn't reach an edge")
        #expect(!CaptureIndicatorGuard.showsIndicator(try whiteGlyph()))
        let blurple = try picture { context in
            context.setFillColor(CGColor(srgbRed: 88 / 255, green: 101 / 255, blue: 242 / 255, alpha: 1))
            context.fill(CGRect(x: 20, y: 4, width: 34, height: 40))
        }
        #expect(!CaptureIndicatorGuard.showsIndicator(blurple), "Discord's blue is outside the tolerance")
    }

    @Test("One crop with the indicator turns back every crop from that source")
    func screenedTurnsBackTheSource() throws {
        let verdicts: [(item: String, verdict: AXCropRules.Verdict)] = try [
            ("planner", .cropped(MenuBarItemGlyphCapture(cgImage: cutPill(), scale: 2), cropRect: .zero)),
            ("neighbour", .cropped(MenuBarItemGlyphCapture(cgImage: whiteGlyph(), scale: 2), cropRect: CGRect(x: 54, y: 0, width: 54, height: 48))),
            ("missing", .rejected(.invalidate)),
        ]
        let screened = CaptureIndicatorGuard.screened(verdicts) { _ in false }
        #expect(screened.map(\.item) == ["planner", "neighbour", "missing"])
        for (item, verdict) in screened.prefix(2) {
            guard case .rejected(.keepPrior) = verdict else {
                Issue.record("\(item) should keep its prior picture")
                continue
            }
        }
        guard case .rejected(.invalidate) = screened[2].verdict else {
            Issue.record("A rejection stays as it was")
            return
        }
    }

    @Test("The indicator's own crop doesn't count, and a clean source passes untouched")
    func screenedLeavesCleanSources() throws {
        let verdicts: [(item: String, verdict: AXCropRules.Verdict)] = try [
            ("indicator", .cropped(MenuBarItemGlyphCapture(cgImage: cutPill(), scale: 2), cropRect: .zero)),
            ("neighbour", .cropped(MenuBarItemGlyphCapture(cgImage: whiteGlyph(), scale: 2), cropRect: CGRect(x: 54, y: 0, width: 54, height: 48))),
        ]
        let screened = CaptureIndicatorGuard.screened(verdicts) { $0 == "indicator" }
        for (item, verdict) in screened {
            guard case .cropped = verdict else {
                Issue.record("\(item) should keep its crop")
                continue
            }
        }
    }

    @Test("A saved picture of the indicator gives way to any new picture")
    func savedIndicatorLoses() throws {
        let saved = try MenuBarItemGlyphCapture(cgImage: cutPill(), scale: 2)
        // Shorter and narrower than the pill, which on its own would keep the saved one.
        let calendar = try MenuBarItemGlyphCapture(cgImage: picture(width: 30, height: 48) { context in
            context.setFillColor(Self.white)
            context.fill(CGRect(x: 4, y: 18, width: 22, height: 12))
        }, scale: 2)
        #expect(MenuBarItemImageCache.preferredCachedImage(existing: saved, candidate: calendar).cgImage === calendar.cgImage)
        #expect(MenuBarItemImageCache.preferredRevealedImage(existing: saved, candidate: calendar).cgImage === calendar.cgImage)
    }

    @Test("Of an earlier build's pictures, the ones running into a side are dropped")
    func earlierBuildCutPictures() throws {
        let sliver = try picture(width: 44, height: 66) { context in
            context.setFillColor(Self.white)
            context.fill(CGRect(x: 0, y: 20, width: 6, height: 26))
        }
        let whole = try picture(width: 44, height: 66) { context in
            context.setFillColor(Self.white)
            context.fill(CGRect(x: 10, y: 20, width: 24, height: 26))
        }
        let captures = [
            "wifi": MenuBarItemGlyphCapture(cgImage: sliver, scale: 2, isFromEarlierBuild: true),
            "focus": MenuBarItemGlyphCapture(cgImage: whole, scale: 2, isFromEarlierBuild: true),
            "battery": MenuBarItemGlyphCapture(cgImage: sliver, scale: 2),
        ]
        #expect(EarlierBuildPictures.cutKeys(in: captures) == ["wifi"], "This build's own pictures and whole ones stay")
    }

    /// The end of one icon at the left edge and the start of the next at the right, as a shifted crop holds.
    private func straddle() throws -> MenuBarItemGlyphCapture {
        try MenuBarItemGlyphCapture(cgImage: picture { context in
            context.setFillColor(Self.white)
            context.fill(CGRect(x: 0, y: 14, width: 10, height: 20))
            context.fill(CGRect(x: 40, y: 10, width: 14, height: 28))
        }, scale: 2)
    }

    /// An icon with a margin on both sides.
    private func centred() throws -> MenuBarItemGlyphCapture {
        try MenuBarItemGlyphCapture(cgImage: picture { context in
            context.setFillColor(Self.white)
            context.fill(CGRect(x: 12, y: 10, width: 30, height: 28))
        }, scale: 2)
    }

    private func crops(_ pictures: [MenuBarItemGlyphCapture]) -> [(item: String, verdict: AXCropRules.Verdict)] {
        pictures.enumerated().map { index, picture in
            ("item\(index)", .cropped(picture, cropRect: CGRect(x: index * 54, y: 0, width: 54, height: 48)))
        }
    }

    @Test("When most crops run into both sides, the bar shifted and the whole source is turned back")
    func shiftedSourceTurnsBack() throws {
        #expect(try CaptureIndicatorGuard.isCutBothSides(straddle()))
        #expect(try !CaptureIndicatorGuard.isCutBothSides(centred()))
        let screened = try CaptureIndicatorGuard.screened(crops([straddle(), straddle(), straddle(), centred()])) { _ in false }
        for (item, verdict) in screened {
            guard case .rejected(.keepPrior) = verdict else {
                Issue.record("\(item) should keep its prior picture")
                continue
            }
        }
    }

    /// One icon whose ink fills its crop from side to side, with no gap.
    private func edgeToEdge() throws -> MenuBarItemGlyphCapture {
        try MenuBarItemGlyphCapture(cgImage: picture { context in
            context.setFillColor(Self.white)
            context.fill(CGRect(x: 0, y: 14, width: 54, height: 20))
        }, scale: 2)
    }

    /// The start of an icon cut off by the right edge, with a margin on the left.
    private func oneSided() throws -> MenuBarItemGlyphCapture {
        try MenuBarItemGlyphCapture(cgImage: picture { context in
            context.setFillColor(Self.white)
            context.fill(CGRect(x: 36, y: 10, width: 18, height: 28))
        }, scale: 2)
    }

    @Test("One icon drawn edge to edge, or a minority of them, leaves the source alone")
    func fewEdgeToEdgeCropsPass() throws {
        #expect(try CaptureIndicatorGuard.isCutBothSides(edgeToEdge()))
        #expect(try !CaptureIndicatorGuard.isStraddle(edgeToEdge()), "No empty band between two pieces")
        for pictures in try [[edgeToEdge(), centred(), centred()], [edgeToEdge(), edgeToEdge(), centred(), centred(), centred()], [oneSided(), centred()]] {
            for (item, verdict) in CaptureIndicatorGuard.screened(crops(pictures), isIndicator: { _ in false }) {
                guard case .cropped = verdict else {
                    Issue.record("\(item) should keep its crop")
                    continue
                }
            }
        }
    }

    @Test("A saved picture cut on both sides gives way to any new picture, and is dropped whichever build took it")
    func savedStraddleLoses() throws {
        let saved = try straddle()
        let narrower = try MenuBarItemGlyphCapture(cgImage: picture(width: 30, height: 48) { context in
            context.setFillColor(Self.white)
            context.fill(CGRect(x: 4, y: 18, width: 22, height: 12))
        }, scale: 2)
        #expect(MenuBarItemImageCache.preferredCachedImage(existing: saved, candidate: narrower).cgImage === narrower.cgImage)
        #expect(MenuBarItemImageCache.preferredRevealedImage(existing: saved, candidate: narrower).cgImage === narrower.cgImage)
        let captures = try ["claude": straddle(), "planner": centred()]
        #expect(EarlierBuildPictures.cutKeys(in: captures) == ["claude"])
    }

    @Test("A kept picture's verdict is remembered per picture and scale, and matches the checks it stands for")
    func keptVerdictIsRemembered() throws {
        let cut = try straddle()
        #expect(CaptureIndicatorGuard.isSpoiled(cut))
        #expect(CaptureIndicatorGuard.isSpoiled(cut), "Asked again, the same answer")
        // The same pixels at a scale where the gap is under minimumStraddleGap points.
        let tiny = MenuBarItemGlyphCapture(cgImage: cut.cgImage, scale: 20)
        #expect(!CaptureIndicatorGuard.isStraddle(tiny))
        #expect(!CaptureIndicatorGuard.isSpoiled(tiny), "A new scale is checked again, not taken from the memo")
        #expect(try CaptureIndicatorGuard.isSpoiled(MenuBarItemGlyphCapture(cgImage: cutPill(), scale: 2)))
        #expect(try !CaptureIndicatorGuard.isSpoiled(centred()))
    }

    @Test("A crop holding the ends of two icons is turned back on its own, with the one-sided slices beside it")
    func straddleTurnsBackOnItsOwn() throws {
        #expect(try CaptureIndicatorGuard.isStraddle(straddle()))
        #expect(try !CaptureIndicatorGuard.isStraddle(centred()))
        let alone = try CaptureIndicatorGuard.screened(crops([straddle()])) { _ in false }
        guard case .rejected(.keepPrior) = alone[0].verdict else {
            Issue.record("A source with one crop, and that one a straddle, keeps the prior picture")
            return
        }
        let mixed = try CaptureIndicatorGuard.screened(crops([straddle(), oneSided(), centred(), centred()])) { _ in false }
        for (item, verdict) in mixed.prefix(2) {
            guard case .rejected(.keepPrior) = verdict else {
                Issue.record("\(item) runs into a side of a shifted capture and should keep its prior picture")
                continue
            }
        }
        for (item, verdict) in mixed.suffix(2) {
            guard case .cropped = verdict else {
                Issue.record("\(item) is whole and should keep its crop")
                continue
            }
        }
    }

    @Test("Spotlight's picture as Capture Hidden Items took it on a 1x display is a straddle")
    func measuredStraddle() throws {
        // 24 by 24 at 1x: the end of the keyboard icon in columns 0 to 6, the start of the magnifier from column 20.
        let spotlight = try MenuBarItemGlyphCapture(cgImage: picture(width: 24, height: 24) { context in
            context.setFillColor(Self.white)
            context.fill(CGRect(x: 0, y: 8, width: 7, height: 8))
            context.fill(CGRect(x: 20, y: 6, width: 4, height: 12))
        }, scale: 1)
        #expect(CaptureIndicatorGuard.widestInnerGap(spotlight.cgImage) == 13)
        #expect(CaptureIndicatorGuard.isStraddle(spotlight))
    }

    @Test("A saved icon that fills its crop edge to edge is not taken for two icons, and a blank doesn't replace it")
    func savedEdgeToEdgeIconStays() throws {
        let saved = try edgeToEdge()
        let blank = try MenuBarItemGlyphCapture(cgImage: picture { _ in }, scale: 2)
        #expect(MenuBarItemImageCache.preferredCachedImage(existing: saved, candidate: blank).cgImage === saved.cgImage)
        #expect(MenuBarItemImageCache.preferredRevealedImage(existing: saved, candidate: blank).cgImage === saved.cgImage)
        #expect(EarlierBuildPictures.cutKeys(in: ["calendar": saved]).isEmpty)
    }

    @Test("A picture of two icons' ends in the saved file isn't loaded, so it can't come back at every launch")
    func savedStraddleIsNotLoaded() throws {
        let cache = MenuBarItemImageCache()
        let claude = MenuBarItemTag(namespace: .string("com.anthropic.claudefordesktop"), title: "Item-0")
        let planner = MenuBarItemTag(namespace: .string("com.marcuslai.Planner"), title: "Calendar")
        #expect(try cache.mergeDiskCaptures([claude: straddle(), planner: centred()]) == 1)
        #expect(cache.capturesByTag[claude] == nil)
        #expect(cache.capturesByTag[planner] != nil)
    }
}
