//
//  DeskLayoutsTests.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import AppKit
import Testing
@testable import Thaw

@MainActor
@Suite("Desk layouts")
struct DeskLayoutsTests {
    private let laptop = DeskDisplay(
        id: "LAPTOP",
        name: "Built-in Retina Display",
        frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
        visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 949)
    )
    private let home = DeskDisplay(
        id: "HOME27",
        name: "27-inch",
        frame: CGRect(x: 1512, y: 0, width: 2560, height: 1440),
        visibleFrame: CGRect(x: 1512, y: 0, width: 2560, height: 1407)
    )
    private let work = DeskDisplay(
        id: "WORK24",
        name: "24-inch",
        frame: CGRect(x: -1920, y: 0, width: 1920, height: 1080),
        visibleFrame: CGRect(x: -1920, y: 0, width: 1920, height: 1047)
    )

    private let connection = DeskCardKind.connection.placeKey
    private let status = DeskCardKind.serviceStatus.placeKey

    /// A scratch store, so the tests neither read nor write the app's own.
    private func scratch() throws -> UserDefaults {
        let name = "DeskLayoutsTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    /// The Visualizer's helper, as a dictionary of frames and the requests sent to it.
    @MainActor
    private final class FakeHelper {
        var frames: [String: String] = [:]
        var requests: [[String: String]] = []

        /// Holds the fake strongly, so a test can make one just to pass it in.
        var visualizer: DeskLayouts.Visualizer {
            DeskLayouts.Visualizer(
                frames: { self.frames },
                request: { frames in
                    self.requests.append(frames)
                    self.frames.merge(frames) { $1 }
                }
            )
        }
    }

    @Test("A set of displays is named by its UUIDs, whatever their order")
    func setID() {
        #expect(DeskLayout.setID(of: ["HOME27", "LAPTOP"]) == "HOME27,LAPTOP")
        #expect(DeskLayout.setID(of: ["LAPTOP", "HOME27", "LAPTOP"]) == "HOME27,LAPTOP")
        #expect(DeskLayout.setID(of: []) == nil)
    }

    @Test("Each desk's monitor gets its widgets back where they were left there")
    func switchingDesks() throws {
        let defaults = try scratch()
        defaults.set("HOME27|900|40", forKey: connection)
        defaults.set("HOME27|900|300", forKey: status)
        let layouts = DeskLayouts(defaults: defaults, visualizer: FakeHelper().visualizer)
        layouts.start(displays: [laptop, home])

        // First time at work: the widgets start from home's layout, then are moved.
        layouts.displaysChanged(to: [laptop, work])
        #expect(defaults.string(forKey: connection) == "HOME27|900|40")
        defaults.set("WORK24|1500|60", forKey: connection)
        defaults.set("WORK24|1500|320", forKey: status)
        layouts.save()

        layouts.displaysChanged(to: [home, laptop])
        #expect(defaults.string(forKey: connection) == "HOME27|900|40")
        #expect(defaults.string(forKey: status) == "HOME27|900|300")

        layouts.displaysChanged(to: [laptop, work])
        #expect(defaults.string(forKey: connection) == "WORK24|1500|60")
        #expect(defaults.string(forKey: status) == "WORK24|1500|320")
    }

    @Test("A size reset at one desk stays reset there only")
    func resetSize() throws {
        let defaults = try scratch()
        let size = DeskCardKind.serviceStatus.sizeKey
        defaults.set("400|300", forKey: size)
        let layouts = DeskLayouts(defaults: defaults, visualizer: FakeHelper().visualizer)
        layouts.start(displays: [laptop, home])
        layouts.displaysChanged(to: [laptop, work])
        defaults.removeObject(forKey: size)
        layouts.save()

        layouts.displaysChanged(to: [laptop, home])
        #expect(defaults.string(forKey: size) == "400|300")
        layouts.displaysChanged(to: [laptop, work])
        #expect(defaults.object(forKey: size) == nil)
    }

    @Test("Displays changed while Menubar wasn't running bring their layout back at start")
    func changedWhileQuit() throws {
        let defaults = try scratch()
        defaults.set("HOME27|900|40", forKey: connection)
        let first = DeskLayouts(defaults: defaults, visualizer: FakeHelper().visualizer)
        first.start(displays: [laptop, home])
        first.displaysChanged(to: [laptop, work])
        defaults.set("WORK24|1500|60", forKey: connection)
        first.save()
        first.displaysChanged(to: [laptop, home])

        // Quit at home, opened again at work.
        let second = DeskLayouts(defaults: defaults, visualizer: FakeHelper().visualizer)
        second.start(displays: [laptop, work])
        #expect(defaults.string(forKey: connection) == "WORK24|1500|60")
        #expect(second.displays == "LAPTOP,WORK24")
    }

    @Test("Without displays, nothing changes")
    func noDisplays() throws {
        let defaults = try scratch()
        defaults.set("HOME27|900|40", forKey: connection)
        let layouts = DeskLayouts(defaults: defaults, visualizer: FakeHelper().visualizer)
        layouts.start(displays: [laptop, home])
        layouts.displaysChanged(to: [])
        #expect(layouts.displays == "HOME27,LAPTOP")
        #expect(defaults.string(forKey: connection) == "HOME27|900|40")
    }

    @Test("The Visualizer's widgets are asked back to their places on each desk's displays")
    func visualizerWidgets() throws {
        let defaults = try scratch()
        let helper = FakeHelper()
        let homeBars = NSStringFromRect(CGRect(x: 2000, y: 100, width: 520, height: 220))
        let workBars = NSStringFromRect(CGRect(x: -1500, y: 100, width: 520, height: 220))
        helper.frames = ["bars": homeBars]
        let layouts = DeskLayouts(defaults: defaults, visualizer: helper.visualizer)
        layouts.start(displays: [laptop, home])

        layouts.displaysChanged(to: [laptop, work])
        #expect(helper.requests.isEmpty)
        helper.frames["bars"] = workBars // dragged at work

        layouts.displaysChanged(to: [laptop, home])
        #expect(helper.requests.last == ["bars": homeBars])
        layouts.displaysChanged(to: [laptop, work])
        #expect(helper.requests.last == ["bars": workBars])
    }

    @Test("A Visualizer widget no connected display shows isn't asked for")
    func visualizerOffDisplay() {
        let layout: [String: Any] = [DeskLayout.visualizerEntry: [
            "bars": NSStringFromRect(CGRect(x: 2000, y: 100, width: 520, height: 220)),
            "ring": NSStringFromRect(CGRect(x: 100, y: 100, width: 320, height: 320)),
        ]]
        #expect(DeskLayout.visualizerFrames(layout, displays: [laptop.frame]).keys.sorted() == ["ring"])
    }

    @Test("A layout holds every card's place and size and the Timeline's place")
    func keys() {
        let keys = Set(DeskLayout.keys)
        for kind in DeskCardKind.allCases {
            #expect(keys.contains(kind.placeKey) && keys.contains(kind.sizeKey))
        }
        #expect(keys.isSuperset(of: [MenubarDesk.timelineDisplayKey, MenubarDesk.timelineEdgeKey, MenubarDesk.timelineWidthKey]))
    }
}
