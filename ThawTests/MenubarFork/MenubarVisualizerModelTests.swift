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

    private func settings(
        inMenuBar: Bool = true,
        colour: MenubarVisualizerColour = .menuBar,
        desktop: Set<MenubarVisualizerDeskWidget> = [],
        desktopColours: MenubarVisualizerDeskColours = .violet,
        isMoving: Bool = false
    ) -> MenubarVisualizerModel.Settings {
        MenubarVisualizerModel.Settings(
            inMenuBar: inMenuBar, style: .mirrored, size: .wide, colour: colour,
            desktop: desktop, desktopColours: desktopColours, isMoving: isMoving
        )
    }

    @Test("The snapshot carries the settings the helper draws with")
    func snapshotOptions() {
        let snapshot = MenubarVisualizerModel.snapshot(settings(desktop: [.wave, .bars], desktopColours: .mint, isMoving: true), themeColors: themeColors)

        #expect(snapshot.visualizer == MenubarVisualizerOptions(
            style: "mirrored", bars: 12, colour: "menubar", desktop: ["bars", "wave"], desktopColours: "mint", moving: true
        ))
        #expect(snapshot.colors == nil, "Neither the menu bar colour nor Mint needs the theme's colours")
        #expect(snapshot.isHidden == false)
    }

    @Test("Places chosen in Settings' map ride along in the snapshot")
    func places() {
        var withPlaces = settings(desktop: [.ring])
        let request = MenubarVisualizerPlaces(serial: 7, frames: ["ring": "{{10, 20}, {320, 320}}"])
        withPlaces.places = request
        #expect(MenubarVisualizerModel.snapshot(withPlaces, themeColors: nil).visualizer?.places == request)
        #expect(MenubarVisualizerModel.snapshot(settings(desktop: [.ring]), themeColors: nil).visualizer?.places == nil)
    }

    @Test("A desktop widget faded in its look sends its opacity; fully opaque ones send none")
    func opacity() {
        var faded = settings(desktop: [.ring, .bars])
        faded.desktopOpacity = [.ring: 0.6, .bars: 1]
        #expect(MenubarVisualizerModel.snapshot(faded, themeColors: nil).visualizer?.desktopOpacity == ["ring": 0.6])
        faded.desktopOpacity = [.ring: 1]
        #expect(MenubarVisualizerModel.snapshot(faded, themeColors: nil).visualizer?.desktopOpacity == nil)
    }

    @Test("The app's sizes and first places for the desktop widgets fit the area")
    func deskGeometry() {
        let area = CGRect(x: 0, y: 25, width: 1440, height: 875)
        for widget in MenubarVisualizerDeskWidget.allCases {
            let frame = widget.defaultFrame(in: area)
            #expect(area.contains(frame), "\(widget)")
            #expect(frame.size == widget.deskSize)
        }
    }

    @Test("With only desktop widgets on, the helper runs but its menu bar item hides")
    func desktopOnly() {
        let onlyDesktop = settings(inMenuBar: false, desktop: [.ring])
        #expect(onlyDesktop.isActive)
        #expect(MenubarVisualizerModel.snapshot(onlyDesktop, themeColors: nil).isHidden == true)
        #expect(!settings(inMenuBar: false).isActive, "Nothing on: the helper isn't needed")
    }

    @Test("Either accent sends the theme's colours, when there is a theme")
    func accentColours() {
        #expect(MenubarVisualizerModel.snapshot(settings(colour: .accent), themeColors: themeColors).colors == themeColors)
        #expect(MenubarVisualizerModel.snapshot(settings(desktop: [.bars], desktopColours: .accent), themeColors: themeColors).colors == themeColors)
        #expect(MenubarVisualizerModel.snapshot(settings(desktopColours: .accent), themeColors: themeColors).colors == nil,
                "A desktop accent with no desktop widgets needs nothing")
        #expect(MenubarVisualizerModel.snapshot(settings(colour: .accent), themeColors: nil).colors == nil)
    }

    @Test("The menu ticks the current choices and every entry it offers is understood")
    func menu() throws {
        let snapshot = MenubarVisualizerModel.snapshot(settings(colour: .accent, desktop: [.ring], isMoving: true), themeColors: nil)
        let entries = try #require(snapshot.menu)
        let checked = entries.filter { $0.isChecked == true }.compactMap(\.id)

        #expect(checked == ["style.mirrored", "size.wide", "colour.accent", "desktop.ring", "moving"])
        for id in entries.compactMap(\.id) {
            #expect(MenubarVisualizerModel.choice(id) != nil, "\(id) is handled")
        }
        let moving = try #require(entries.first { $0.id == "moving" })
        #expect(moving.isEnabled == true)
        let idle = MenubarVisualizerModel.snapshot(settings(), themeColors: nil).menu?.first { $0.id == "moving" }
        #expect(idle?.isEnabled == false, "Nothing to move without desktop widgets")
    }

    @Test("Menu choices parse; unknown ones don't")
    func choices() {
        #expect(MenubarVisualizerModel.choice("style.mirrored") == .style(.mirrored))
        #expect(MenubarVisualizerModel.choice("size.compact") == .size(.compact))
        #expect(MenubarVisualizerModel.choice("colour.menubar") == .colour(.menuBar))
        #expect(MenubarVisualizerModel.choice("desktop.wave") == .desktop(.wave))
        #expect(MenubarVisualizerModel.choice("moving") == .moving)
        #expect(MenubarVisualizerModel.choice("audio") == .audioSettings)
        #expect(MenubarVisualizerModel.choice("off") == .turnOff)
        #expect(MenubarVisualizerModel.choice("style.loud") == nil)
        #expect(MenubarVisualizerModel.choice("desktop.clock") == nil)
        #expect(MenubarVisualizerModel.choice("style") == nil)
        #expect(MenubarVisualizerModel.choice("off.now") == nil)
        #expect(MenubarVisualizerModel.choice("") == nil)
    }

    @Test("Desktop widgets are stored as a list in a fixed order, ignoring unknown names")
    func storedDesktopList() {
        #expect(MenubarVisualizerDeskWidget.string(from: [.wave, .bars]) == "bars,wave")
        #expect(MenubarVisualizerDeskWidget.set(from: "wave,clock,ring") == [.wave, .ring])
        #expect(MenubarVisualizerDeskWidget.set(from: nil).isEmpty)
        #expect(MenubarVisualizerDeskWidget.set(from: "").isEmpty)
    }

    @Test("The visualizer has its own named helper, and its settings use the snapshot's short keys")
    func channel() throws {
        #expect(MenubarWidgetChannel.bundleURL(.visualizer, in: URL(filePath: "/A.app")).path
            == "/A.app/Contents/Library/Extras/Visualizer.app")
        #expect(MenubarWidgetChannel.autosaveName(.visualizer) == "Menubar.Visualizer")

        let options = MenubarVisualizerOptions(style: "spectrum", bars: 7, colour: "menubar", desktop: ["ring"], desktopColours: "ocean", moving: false)
        let data = try JSONEncoder().encode(MenubarWidgetSnapshot(visualizer: options))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let keys = try #require(object["visualizer"] as? [String: Any]).keys
        #expect(Set(keys) == ["style", "bars", "colour", "desktop", "desktopColours", "moving"])
    }

    @Test("The Aurora's settings ride along under the keys the helper reads, and run the helper on their own")
    func aurora() throws {
        var away = settings(inMenuBar: false)
        away.awayMinutes = 10
        #expect(away.isActive)
        #expect(MenubarVisualizerModel.snapshot(away, themeColors: nil).visualizer?.awayMinutes == 10)
        #expect(MenubarVisualizerModel.snapshot(away, themeColors: nil).isHidden == true, "Nothing in the menu bar")

        var locked = settings(inMenuBar: false)
        locked.onLockScreen = true
        #expect(locked.isActive)
        let options = try #require(MenubarVisualizerModel.snapshot(locked, themeColors: nil).visualizer)
        #expect(options.lockScreen == true)
        #expect(options.awayMinutes == nil)

        var behind = settings(inMenuBar: false)
        behind.auroraOnDesktop = true
        #expect(behind.isActive, "Behind the windows alone runs the helper")
        #expect(MenubarVisualizerModel.snapshot(behind, themeColors: nil).visualizer?.auroraDesktop == true)

        let off = try #require(MenubarVisualizerModel.snapshot(settings(), themeColors: nil).visualizer)
        #expect(off.awayMinutes == nil && off.lockScreen == nil && off.auroraDesktop == nil && off.auroraDisplays == nil,
                "Off sends nothing, so the snapshot is as it was")

        locked.auroraDisplays = ["W270", "LAPTOP"]
        #expect(MenubarVisualizerModel.snapshot(locked, themeColors: nil).visualizer?.auroraDisplays == ["W270", "LAPTOP"])

        let sent = MenubarVisualizerOptions(awayMinutes: 5, lockScreen: true, auroraDesktop: true, auroraDisplays: ["W270"])
        let data = try JSONEncoder().encode(MenubarWidgetSnapshot(visualizer: sent))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(try #require(object["visualizer"] as? [String: Any]).keys) == ["awayMinutes", "lockScreen", "auroraDesktop", "auroraDisplays"])
    }

    @Test("The Aurora's displays are kept as a list, starting from the one display 0.8.0 saved")
    func auroraDisplayList() {
        #expect(MenubarAuroraDisplays.read(list: nil, legacy: nil).isEmpty, "Never chosen: the main display")
        #expect(MenubarAuroraDisplays.read(list: nil, legacy: "W270") == ["W270"], "0.8.0's choice carries over")
        #expect(MenubarAuroraDisplays.read(list: "LAPTOP,W270", legacy: "OLD") == ["LAPTOP", "W270"], "The list wins once saved")
        #expect(MenubarAuroraDisplays.read(list: "", legacy: "OLD").isEmpty)
        #expect(MenubarAuroraDisplays.string(["LAPTOP", "W270"]) == "LAPTOP,W270")
    }

    @Test("Ticking adds a display and clearing removes one, but never the last")
    func auroraDisplayTicks() {
        #expect(MenubarAuroraDisplays.setting("W270", on: true, in: [], main: "LAPTOP") == ["LAPTOP", "W270"], "Adding to the main display keeps it")
        #expect(MenubarAuroraDisplays.setting("W270", on: true, in: ["W270"], main: "LAPTOP") == ["W270"])
        #expect(MenubarAuroraDisplays.setting("LAPTOP", on: false, in: ["LAPTOP", "W270"], main: "LAPTOP") == ["W270"])
        #expect(MenubarAuroraDisplays.setting("W270", on: false, in: ["W270"], main: "LAPTOP") == ["W270"], "The last one stays")
        #expect(MenubarAuroraDisplays.setting("LAPTOP", on: false, in: [], main: "LAPTOP") == ["LAPTOP"])
    }

    @Test("Dragging the Aurora on the map moves it from one display to another")
    func auroraDisplayMoves() {
        #expect(MenubarAuroraDisplays.moving(from: "LAPTOP", to: "W270", in: [], main: "LAPTOP") == ["W270"])
        #expect(MenubarAuroraDisplays.moving(from: "LAPTOP", to: "TV", in: ["LAPTOP", "W270"], main: "LAPTOP") == ["TV", "W270"])
        #expect(MenubarAuroraDisplays.moving(from: "LAPTOP", to: "W270", in: ["LAPTOP", "W270"], main: "LAPTOP") == ["LAPTOP", "W270"],
                "Dropped on a display it already fills: nothing changes")
        #expect(MenubarAuroraDisplays.moving(from: "W270", to: "W270", in: ["W270"], main: "LAPTOP") == ["W270"])
    }

    @Test("A desktop accent sends the theme's colours when only the Aurora uses it")
    func auroraAccent() {
        var locked = settings(inMenuBar: false, desktopColours: .accent)
        locked.onLockScreen = true
        #expect(MenubarVisualizerModel.snapshot(locked, themeColors: themeColors).colors == themeColors)
    }

    @Test("A stored wait that isn't one of the choices reads as five minutes")
    func awayMinutes() {
        #expect(MenubarVisualizerModel.awayMinutes(stored: 15) == 15)
        #expect(MenubarVisualizerModel.awayMinutes(stored: 0) == 5, "Never set")
        #expect(MenubarVisualizerModel.awayMinutes(stored: 7) == 5)
    }
}
