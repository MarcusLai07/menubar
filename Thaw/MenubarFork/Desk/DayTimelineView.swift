//
//  DayTimelineView.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit
import SwiftUI

/// The timeline strip: drawn marks and text on the wallpaper, with a soft
/// halo so they read on any picture, and a card for the event pointed at.
struct DayTimelineView: View {
    var board: TimelineBoard
    var look: DeskLook
    var allowAccess: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        strip.opacity(look.opacity)
    }

    private var strip: some View {
        GeometryReader { proxy in
            let geometry = TimelineGeometry(edge: board.edge, size: proxy.size)
            let allDay = board.events.filter(\.isAllDay)
            let scale = geometry.scale(day: board.now, hours: board.hours, calendar: .current, allDayCount: allDay.count)
            ZStack(alignment: .topLeading) {
                // Almost clear rather than clear: macOS sends clicks on fully clear pixels to the window below.
                Rectangle()
                    .fill(Color.black.opacity(0.01))
                    .frame(width: TimelineGeometry.bandWidth, height: proxy.size.height)
                    .offset(x: board.edge == .left ? 0 : proxy.size.width - TimelineGeometry.bandWidth)
                TimelineCanvas(board: board, geometry: geometry, scale: scale, allDay: allDay, accent: look.accent(scheme), halo: halo)
                if board.access != .granted {
                    accessNote
                        .frame(width: 220)
                        .offset(x: board.edge == .left ? 12 : proxy.size.width - 232, y: TimelineGeometry.headerHeight)
                }
                if let event = board.hovered {
                    let frame = geometry.cardFrame(atY: board.cardAnchorY)
                    TimelineEventCard(event: event, now: board.now, showsTitle: board.showsTitles, accent: look.accent(scheme))
                        .frame(width: frame.width, height: frame.height)
                        .offset(x: frame.minX, y: frame.minY)
                }
            }
        }
    }

    private var halo: Color {
        scheme == .dark ? .black.opacity(0.75) : .white.opacity(0.9)
    }

    private var accessNote: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(board.access == .denied ? "Menubar can't read your calendars." : "Menubar needs to read your calendars.")
                .font(.system(size: 12, weight: .semibold))
            Button(board.access == .denied ? "Open Privacy Settings" : "Allow Access", action: allowAccess)
                .buttonStyle(DeskPillButtonStyle(color: look.accent(scheme)))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DeskGlass(cornerRadius: 14))
    }
}

/// The ruler, the events and the line for now, drawn in one pass.
private struct TimelineCanvas: View {
    var board: TimelineBoard
    var geometry: TimelineGeometry
    var scale: TimelineScale
    var allDay: [TimelineEvent]
    var accent: Color
    var halo: Color

    private var leading: Bool {
        board.edge == .left
    }

    var body: some View {
        Canvas { context, _ in
            context.addFilter(.shadow(color: halo, radius: 2))
            drawHeader(&context)
            drawAllDay(&context)
            drawTicks(&context)
            drawEvents(&context)
            drawNow(&context)
        }
        .allowsHitTesting(false)
    }

    private func point(_ fromEdge: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: geometry.x(fromEdge), y: y)
    }

    private var anchor: UnitPoint {
        leading ? .leading : .trailing
    }

    private func drawHeader(_ context: inout GraphicsContext) {
        let day = board.now.formatted(.dateTime.weekday(.abbreviated).day()).uppercased()
        context.draw(Text(day).font(.system(size: 11, weight: .semibold)).kerning(1).foregroundStyle(.secondary), at: point(14, 16), anchor: anchor)
        let time = board.now.formatted(date: .omitted, time: .shortened)
        context.draw(Text(time).font(.system(size: 22, weight: .bold)).monospacedDigit().foregroundStyle(.primary), at: point(14, 38), anchor: anchor)
    }

    private func drawAllDay(_ context: inout GraphicsContext) {
        for (index, event) in allDay.prefix(TimelineGeometry.maxAllDayLines).enumerated() {
            let y = TimelineGeometry.headerHeight + CGFloat(index) * TimelineGeometry.allDayLine + 6
            let more = allDay.count - TimelineGeometry.maxAllDayLines
            let title = index == TimelineGeometry.maxAllDayLines - 1 && more > 0
                ? String(localized: "\(more + 1) all-day events")
                : (board.showsTitles ? shortened(event.title) : String(localized: "All day"))
            context.fill(Path(ellipseIn: CGRect(x: geometry.x(leading ? 14 : 20), y: y - 3, width: 6, height: 6)), with: .color(color(event)))
            context.draw(Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(.primary), at: point(26, y), anchor: anchor)
        }
    }

    private func drawTicks(_ context: inout GraphicsContext) {
        for tick in DayTimelineModel.ticks(scale, calendar: .current) {
            let isHour = tick.hour != nil
            let length = (isHour ? 12 : 6) * magnification(at: tick.y)
            var mark = Path()
            mark.move(to: point(30, tick.y))
            mark.addLine(to: point(30 + length, tick.y))
            context.stroke(mark, with: .color(.primary.opacity(isHour ? 0.75 : 0.35)), lineWidth: isHour ? 1.5 : 1)
            if let hour = tick.hour {
                context.draw(
                    Text(verbatim: "\(hour)").font(.system(size: 10, weight: .semibold)).monospacedDigit().foregroundStyle(.secondary),
                    at: point(25, tick.y),
                    anchor: leading ? .trailing : .leading
                )
            }
        }
        if board.hovered == nil, let y = board.pointerY, y >= scale.top, y <= scale.bottom {
            let time = scale.date(atY: y).formatted(date: .omitted, time: .shortened)
            context.draw(Text(time).font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(.primary), at: point(70, y), anchor: anchor)
        }
    }

    /// Marks grow near the pointer, like the Dock's icons.
    private func magnification(at y: CGFloat) -> CGFloat {
        guard let pointer = board.pointerY else { return 1 }
        let distance = (y - pointer) / 36
        return 1 + exp(-distance * distance)
    }

    private func drawEvents(_ context: inout GraphicsContext) {
        let shown = DayTimelineModel.shown(board.events, in: scale)
        let lanes = DayTimelineModel.lanes(shown)
        let byID = Dictionary(uniqueKeysWithValues: shown.map { ($0.id, $0) })
        for event in shown {
            let lane = CGFloat(min(lanes[event.id] ?? 0, 2))
            let top = max(scale.y(event.start), scale.top)
            let bottom = min(scale.y(event.end), scale.bottom)
            let x = geometry.x(48 + lane * 6) - (leading ? 0 : 4)
            let rect = CGRect(x: x, y: top, width: 4, height: max(bottom - top, 3))
            let opacity = event.end <= board.now ? 0.4 : 1
            context.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(color(event).opacity(opacity)))
        }
        let next = DayTimelineModel.next(shown, after: board.now)
        for label in DayTimelineModel.labels(shown, scale: scale, spacing: 17) {
            guard let event = byID[label.eventID] else { continue }
            context.draw(labelText(event, isNext: event.id == next?.id), at: point(70, label.y), anchor: anchor)
        }
    }

    private func labelText(_ event: TimelineEvent, isNext: Bool) -> Text {
        let time = event.start.formatted(date: .omitted, time: .shortened)
        let title = board.showsTitles ? shortened(event.title) : String(localized: "Busy")
        let isNow = event.start <= board.now && event.end > board.now
        let isPast = event.end <= board.now
        let lead = Text(verbatim: "\(time)  ").foregroundStyle(.secondary)
        let name = Text(title).foregroundStyle(isPast ? .secondary : .primary)
        var tail = Text(verbatim: "")
        if isNow {
            tail = Text(verbatim: "  \(DayTimelineModel.remaining(until: event.end, from: board.now))").foregroundStyle(accent)
        } else if isNext {
            tail = Text(verbatim: "  \(DayTimelineModel.countdown(to: event.start, from: board.now))").foregroundStyle(accent)
        }
        let text = Text("\(lead)\(name)\(tail)")
        return text.font(.system(size: 11.5, weight: isNow || isNext ? .semibold : .regular))
    }

    private func drawNow(_ context: inout GraphicsContext) {
        guard scale.contains(board.now) else { return }
        let y = scale.y(board.now)
        var needle = Path()
        needle.move(to: point(4, y))
        needle.addLine(to: point(TimelineGeometry.bandWidth, y))
        context.stroke(needle, with: .color(accent), lineWidth: 2)
        var trail = Path()
        trail.move(to: point(TimelineGeometry.bandWidth, y))
        trail.addLine(to: point(geometry.size.width - 12, y))
        context.stroke(trail, with: .color(accent.opacity(0.3)), lineWidth: 1)
        let dot = point(TimelineGeometry.bandWidth, y)
        context.fill(Path(ellipseIn: CGRect(x: dot.x - 3, y: dot.y - 3, width: 6, height: 6)), with: .color(accent))
    }

    private func color(_ event: TimelineEvent) -> Color {
        event.colorHex.flatMap(MenubarThemeColor.color).map { Color(cgColor: $0) } ?? accent
    }

    private func shortened(_ title: String) -> String {
        title.count > 34 ? String(title.prefix(33)) + "…" : title
    }
}

/// The card for the event pointed at, with a Join button for a video call.
private struct TimelineEventCard: View {
    var event: TimelineEvent
    var now: Date
    var showsTitle: Bool
    var accent: Color

    private var status: String {
        if event.end <= now {
            return String(localized: "Ended")
        }
        if event.start <= now {
            return DayTimelineModel.remaining(until: event.end, from: now)
        }
        return DayTimelineModel.countdown(to: event.start, from: now)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Circle()
                    .fill(event.colorHex.flatMap(MenubarThemeColor.color).map { Color(cgColor: $0) } ?? accent)
                    .frame(width: 8, height: 8)
                Text(event.calendar)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(status)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(accent)
            }
            Text(showsTitle ? event.title : String(localized: "Busy"))
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(2)
            Text(verbatim: "\(event.start.formatted(date: .omitted, time: .shortened)) to \(event.end.formatted(date: .omitted, time: .shortened))")
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            if showsTitle, let location = event.location {
                Label(location, systemImage: "mappin.and.ellipse")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            buttons
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(DeskGlass(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.primary.opacity(0.1)))
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            if let join = event.joinURL {
                Button("Join") {
                    NSWorkspace.shared.open(join)
                }
                .buttonStyle(DeskPillButtonStyle(color: accent))
            }
            Button("Open Calendar") {
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
                    NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                }
            }
            .buttonStyle(DeskPillButtonStyle(color: .secondary.opacity(0.35)))
        }
    }
}

/// A small filled button that keeps its colour in a window of an app that's
/// never active, where the system's buttons turn grey.
struct DeskPillButtonStyle: ButtonStyle {
    var color: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(color.opacity(configuration.isPressed ? 0.7 : 1), in: Capsule())
            .contentShape(Capsule())
    }
}
