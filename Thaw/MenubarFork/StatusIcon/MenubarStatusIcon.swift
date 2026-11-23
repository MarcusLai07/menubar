//
//  MenubarStatusIcon.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import AppKit
import QuartzCore

/// Menubar fork: Menubar's own menu bar icon, a pentagon of five wedges, each lit while a feature is on.
///
/// Clockwise from the top: the Visualizer (any of its parts, the Aurora included), then YouTube Music
/// (Encore); the other three are free for later. The centre opens while the hidden items are shown and
/// closes as they're tucked away. ControlItem.iconImage(appState:) asks for it in place of Thaw's icon,
/// and hands over a way to show the frames in between.
@MainActor
final class MenubarStatusIcon {
    typealias Wedge = MenubarStatusIconDrawing.Wedge

    static let shared = MenubarStatusIcon()
    static let openingDuration: CFTimeInterval = 0.2

    /// How open the centre is, from 0 (closed) to 1.
    private(set) var opening: CGFloat = 0
    /// Where the centre is heading; nil before the first ask.
    private var goal: CGFloat?
    private var animation: Timer?
    private var lit: Set<Wedge> = []
    private var showFrame: ((NSImage) -> Void)?
    private var observers: [NSKeyValueObservation] = []

    /// The icon for the hiding state, or nil while Thaw's own icon should show (in tests).
    ///
    /// - Parameter showFrame: Puts a frame in the icon, for the opening and for a feature switched on or off.
    func image(revealed: Bool, showFrame: @escaping (NSImage) -> Void) -> NSImage? {
        guard !TestHosting.isActive(environment: ProcessInfo.processInfo.environment) else { return nil }
        self.showFrame = showFrame
        if observers.isEmpty {
            observeFeatures()
            lit = Self.litWedges()
        }
        let newGoal: CGFloat = revealed ? 1 : 0
        if goal == nil {
            opening = newGoal
        } else if newGoal != goal {
            open(to: newGoal)
        }
        goal = newGoal
        return MenubarStatusIconDrawing.image(lit: lit, opening: opening)
    }

    // MARK: Features

    /// The wedges whose feature is on.
    static func litWedges(defaults: UserDefaults = .standard) -> Set<Wedge> {
        var lit = Set<Wedge>()
        if MenubarFork.visualizer.settings.isActive {
            lit.insert(.visualizer)
        }
        if defaults.bool(forKey: MenubarDesk.encoreKey) {
            lit.insert(.encore)
        }
        return lit
    }

    /// Settings can change in the Settings process, so the stored values are watched.
    private func observeFeatures() {
        observers = [
            observe(\.menubarVisualizerEnabled),
            observe(\.menubarVisualizerDesktop),
            observe(\.menubarVisualizerAway),
            observe(\.menubarVisualizerLockScreen),
            observe(\.menubarVisualizerAuroraDesktop),
            observe(\.menubarDeskEncore),
        ]
    }

    private func observe(_ keyPath: KeyPath<UserDefaults, some Any>) -> NSKeyValueObservation {
        UserDefaults.standard.observe(keyPath) { [weak self] _, _ in
            Task { @MainActor in
                guard let self else { return }
                let lit = Self.litWedges()
                guard lit != self.lit else { return }
                self.lit = lit
                self.redraw()
            }
        }
    }

    // MARK: Opening

    private func open(to target: CGFloat) {
        animation?.invalidate()
        let start = opening
        let began = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.step(from: start, to: target, began: began)
            }
        }
        // Common modes, so it keeps going while a menu is open.
        RunLoop.main.add(timer, forMode: .common)
        animation = timer
    }

    private func step(from start: CGFloat, to target: CGFloat, began: CFTimeInterval) {
        let progress = min((CACurrentMediaTime() - began) / Self.openingDuration, 1)
        opening = start + (target - start) * Self.easeOut(progress)
        redraw()
        if progress >= 1 {
            animation?.invalidate()
            animation = nil
        }
    }

    static func easeOut(_ progress: Double) -> CGFloat {
        CGFloat(1 - pow(1 - progress, 3))
    }

    private func redraw() {
        showFrame?(MenubarStatusIconDrawing.image(lit: lit, opening: opening))
    }
}

/// The pentagon's drawing, apart from the state so it can be drawn anywhere and tested.
nonisolated enum MenubarStatusIconDrawing {
    /// The wedges, clockwise from the top.
    enum Wedge: Int, CaseIterable {
        case visualizer
        case encore
        case third
        case fourth
        case fifth

        /// Its colour while lit; nil for the wedges with nothing to show yet.
        var litColor: NSColor? {
            switch self {
            case .visualizer: NSColor(srgbRed: 0x7F / 255, green: 0x77 / 255, blue: 0xDD / 255, alpha: 1)
            case .encore: NSColor(srgbRed: 0xE2 / 255, green: 0x4B / 255, blue: 0x4A / 255, alpha: 1)
            case .third, .fourth, .fifth: nil
            }
        }
    }

    static let size = NSSize(width: 16, height: 16)
    /// The open centre's radius, as a share of the pentagon's.
    static let holeRadius: CGFloat = 0.34
    static let gapWidth: CGFloat = 1

    /// A wedge that's off: grey that reads on a light menu bar and a dark one.
    static var unlitColor: NSColor {
        NSColor(white: 0.5, alpha: 0.45)
    }

    /// The pentagon's corners in a rect of the icon's size, flipped (y down), clockwise from the top.
    static func corners(in size: NSSize = size) -> (center: CGPoint, radius: CGFloat, points: [CGPoint]) {
        // Taller than wide by a little, and its middle sits below its centre, so both are fitted.
        let radius = min(size.width / (2 * sin(.pi * 2 / 5)), size.height / (1 + cos(.pi / 5)))
        let center = CGPoint(x: size.width / 2, y: (size.height - radius * (1 + cos(.pi / 5))) / 2 + radius)
        let points = (0 ..< 5).map { index in
            let angle = -CGFloat.pi / 2 + CGFloat(index) * 2 * .pi / 5
            return CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
        }
        return (center, radius, points)
    }

    static func image(lit: Set<Wedge>, opening: CGFloat) -> NSImage {
        let image = NSImage(size: size, flipped: true) { _ in
            draw(lit: lit, opening: opening)
            return true
        }
        image.isTemplate = false
        image.accessibilityDescription = Constants.displayName
        return image
    }

    private static func draw(lit: Set<Wedge>, opening: CGFloat) {
        let (center, radius, points) = corners()
        for wedge in Wedge.allCases {
            let path = NSBezierPath()
            path.move(to: center)
            path.line(to: points[wedge.rawValue])
            path.line(to: points[(wedge.rawValue + 1) % 5])
            path.close()
            (lit.contains(wedge) ? wedge.litColor ?? unlitColor : unlitColor).setFill()
            path.fill()
        }
        // The gaps and the open centre are cut out, so the menu bar shows through.
        NSGraphicsContext.current?.compositingOperation = .clear
        for point in points {
            let gap = NSBezierPath()
            gap.move(to: center)
            gap.line(to: point)
            gap.lineWidth = gapWidth
            gap.stroke()
        }
        let hole = radius * holeRadius * max(0, min(opening, 1))
        if hole > 0.1 {
            NSBezierPath(ovalIn: CGRect(x: center.x - hole, y: center.y - hole, width: hole * 2, height: hole * 2)).fill()
        }
        NSGraphicsContext.current?.compositingOperation = .sourceOver
    }
}
