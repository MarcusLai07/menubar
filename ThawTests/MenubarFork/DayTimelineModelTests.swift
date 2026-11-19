//
//  DayTimelineModelTests.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import Foundation
import Testing
@testable import Thaw

@Suite("Timeline")
struct DayTimelineModelTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// 19 November 2026 at hour:minute, UTC.
    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: 19, hour: hour, minute: minute))!
    }

    private func event(_ id: String, _ start: Date, _ end: Date, allDay: Bool = false) -> TimelineEvent {
        TimelineEvent(id: id, title: id, start: start, end: end, isAllDay: allDay, colorHex: nil, calendar: "Work", location: nil, joinURL: nil)
    }

    /// Working hours, 9:00 at y 0 and 18:00 at y 900: 100 points an hour.
    private var scale: TimelineScale {
        TimelineScale(day: at(12), hours: .working, calendar: calendar, top: 0, bottom: 900)
    }

    @Test("The covered hours span the strip, top to bottom")
    func scaleMapping() {
        #expect(scale.y(at(9)) == 0)
        #expect(scale.y(at(18)) == 900)
        #expect(scale.y(at(13, 30)) == 450)
        #expect(scale.y(at(8)) == -100, "Before the covered hours lands above the top")
        #expect(scale.date(atY: 250) == at(11, 30))
        #expect(scale.date(atY: -40) == at(9), "Past the ends, the nearest end")
        #expect(scale.contains(at(18)))
        #expect(!scale.contains(at(18, 1)))
    }

    @Test("A mark every quarter hour, numbered on the hour")
    func ticks() {
        let ticks = DayTimelineModel.ticks(scale, calendar: calendar)
        #expect(ticks.count == 9 * 4 + 1)
        #expect(ticks.compactMap(\.hour) == Array(9 ... 18))
        #expect(ticks[1] == TimelineTick(y: 25, hour: nil))

        let day = TimelineScale(day: at(12), hours: .wholeDay, calendar: calendar, top: 0, bottom: 960)
        let hours = DayTimelineModel.ticks(day, calendar: calendar).compactMap(\.hour)
        #expect(hours.first == 0)
        #expect(hours.last == 24, "Midnight at the bottom is the end of the day")
    }

    @Test("Overlapping events sit side by side; later ones reuse a free column")
    func lanes() {
        let events = [
            event("a", at(10), at(11)),
            event("b", at(10, 30), at(11, 30)),
            event("c", at(11), at(12)),
            event("d", at(10, 45), at(11, 15)),
        ]
        let lanes = DayTimelineModel.lanes(events)
        #expect(lanes == ["a": 0, "b": 1, "d": 2, "c": 0])
    }

    @Test("Only timed events inside the hours show, earliest first")
    func shown() {
        let events = [
            event("late", at(19), at(20)),
            event("allDay", at(0), at(23, 59), allDay: true),
            event("second", at(12), at(13)),
            event("first", at(8), at(9, 30)),
        ]
        #expect(DayTimelineModel.shown(events, in: scale).map(\.id) == ["first", "second"])
    }

    @Test("Labels close together are pushed apart, and none goes past the bottom")
    func labels() {
        let events = [event("a", at(10), at(11)), event("b", at(10, 5), at(11)), event("c", at(17, 55), at(18))]
        let labels = DayTimelineModel.labels(events, scale: scale, spacing: 17)
        #expect(labels.map(\.eventID) == ["a", "b", "c"])
        #expect(labels[0].y == 100)
        #expect(labels[1].y == 117, "Five minutes later would overlap, so it's pushed below")
        #expect(abs(labels[2].y - 891.67) < 0.01)
        let early = DayTimelineModel.labels([event("x", at(8), at(10))], scale: scale, spacing: 17)
        #expect(early.first?.y == 0, "An event from before the hours is labelled at the top")
        let crowded = DayTimelineModel.labels([event("y", at(17, 55), at(18)), event("z", at(17, 59), at(18))], scale: scale, spacing: 17)
        #expect(crowded.map(\.eventID) == ["y"])
    }

    @Test("Under way, next, and the event at a height")
    func findingEvents() {
        let events = [event("long", at(10), at(12)), event("short", at(11), at(11, 30)), event("later", at(15), at(16))]
        #expect(DayTimelineModel.current(events, at: at(11, 10)).map(\.id) == ["long", "short"])
        #expect(DayTimelineModel.next(events, after: at(11, 10))?.id == "later")
        #expect(DayTimelineModel.next(events, after: at(16)) == nil)
        #expect(DayTimelineModel.event(atY: 210, in: events, scale: scale, tolerance: 8)?.id == "short", "The shortest covering event wins")
        #expect(DayTimelineModel.event(atY: 594, in: events, scale: scale, tolerance: 8)?.id == "later", "Just above a start still finds it")
        #expect(DayTimelineModel.event(atY: 400, in: events, scale: scale, tolerance: 8) == nil)
    }

    @Test("Countdowns in minutes and hours")
    func words() {
        #expect(DayTimelineModel.countdown(to: at(11, 6), from: at(11)) == "in 6 min")
        #expect(DayTimelineModel.countdown(to: at(12, 5), from: at(11)) == "in 1 h 5 min")
        #expect(DayTimelineModel.countdown(to: at(13), from: at(11)) == "in 2 h")
        #expect(DayTimelineModel.countdown(to: at(11), from: at(11, 1)) == "now")
        #expect(DayTimelineModel.countdown(to: at(11, 0).addingTimeInterval(20), from: at(11)) == "in 1 min", "Part of a minute rounds up")
        #expect(DayTimelineModel.remaining(until: at(11, 6), from: at(11)) == "6 min left")
    }

    @Test("Video call links get a Join button; other links don't")
    func joinLinks() {
        let zoom = DayTimelineModel.joinURL(in: [nil, "Room 4", "Join: https://acme.zoom.us/j/123?pwd=x thanks"])
        #expect(zoom?.host() == "acme.zoom.us")
        #expect(DayTimelineModel.joinURL(in: ["https://meet.google.com/abc-defg-hij"])?.host() == "meet.google.com")
        #expect(DayTimelineModel.joinURL(in: ["https://example.com/zoom.us", "http://meet.google.com/abc"]) == nil, "Only https links on the services count")
        #expect(DayTimelineModel.joinURL(in: ["https://acme.slack.com/archives/C1"]) == nil)
        #expect(DayTimelineModel.joinURL(in: ["https://app.slack.com/huddle/T1/C1"]) != nil)
        #expect(DayTimelineModel.joinURL(in: ["https://teams.microsoft.com/l/meetup-join/1", "https://meet.google.com/x"])?.host() == "teams.microsoft.com", "The first one found wins")
    }

    // MARK: Geometry

    @Test("The right edge is the left edge mirrored")
    func geometry() {
        let left = TimelineGeometry(edge: .left, size: CGSize(width: 300, height: 1000))
        let right = TimelineGeometry(edge: .right, size: CGSize(width: 300, height: 1000))
        #expect(left.x(30) == 30)
        #expect(right.x(30) == 270)
        #expect(left.isInBand(10))
        #expect(!left.isInBand(100))
        #expect(right.isInBand(290))
        #expect(!right.isInBand(10))
    }

    @Test("The event card sits beside the ruler and stays inside the strip")
    func card() {
        let left = TimelineGeometry(edge: .left, size: CGSize(width: 300, height: 1000))
        let size = TimelineGeometry.cardSize
        #expect(left.cardFrame(atY: 500) == CGRect(x: 64, y: 500 - size.height / 2, width: size.width, height: size.height))
        #expect(left.cardFrame(atY: 0).minY == 8)
        #expect(left.cardFrame(atY: 1000).maxY == 992)
        let right = TimelineGeometry(edge: .right, size: CGSize(width: 300, height: 1000))
        #expect(right.cardFrame(atY: 500).maxX == 300 - TimelineGeometry.bandWidth)
    }

    @Test("All-day events push the hours down, three lines at most")
    func allDayRoom() {
        let geometry = TimelineGeometry(edge: .left, size: CGSize(width: 300, height: 1000))
        let none = geometry.scale(day: at(12), hours: .working, calendar: calendar, allDayCount: 0)
        let two = geometry.scale(day: at(12), hours: .working, calendar: calendar, allDayCount: 2)
        let many = geometry.scale(day: at(12), hours: .working, calendar: calendar, allDayCount: 9)
        #expect(two.top == none.top + 2 * TimelineGeometry.allDayLine)
        #expect(many.top == none.top + 3 * TimelineGeometry.allDayLine)
        #expect(none.bottom == 1000 - TimelineGeometry.bottomInset)
    }
}
