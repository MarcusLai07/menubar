//
//  DeskPlacementTests.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import Foundation
import Testing
@testable import Thaw

@Suite("Desktop widget places")
struct DeskPlacementTests {
    /// The MacBook, with a menu bar, and an external display above it to the right.
    private let laptop = DeskDisplay(
        id: "LAPTOP", name: "Built-in Retina Display",
        frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
        visibleFrame: CGRect(x: 0, y: 70, width: 1512, height: 879)
    )
    private let monitor = DeskDisplay(
        id: "W270", name: "W270 PRO",
        frame: CGRect(x: 1512, y: 300, width: 2560, height: 1440),
        visibleFrame: CGRect(x: 1512, y: 300, width: 2560, height: 1415)
    )
    private let size = CGSize(width: 320, height: 190)

    @Test("A place reads back the way it was written")
    func storedForm() {
        let place = DeskPlace(display: "W270", offset: CGPoint(x: 120.4, y: 64))
        #expect(place.stored == "W270|120|64")
        #expect(DeskPlace(stored: "W270|120|64") == DeskPlace(display: "W270", offset: CGPoint(x: 120, y: 64)))
        #expect(DeskPlace(stored: "|1|2") == nil)
        #expect(DeskPlace(stored: "120,64") == nil, "0.4.2's form isn't a place")
        #expect(DeskPlace(stored: nil) == nil)
    }

    @Test("A card sits at its distance from its own display's top-left corner")
    func ownDisplay() {
        let place = DeskPlace(display: "W270", offset: CGPoint(x: 100, y: 50))
        let frame = DeskPlacement.frame(for: place, size: size, displays: [laptop, monitor])
        #expect(frame == CGRect(x: 1612, y: 300 + 1440 - 50 - 190, width: 320, height: 190))
        #expect(DeskPlacement.place(of: frame!, displays: [laptop, monitor]) == place, "Saving it again gives the same place")
    }

    @Test("While its display is unplugged, a card goes to the main display at the same distance")
    func missingDisplay() {
        let place = DeskPlace(display: "W270", offset: CGPoint(x: 100, y: 50))
        let frame = DeskPlacement.frame(for: place, size: size, displays: [laptop])
        #expect(frame == CGRect(x: 100, y: 982 - 50 - 190, width: 320, height: 190))
        let far = DeskPlace(display: "W270", offset: CGPoint(x: 2400, y: 1300))
        let pulledIn = DeskPlacement.frame(for: far, size: size, displays: [laptop])!
        #expect(laptop.visibleFrame.contains(pulledIn), "Too far for the smaller display: pulled inside it")
        #expect(DeskPlacement.frame(for: place, size: size, displays: []) == nil)
    }

    @Test("A card on the display showing most of it is saved there; off every display, the nearest")
    func savingPlaces() {
        let straddling = CGRect(x: 1400, y: 500, width: 320, height: 190)
        #expect(DeskPlacement.place(of: straddling, displays: [laptop, monitor])?.display == "W270")
        let offscreen = CGRect(x: -900, y: 100, width: 320, height: 190)
        #expect(DeskPlacement.place(of: offscreen, displays: [laptop, monitor])?.display == "LAPTOP")
        #expect(DeskPlacement.place(of: straddling, displays: []) == nil)
    }

    @Test("Pulling inside an area moves the least, and a too-big frame keeps its top left")
    func clamping() {
        let area = CGRect(x: 0, y: 70, width: 1512, height: 879)
        #expect(DeskPlacement.clamp(CGRect(x: 1400, y: 900, width: 320, height: 190), into: area) == CGRect(x: 1192, y: 759, width: 320, height: 190))
        #expect(DeskPlacement.clamp(CGRect(x: 10, y: 100, width: 320, height: 190), into: area) == CGRect(x: 10, y: 100, width: 320, height: 190))
        let huge = DeskPlacement.clamp(CGRect(x: 500, y: 0, width: 2000, height: 1000), into: area)
        #expect(huge.minX == area.minX)
        #expect(huge.maxY == area.maxY)
    }

    @Test("A card's frame: its place, else 0.4.2's corner, else the default")
    func cardFrames() {
        let displays = [laptop, monitor]
        let placed = DeskPlacement.cardFrame(.connection, place: "LAPTOP|10|100", legacy: "500,500", size: size, displays: displays)
        #expect(placed.origin == CGPoint(x: 10, y: 982 - 100 - 190))
        let legacy = DeskPlacement.cardFrame(.connection, place: nil, legacy: "500,500", size: size, displays: displays)
        #expect(legacy == CGRect(x: 500, y: 310, width: 320, height: 190))
        let fallback = DeskPlacement.cardFrame(.connection, place: nil, legacy: "9000,9000", size: size, displays: displays)
        #expect(fallback == DeskPlacement.defaultFrame(.connection, size: size, in: laptop.visibleFrame))
    }

    @Test("Cards start at the top right, clear of the icons, one under the other")
    func defaults() {
        let area = laptop.visibleFrame
        let status = DeskPlacement.defaultFrame(.serviceStatus, size: size, in: area)
        let connection = DeskPlacement.defaultFrame(.connection, size: size, in: area)
        #expect(status.maxX == area.maxX - DeskPlacement.iconColumn)
        #expect(status.maxY == area.maxY - DeskPlacement.margin)
        #expect(connection.maxY < status.minY)
        #expect(area.contains(status))
        #expect(area.contains(connection))
    }

    @Test("The timeline runs the full height of either edge of its display")
    func timeline() {
        #expect(DeskPlacement.edgeFrame(.left, width: 300, in: laptop.visibleFrame) == CGRect(x: 0, y: 70, width: 300, height: 879))
        #expect(DeskPlacement.edgeFrame(.right, width: 300, in: monitor.visibleFrame) == CGRect(x: 3772, y: 300, width: 300, height: 1415))
        #expect(DeskPlacement.timelineDisplay("W270", in: [laptop, monitor])?.id == "W270")
        #expect(DeskPlacement.timelineDisplay("GONE", in: [laptop, monitor])?.id == "LAPTOP")
        #expect(DeskPlacement.timelineDisplay(nil, in: [laptop, monitor])?.id == "LAPTOP")
    }

    @Test("The Aurora fills the displays chosen, or the main one, and is marked across the top of each")
    func aurora() {
        let displays = [laptop, monitor]
        #expect(DeskPlacement.auroraDisplays(["W270"], in: displays).map(\.id) == ["W270"])
        #expect(DeskPlacement.auroraDisplays(["W270", "LAPTOP"], in: displays).map(\.id) == ["LAPTOP", "W270"], "In macOS's order")
        #expect(DeskPlacement.auroraDisplays(["GONE", "W270"], in: displays).map(\.id) == ["W270"], "An unplugged one is skipped")
        #expect(DeskPlacement.auroraDisplays(["GONE"], in: displays).map(\.id) == ["LAPTOP"], "None connected: the main one")
        #expect(DeskPlacement.auroraDisplays([], in: displays).map(\.id) == ["LAPTOP"])
        #expect(DeskPlacement.auroraDisplays([], in: []).isEmpty)
        for display in [laptop, monitor] {
            let marker = DeskPlacement.auroraFrame(in: display)
            #expect(display.visibleFrame.contains(marker), "Under the menu bar, on \(display.id)")
            #expect(abs(marker.midX - display.visibleFrame.midX) <= 1, "Centred")
            #expect(marker.minY > display.visibleFrame.midY, "In the top half, clear of the widgets lower down")
        }
    }

    @Test("A timeline dropped on a display goes to its nearer edge")
    func timelineDrops() {
        let displays = [laptop, monitor]
        #expect(DeskPlacement.timelineDrop(at: CGPoint(x: 3900, y: 900), displays: displays)! == ("W270", .right))
        #expect(DeskPlacement.timelineDrop(at: CGPoint(x: 1600, y: 900), displays: displays)! == ("W270", .left))
        #expect(DeskPlacement.timelineDrop(at: CGPoint(x: 1000, y: 400), displays: displays)! == ("LAPTOP", .right))
        #expect(DeskPlacement.timelineDrop(at: CGPoint(x: 700, y: 1100), displays: displays)?.display == "LAPTOP", "Dropped off every display: the nearest")
        #expect(DeskPlacement.timelineDrop(at: .zero, displays: []) == nil)
    }

    @Test("Each card saves its place under its own key, and remembers 0.4.2's")
    func keys() {
        #expect(DeskCardKind.serviceStatus.placeKey == "menubarDeskPlaceServiceStatus")
        #expect(DeskCardKind.connection.placeKey == "menubarDeskPlaceConnection")
        #expect(DeskCardKind.connection.legacyPlaceKey == "menubarDeskPlace.connection")
        #expect(DeskCardKind.serviceStatus.sizeKey == "menubarDeskSizeServiceStatus")
        #expect(DeskCardKind.encore.sizeKey == "menubarDeskEncoreSize", "Encore keeps the size it saved before")
    }

    // MARK: Sizes

    @Test("A size reads back the way it was written, and anything else isn't one")
    func storedSize() {
        #expect(DeskPlacement.stored(CGSize(width: 340.4, height: 212.6)) == "340|213")
        #expect(DeskPlacement.size(from: "340|213") == CGSize(width: 340, height: 213))
        #expect(DeskPlacement.size(from: "0|213") == nil)
        #expect(DeskPlacement.size(from: "340") == nil)
        #expect(DeskPlacement.size(from: "wide|tall") == nil)
        #expect(DeskPlacement.size(from: nil) == nil)
    }

    @Test("A resized card keeps its width and height within its limits")
    func cardSizes() {
        let rows = CGSize(width: 320, height: 166)
        #expect(DeskCardKind.serviceStatus.size(saved: nil, fallback: rows) == rows, "Never resized: its default")
        #expect(DeskCardKind.serviceStatus.size(saved: "480|120", fallback: rows) == CGSize(width: 480, height: 120), "Shorter than its rows")
        #expect(DeskCardKind.serviceStatus.size(saved: "2000|40", fallback: rows) == CGSize(width: 640, height: 94))
        #expect(DeskCardKind.connection.size(saved: "100|900", fallback: CGSize(width: 340, height: 212)) == CGSize(width: 300, height: 400))
        #expect(DeskCardKind.connection.size(saved: "340|120", fallback: CGSize(width: 340, height: 212)) == CGSize(width: 340, height: 120))
        #expect(DeskCardKind.encore.size(saved: "600|2000", fallback: CGSize(width: 460, height: 640)) == CGSize(width: 600, height: 1200))
        #expect(DeskCardKind.encore.size(saved: "100|100", fallback: CGSize(width: 460, height: 640)) == CGSize(width: 380, height: 320))
    }

    @Test("The timeline's width keeps within its range, and nothing saved is the default")
    func timelineWidths() {
        #expect(TimelineGeometry.width(saved: 0) == 300)
        #expect(TimelineGeometry.width(saved: 200) == 300, "Narrower would cut off the event card")
        #expect(TimelineGeometry.width(saved: 420) == 420)
        #expect(TimelineGeometry.width(saved: 900) == 520)
    }

    // MARK: The map

    @Test("The map fits every display, top down, and turns map points back into screen points")
    func mapLayout() {
        let layout = DeskMapLayout(displays: [laptop.frame, monitor.frame], fitting: CGSize(width: 424, height: 280), inset: 12)
        // The displays together are 4072 by 1740 points; 400 points of width is the tighter fit.
        #expect(layout.union == CGRect(x: 0, y: 0, width: 4072, height: 1740))
        #expect(abs(layout.scale - 400.0 / 4072) < 0.000_001)
        #expect(abs(layout.size.width - 424) < 0.001)
        #expect(layout.size.height < 280)
        let monitorOnMap = layout.mapRect(monitor.frame)
        #expect(abs(monitorOnMap.minY - 12) < 0.001, "The higher display touches the top")
        let laptopOnMap = layout.mapRect(laptop.frame)
        #expect(abs(laptopOnMap.maxY - (layout.size.height - 12)) < 0.001)
        let back = layout.globalRect(topLeft: monitorOnMap.origin, size: monitor.frame.size)
        #expect(abs(back.minX - monitor.frame.minX) < 0.001)
        #expect(abs(back.minY - monitor.frame.minY) < 0.001)
    }
}
