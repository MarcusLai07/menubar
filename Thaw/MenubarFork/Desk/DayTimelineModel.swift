//
//  DayTimelineModel.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import Foundation

/// Which screen edge the timeline runs down.
nonisolated enum TimelineEdge: String, CaseIterable, Identifiable {
    case left
    case right

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .left: String(localized: "Left edge")
        case .right: String(localized: "Right edge")
        }
    }
}

/// The part of the day the timeline covers, top to bottom.
nonisolated enum TimelineHours: String, CaseIterable, Identifiable {
    case working
    case waking
    case wholeDay = "day"

    var id: String {
        rawValue
    }

    /// From the first hour to the last, which may be 24 (midnight after).
    var hours: ClosedRange<Int> {
        switch self {
        case .working: 9 ... 18
        case .waking: 7 ... 22
        case .wholeDay: 0 ... 24
        }
    }

    var title: String {
        switch self {
        case .working: String(localized: "Working hours, 9:00 to 18:00")
        case .waking: String(localized: "Waking hours, 7:00 to 22:00")
        case .wholeDay: String(localized: "The whole day")
        }
    }
}

/// A calendar event as the timeline draws it.
nonisolated struct TimelineEvent: Identifiable, Equatable {
    var id: String
    var title: String
    var start: Date
    var end: Date
    var isAllDay: Bool
    /// The calendar's colour as "#RRGGBB".
    var colorHex: String?
    var calendar: String
    var location: String?
    /// A video call's link, found in the event's address, place or notes.
    var joinURL: URL?
}

/// Maps the covered hours onto the strip's height, top to bottom.
nonisolated struct TimelineScale: Equatable {
    var start: Date
    var end: Date
    /// Where start and end sit, in points from the top of the strip.
    var top: CGFloat
    var bottom: CGFloat

    init(start: Date, end: Date, top: CGFloat, bottom: CGFloat) {
        self.start = start
        self.end = end
        self.top = top
        self.bottom = bottom
    }

    /// The covered hours of day, in calendar's time zone.
    init(day: Date, hours: TimelineHours, calendar: Calendar, top: CGFloat, bottom: CGFloat) {
        let midnight = calendar.startOfDay(for: day)
        let start = calendar.date(byAdding: .hour, value: hours.hours.lowerBound, to: midnight) ?? midnight
        let end = calendar.date(byAdding: .hour, value: hours.hours.upperBound, to: midnight) ?? midnight.addingTimeInterval(86400)
        self.init(start: start, end: end, top: top, bottom: bottom)
    }

    private var span: CGFloat {
        CGFloat(end.timeIntervalSince(start))
    }

    /// Where date sits; outside the covered hours it lands past top or bottom.
    func y(_ date: Date) -> CGFloat {
        guard span > 0 else { return top }
        return top + (bottom - top) * CGFloat(date.timeIntervalSince(start)) / span
    }

    /// The time at y, inside the covered hours.
    func date(atY y: CGFloat) -> Date {
        guard bottom > top else { return start }
        let clamped = min(max(y, top), bottom)
        return start.addingTimeInterval(TimeInterval((clamped - top) * span / (bottom - top)))
    }

    func contains(_ date: Date) -> Bool {
        date >= start && date <= end
    }
}

/// A mark on the ruler: every quarter hour, longer on the hour.
nonisolated struct TimelineTick: Equatable {
    var y: CGFloat
    /// The hour, on the hour; nil for the quarters between.
    var hour: Int?
}

/// A label beside the ruler, pushed down so labels don't overlap.
nonisolated struct TimelineLabel: Equatable {
    var eventID: String
    var y: CGFloat
}

/// The timeline's decisions: what goes where, which event is next and how
/// long until it starts.
nonisolated enum DayTimelineModel {
    static func ticks(_ scale: TimelineScale, calendar: Calendar) -> [TimelineTick] {
        var ticks: [TimelineTick] = []
        var time = scale.start
        while time <= scale.end {
            let parts = calendar.dateComponents([.hour, .minute], from: time)
            let onHour = parts.minute == 0
            // Midnight at the bottom of the whole day is hour 24, not 0.
            let hour = onHour ? (time == scale.end && parts.hour == 0 ? 24 : parts.hour) : nil
            ticks.append(TimelineTick(y: scale.y(time), hour: hour))
            time = time.addingTimeInterval(15 * 60)
        }
        return ticks
    }

    /// The timed events that show between the scale's start and end, earliest first.
    static func shown(_ events: [TimelineEvent], in scale: TimelineScale) -> [TimelineEvent] {
        events
            .filter { !$0.isAllDay && $0.end > scale.start && $0.start < scale.end }
            .sorted { ($0.start, $0.end) < ($1.start, $1.end) }
    }

    /// A column for each event so overlapping ones sit side by side: each takes
    /// the first column whose last event has ended.
    static func lanes(_ events: [TimelineEvent]) -> [String: Int] {
        var laneEnds: [Date] = []
        var lanes: [String: Int] = [:]
        for event in events.sorted(by: { ($0.start, $0.end) < ($1.start, $1.end) }) {
            if let free = laneEnds.firstIndex(where: { $0 <= event.start }) {
                laneEnds[free] = event.end
                lanes[event.id] = free
            } else {
                laneEnds.append(event.end)
                lanes[event.id] = laneEnds.count - 1
            }
        }
        return lanes
    }

    /// One label per event at its start, each pushed below the one before by
    /// at least spacing. Labels pushed past the bottom are left out.
    static func labels(_ events: [TimelineEvent], scale: TimelineScale, spacing: CGFloat) -> [TimelineLabel] {
        var labels: [TimelineLabel] = []
        var nextFree = -CGFloat.infinity
        for event in events {
            let y = max(scale.y(event.start), scale.top, nextFree)
            guard y <= scale.bottom else { break }
            labels.append(TimelineLabel(eventID: event.id, y: y))
            nextFree = y + spacing
        }
        return labels
    }

    /// Events under way at now.
    static func current(_ events: [TimelineEvent], at now: Date) -> [TimelineEvent] {
        events.filter { !$0.isAllDay && $0.start <= now && $0.end > now }
    }

    /// The next timed event to start after now.
    static func next(_ events: [TimelineEvent], after now: Date) -> TimelineEvent? {
        events.filter { !$0.isAllDay && $0.start > now }.min { $0.start < $1.start }
    }

    /// The event at the time y points to: the shortest one under way then,
    /// or else one starting within tolerance points.
    static func event(atY y: CGFloat, in events: [TimelineEvent], scale: TimelineScale, tolerance: CGFloat) -> TimelineEvent? {
        let time = scale.date(atY: y)
        let covering = events.filter { $0.start <= time && $0.end > time }
        if let shortest = covering.min(by: { $0.end.timeIntervalSince($0.start) < $1.end.timeIntervalSince($1.start) }) {
            return shortest
        }
        return events
            .filter { abs(scale.y($0.start) - y) <= tolerance }
            .min { abs(scale.y($0.start) - y) < abs(scale.y($1.start) - y) }
    }

    // MARK: Words

    /// "in 6 min", "in 1 h 5 min" or "now", rounding up to whole minutes.
    static func countdown(to date: Date, from now: Date) -> String {
        let minutes = Int((date.timeIntervalSince(now) / 60).rounded(.up))
        guard minutes > 0 else { return String(localized: "now") }
        return String(localized: "in \(duration(minutes: minutes))")
    }

    /// "6 min left", for an event under way.
    static func remaining(until end: Date, from now: Date) -> String {
        let minutes = max(1, Int((end.timeIntervalSince(now) / 60).rounded(.up)))
        return String(localized: "\(duration(minutes: minutes)) left")
    }

    static func duration(minutes: Int) -> String {
        let hours = minutes / 60
        let rest = minutes % 60
        if hours == 0 {
            return String(localized: "\(rest) min")
        }
        return rest == 0 ? String(localized: "\(hours) h") : String(localized: "\(hours) h \(rest) min")
    }

    // MARK: Video calls

    /// The services whose links get a Join button.
    static let callHosts = [
        "zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com", "webex.com",
        "facetime.apple.com", "whereby.com", "meet.jit.si", "chime.aws", "slack.com",
    ]

    /// The first video call link in texts, in order: the event's own address,
    /// then its place, then its notes.
    static func joinURL(in texts: [String?]) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        for text in texts.compactMap(\.self) {
            let range = NSRange(text.startIndex..., in: text)
            for match in detector.matches(in: text, range: range) {
                if let url = match.url, isCall(url) {
                    return url
                }
            }
        }
        return nil
    }

    static func isCall(_ url: URL) -> Bool {
        guard let host = url.host()?.lowercased(), url.scheme == "https" else { return false }
        let isCallHost = callHosts.contains { host == $0 || host.hasSuffix(".\($0)") }
        // A Slack link is a call only when it's a huddle.
        if host.hasSuffix("slack.com") {
            return isCallHost && url.path().contains("huddle")
        }
        return isCallHost
    }
}

/// Where things sit in the timeline's strip, in points from its top left.
/// Distances are measured from the screen edge, so a strip on the right
/// edge is the left one mirrored.
nonisolated struct TimelineGeometry: Equatable {
    static let defaultWidth: CGFloat = 300
    /// The strip's widths to choose from: no narrower than the ruler and the
    /// event card beside it, and wider to show more of each title.
    static let widths: ClosedRange<CGFloat> = 300 ... 520

    /// A saved width kept within widths; nothing saved is the default.
    static func width(saved: CGFloat) -> CGFloat {
        saved > 0 ? min(max(saved, widths.lowerBound), widths.upperBound) : defaultWidth
    }

    /// The ruler: the hour numbers, the marks and the event bars. It takes
    /// the pointer; the rest of the strip lets clicks through to the desktop.
    static let bandWidth: CGFloat = 64
    static let headerHeight: CGFloat = 58
    static let allDayLine: CGFloat = 16
    static let maxAllDayLines = 3
    static let bottomInset: CGFloat = 18
    static let cardSize = CGSize(width: 228, height: 136)

    var edge: TimelineEdge
    var size: CGSize

    /// A distance from the screen edge as an x in the strip.
    func x(_ fromEdge: CGFloat) -> CGFloat {
        edge == .left ? fromEdge : size.width - fromEdge
    }

    func isInBand(_ x: CGFloat) -> Bool {
        edge == .left ? x <= Self.bandWidth : x >= size.width - Self.bandWidth
    }

    /// The covered hours from below the date and all-day events to the bottom.
    func scale(day: Date, hours: TimelineHours, calendar: Calendar, allDayCount: Int) -> TimelineScale {
        let top = Self.headerHeight + CGFloat(min(allDayCount, Self.maxAllDayLines)) * Self.allDayLine + 10
        return TimelineScale(day: day, hours: hours, calendar: calendar, top: top, bottom: size.height - Self.bottomInset)
    }

    /// The event card, beside the ruler and centred on y, kept inside the strip.
    func cardFrame(atY y: CGFloat) -> CGRect {
        let card = Self.cardSize
        let top = min(max(y - card.height / 2, 8), max(size.height - card.height - 8, 8))
        let left = edge == .left ? Self.bandWidth : size.width - Self.bandWidth - card.width
        return CGRect(x: left, y: top, width: card.width, height: card.height)
    }
}
