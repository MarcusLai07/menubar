//
//  MenubarVisualizerModelTests.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import Foundation
import Testing
@testable import Thaw

@Suite("Menubar visualizer")
struct MenubarVisualizerModelTests {
    private let themeColors = MenubarWidgetColors(accent: ["#FF0000", "#00FF00"], tile: [], text: [], selectedText: [])

    @Test("The snapshot carries the settings the helper draws with")
    func snapshotOptions() {
        let snapshot = MenubarVisualizerModel.snapshot(style: .mirrored, size: .wide, colour: .menuBar, themeColors: themeColors)

        #expect(snapshot.visualizer == MenubarVisualizerOptions(style: "mirrored", bars: 12, colour: "menubar"))
        #expect(snapshot.colors == nil, "The menu bar colour needs no theme colours")
        #expect(snapshot.isHidden == nil)
    }

    @Test("The accent colour sends the theme's colours, when there is a theme")
    func accentColours() {
        #expect(MenubarVisualizerModel.snapshot(style: .spectrum, size: .compact, colour: .accent, themeColors: themeColors).colors == themeColors)
        #expect(MenubarVisualizerModel.snapshot(style: .spectrum, size: .compact, colour: .accent, themeColors: nil).colors == nil)
    }

    @Test("The menu ticks the current choices and every entry it offers is understood")
    func menu() throws {
        let snapshot = MenubarVisualizerModel.snapshot(style: .spectrum, size: .wide, colour: .accent, themeColors: nil)
        let entries = try #require(snapshot.menu)
        let checked = entries.filter { $0.isChecked == true }.compactMap(\.id)

        #expect(checked == ["style.spectrum", "size.wide", "colour.accent"])
        for id in entries.compactMap(\.id) {
            #expect(MenubarVisualizerModel.choice(id) != nil, "\(id) is handled")
        }
    }

    @Test("Menu choices parse; unknown ones don't")
    func choices() {
        #expect(MenubarVisualizerModel.choice("style.mirrored") == .style(.mirrored))
        #expect(MenubarVisualizerModel.choice("size.compact") == .size(.compact))
        #expect(MenubarVisualizerModel.choice("colour.menubar") == .colour(.menuBar))
        #expect(MenubarVisualizerModel.choice("audio") == .audioSettings)
        #expect(MenubarVisualizerModel.choice("off") == .turnOff)
        #expect(MenubarVisualizerModel.choice("style.loud") == nil)
        #expect(MenubarVisualizerModel.choice("style") == nil)
        #expect(MenubarVisualizerModel.choice("off.now") == nil)
        #expect(MenubarVisualizerModel.choice("") == nil)
    }

    @Test("The visualizer has its own named helper, and its settings use the snapshot's short key")
    func channel() throws {
        #expect(MenubarWidgetChannel.bundleURL(.visualizer, in: URL(filePath: "/A.app")).path
            == "/A.app/Contents/Library/Extras/Visualizer.app")
        #expect(MenubarWidgetChannel.autosaveName(.visualizer) == "Menubar.Visualizer")

        let data = try JSONEncoder().encode(MenubarWidgetSnapshot(visualizer: MenubarVisualizerOptions(style: "spectrum", bars: 7, colour: "menubar")))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let options = try #require(object["visualizer"] as? [String: Any])
        #expect(Set(options.keys) == ["style", "bars", "colour"])
    }
}
