//
//  VisualizerBarsTests.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import CoreGraphics
import Foundation
import Testing
@testable import ThawExtraHelper

@Suite("Visualizer bars")
struct VisualizerBarsTests {
    @Test("Each bar takes the loudest band in its share, leaving out the top sixth")
    func levels() {
        var bands = [Float](repeating: 0, count: 48)
        bands[0] = 0.9 // first bar's share
        bands[39] = 0.6 // last bar's share (bands 0..<40 are used)
        bands[47] = 1 // top sixth: ignored
        let levels = VisualizerBars.levels(bands: bands, count: 8)

        #expect(levels.count == 8)
        #expect(levels.first == 0.9)
        #expect(levels.last == 0.6)
        #expect(levels[1 ..< 7].allSatisfy { $0 == 0 })
    }

    @Test("More bars than bands, or nothing to show, stays in range")
    func edgeCases() {
        #expect(VisualizerBars.levels(bands: [0.5, 0.2], count: 4) == [0.5, 0.2, 0.2, 0.2])
        #expect(VisualizerBars.levels(bands: [], count: 4).isEmpty)
        #expect(VisualizerBars.levels(bands: [1], count: 0).isEmpty)
    }

    @Test("The bar count is kept within range, 7 when unset")
    func count() {
        #expect(VisualizerBars.clampedCount(nil) == 7)
        #expect(VisualizerBars.clampedCount(1) == 3)
        #expect(VisualizerBars.clampedCount(12) == 12)
        #expect(VisualizerBars.clampedCount(200) == 24)
    }

    @Test("The item is as wide as its bars and gaps, with padding")
    func length() {
        let bars: CGFloat = 7 * 2
        let gaps: CGFloat = 6 * 1.5
        let padding: CGFloat = 2 * 3
        #expect(VisualizerBars.length(bars: 7) == bars + gaps + padding)
    }

    @Test("Spectrum bars share a baseline; mirrored ones are centred; levels are clamped")
    func frames() {
        let quiet = VisualizerBars.frame(index: 0, level: 0, height: 22, mirrored: false)
        let loud = VisualizerBars.frame(index: 1, level: 1, height: 22, mirrored: false)
        #expect(quiet.minY == loud.minY)
        #expect(quiet.height == VisualizerBars.minHeight)
        #expect(loud.height == VisualizerBars.maxHeight)
        #expect(loud.minX == VisualizerBars.padding + VisualizerBars.barWidth + VisualizerBars.gap)

        let centred = VisualizerBars.frame(index: 0, level: 0.5, height: 22, mirrored: true)
        #expect(abs(centred.midY - 11) < 0.001)
        #expect(VisualizerBars.frame(index: 0, level: 7, height: 22, mirrored: false).height == VisualizerBars.maxHeight)
    }

    @Test("The helper reads the visualizer's settings from the app's snapshot")
    func readsOptions() throws {
        let json = #"{"menu":[{"id":"off","title":"Off"}],"visualizer":{"style":"mirrored","bars":12,"colour":"accent"}}"#
        let snapshot = try JSONDecoder().decode(MenubarWidgetSnapshot.self, from: Data(json.utf8))

        #expect(snapshot.visualizer == MenubarVisualizerOptions(style: "mirrored", bars: 12, colour: "accent"))
        #expect(MenubarWidgetChannel.widgetID(bundleIdentifier: "com.example.App.extra.visualizer") == "visualizer")
        #expect(MenubarWidgetChannel.autosaveName(widget: "visualizer") == "Menubar.Visualizer")
    }
}
