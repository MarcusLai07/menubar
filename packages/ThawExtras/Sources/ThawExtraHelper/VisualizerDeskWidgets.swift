//
//  VisualizerDeskWidgets.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit
import QuartzCore

// The desktop widgets' drawing, ported from the DeskViz prototype: trees of
// plain layers whose geometry changes every frame. The window server
// rasterises and composites them, so the helper does no pixel work and never
// starts the GPU driver (with Metal that cost ~40 MB while drawing).

/// A three-stop gradient made from one hue, swept a little each way.
struct DeskPalette: Equatable {
    private var stops: [SIMD3<Double>]

    init(hue: Double) {
        stops = [Self.rgb(hue - 0.08, 0.80, 1.0), Self.rgb(hue, 0.62, 1.0), Self.rgb(hue + 0.10, 0.50, 1.0)]
    }

    /// The named gradients, or one around the accent for "accent".
    init(named name: String?, accent: NSColor) {
        switch name {
        case "ocean": self.init(hue: 0.58)
        case "mint": self.init(hue: 0.42)
        case "sunset": self.init(hue: 0.02)
        case "accent": self.init(hue: Double(accent.usingColorSpace(.sRGB)?.hueComponent ?? 0.75))
        default: self.init(hue: 0.75) // violet
        }
    }

    /// The colours the app's snapshot picks. The accent is the theme's, for a
    /// dark desktop, or the system's.
    init(options: MenubarVisualizerOptions?, colors: MenubarWidgetColors?) {
        let accent = colors.flatMap { $0.resolve($0.accent, isDark: true) } ?? NSColor.controlAccentColor
        self.init(named: options?.desktopColours, accent: accent)
    }

    /// The gradient at t (0…1).
    func colour(at t: Double, alpha: CGFloat = 1) -> CGColor {
        let t = min(1, max(0, t))
        let (from, to, f) = t < 0.5 ? (stops[0], stops[1], t * 2) : (stops[1], stops[2], t * 2 - 1)
        let c = from + (to - from) * f
        return CGColor(srgbRed: c.x, green: c.y, blue: c.z, alpha: alpha)
    }

    private static func rgb(_ h: Double, _ s: Double, _ v: Double) -> SIMD3<Double> {
        let hh = (h - floor(h)) * 6
        let f = hh - floor(hh)
        let p = v * (1 - s), q = v * (1 - s * f), t = v * (1 - s * (1 - f))
        switch Int(hh) % 6 {
        case 0: return [v, t, p]
        case 1: return [q, v, p]
        case 2: return [p, v, t]
        case 3: return [p, q, v]
        case 4: return [t, p, v]
        default: return [v, p, q]
        }
    }
}

extension CALayer {
    /// Sublayers added by hand don't follow a window's Retina scale on their own.
    func setContentsScaleRecursively(_ scale: CGFloat) {
        contentsScale = scale
        mask?.setContentsScaleRecursively(scale)
        sublayers?.forEach { $0.setContentsScaleRecursively(scale) }
    }
}

/// One desktop widget's layers. Subclasses build them and move them per frame.
@MainActor
class DeskWidget {
    let root = CALayer()
    let size: CGSize

    init(size: CGSize) {
        self.size = size
        root.frame = CGRect(origin: .zero, size: size)
    }

    func setPalette(_: DeskPalette) {}
    func update(_: VisualizerFrame) {}

    /// Linear interpolation across one of the frame's arrays, x in 0…1.
    static func sample(_ values: [Float], _ x: Double) -> CGFloat {
        guard !values.isEmpty else { return 0 }
        let f = min(1, max(0, x)) * Double(values.count - 1)
        let i = Int(f)
        let j = min(i + 1, values.count - 1)
        return CGFloat(values[i] + (values[j] - values[i]) * Float(f - Double(i)))
    }
}

/// 48 capsule bars with falling peak caps, one shadow for the glow, and a
/// mirrored reflection that fades out below the baseline.
final class DeskBars: DeskWidget {
    private let count = 48
    private let reflection = CAReplicatorLayer()
    private let glow = CALayer()
    private let fade = CAGradientLayer()
    private var bars: [CALayer] = []
    private var caps: [CALayer] = []
    private let base: CGFloat
    private let maxHeight: CGFloat
    private let pitch: CGFloat
    private let radius: CGFloat

    override init(size: CGSize) {
        let margin = size.width * 0.05
        base = size.height * 0.30
        maxHeight = size.height * 0.64
        pitch = (size.width - 2 * margin) / 48
        radius = pitch * 0.30
        super.init(size: size)

        // Two copies of everything: the bars, and the bars flipped about the
        // baseline at 28% opacity. instanceTransform works about the centre.
        reflection.frame = root.bounds
        reflection.instanceCount = 2
        reflection.instanceTransform = CATransform3DConcat(
            CATransform3DMakeScale(1, -1, 1),
            CATransform3DMakeTranslation(0, 2 * (base - size.height / 2), 0)
        )
        reflection.instanceAlphaOffset = -0.72
        root.addSublayer(reflection)

        glow.frame = root.bounds
        glow.shadowOffset = .zero
        glow.shadowRadius = 7
        glow.shadowOpacity = 0.7
        reflection.addSublayer(glow)

        for index in 0 ..< count {
            let x = margin + (CGFloat(index) + 0.5) * pitch
            let bar = CALayer()
            bar.anchorPoint = CGPoint(x: 0.5, y: 0)
            bar.bounds = CGRect(x: 0, y: 0, width: radius * 2, height: radius * 2)
            bar.position = CGPoint(x: x, y: base)
            bar.cornerRadius = radius
            glow.addSublayer(bar)
            bars.append(bar)

            let cap = CALayer()
            cap.bounds = CGRect(x: 0, y: 0, width: radius * 2, height: max(1.5, pitch * 0.14))
            cap.cornerRadius = cap.bounds.height / 2
            cap.position = CGPoint(x: x, y: base + radius * 2 + pitch * 0.45)
            glow.addSublayer(cap)
            caps.append(cap)
        }

        // Opaque above the baseline, fading to nothing at the bottom edge.
        fade.frame = root.bounds
        fade.colors = [CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: 1), CGColor(gray: 0, alpha: 1)]
        fade.locations = [0, NSNumber(value: Double(base / size.height)), 1]
        fade.startPoint = CGPoint(x: 0.5, y: 0)
        fade.endPoint = CGPoint(x: 0.5, y: 1)
        root.mask = fade
    }

    override func setPalette(_ palette: DeskPalette) {
        for index in 0 ..< count {
            let t = (Double(index) + 0.5) / Double(count)
            bars[index].backgroundColor = palette.colour(at: t)
            caps[index].backgroundColor = palette.colour(at: t, alpha: 0.85)
        }
        glow.shadowColor = palette.colour(at: 0.5)
    }

    override func update(_ frame: VisualizerFrame) {
        for index in 0 ..< count {
            let t = (Double(index) + 0.5) / Double(count)
            let height = max(radius * 2, Self.sample(frame.bands, t) * maxHeight)
            bars[index].bounds.size.height = height
            caps[index].position.y = base + max(height, Self.sample(frame.peaks, t) * maxHeight) + pitch * 0.45
        }
        glow.shadowOpacity = Float(0.5 + 0.4 * frame.level)
    }
}

/// 128 spokes around a circle (the spectrum mirrored left and right), on a
/// thin ring that swells with the bass and kicks on the beat.
final class DeskRing: DeskWidget {
    private let perSide = 64
    private let glow = CALayer()
    private let circle = CALayer()
    private var spokes: [(layer: CALayer, angle: CGFloat, t: Double)] = []
    private let centre: CGPoint
    private let radius: CGFloat

    override init(size: CGSize) {
        centre = CGPoint(x: size.width / 2, y: size.height / 2)
        radius = min(size.width, size.height) / 2
        super.init(size: size)

        glow.frame = root.bounds
        glow.shadowOffset = .zero
        glow.shadowRadius = 9
        glow.shadowOpacity = 0.7
        root.addSublayer(glow)

        circle.borderWidth = 1.5
        glow.addSublayer(circle)

        let halfWidth = 0.32 * (.pi / CGFloat(perSide)) * radius * 0.42
        for side in [-1.0, 1.0] {
            for index in 0 ..< perSide {
                let t = (Double(index) + 0.5) / Double(perSide)
                let angle = CGFloat(side * t * .pi) // 0 at the top, ±π at the bottom
                let spoke = CALayer()
                spoke.anchorPoint = CGPoint(x: 0.5, y: 0) // grows outward from its inner end
                spoke.bounds = CGRect(x: 0, y: 0, width: halfWidth * 2, height: 4)
                spoke.cornerRadius = halfWidth
                spoke.setAffineTransform(CGAffineTransform(rotationAngle: -angle))
                glow.addSublayer(spoke)
                spokes.append((spoke, angle, t))
            }
        }
    }

    override func setPalette(_ palette: DeskPalette) {
        for spoke in spokes {
            spoke.layer.backgroundColor = palette.colour(at: spoke.t)
        }
        circle.borderColor = palette.colour(at: 0.5)
        glow.shadowColor = palette.colour(at: 0.5)
    }

    override func update(_ frame: VisualizerFrame) {
        let inner = radius * (0.40 + 0.04 * CGFloat(frame.bass) + 0.03 * CGFloat(frame.beat))
        for spoke in spokes {
            spoke.layer.position = CGPoint(x: centre.x + sin(spoke.angle) * inner, y: centre.y + cos(spoke.angle) * inner)
            spoke.layer.bounds.size.height = radius * (0.03 + 0.42 * Self.sample(frame.bands, spoke.t * 0.8))
        }
        let r = inner - radius * 0.05
        circle.bounds = CGRect(x: 0, y: 0, width: r * 2, height: r * 2)
        circle.cornerRadius = r
        circle.position = centre
        glow.shadowOpacity = Float(0.55 + 0.4 * frame.level)
    }
}

/// The waveform as one path stroked twice (soft and sharp), each stroke
/// masking a left-to-right gradient, under one shadow for the glow. Fades at
/// both ends.
final class DeskWave: DeskWidget {
    private let glow = CALayer()
    private let fade = CAGradientLayer()
    private var strokes: [(gradient: CAGradientLayer, shape: CAShapeLayer)] = []

    override init(size: CGSize) {
        super.init(size: size)
        glow.frame = root.bounds
        glow.shadowOffset = .zero
        glow.shadowRadius = 8
        glow.shadowOpacity = 0.7
        root.addSublayer(glow)
        for (width, opacity) in [(6.0, Float(0.25)), (2.2, Float(1.0))] {
            let gradient = CAGradientLayer()
            gradient.frame = root.bounds
            gradient.startPoint = CGPoint(x: 0, y: 0.5)
            gradient.endPoint = CGPoint(x: 1, y: 0.5)
            gradient.opacity = opacity
            let shape = CAShapeLayer()
            shape.frame = gradient.bounds
            shape.fillColor = nil
            shape.strokeColor = CGColor(gray: 0, alpha: 1)
            shape.lineWidth = width
            shape.lineJoin = .round
            shape.lineCap = .round
            gradient.mask = shape
            glow.addSublayer(gradient)
            strokes.append((gradient, shape))
        }

        fade.frame = root.bounds
        fade.colors = [CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: 1), CGColor(gray: 0, alpha: 1), CGColor(gray: 0, alpha: 0)]
        fade.locations = [0, 0.12, 0.88, 1]
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
        root.mask = fade
    }

    override func setPalette(_ palette: DeskPalette) {
        let colours = [palette.colour(at: 0), palette.colour(at: 0.5), palette.colour(at: 1)]
        for stroke in strokes {
            stroke.gradient.colors = colours
        }
        glow.shadowColor = palette.colour(at: 0.5)
    }

    override func update(_ frame: VisualizerFrame) {
        let path = CGMutablePath()
        let middle = size.height / 2
        let amplitude = size.height * 0.38
        let last = CGFloat(max(frame.wave.count - 1, 1))
        for (index, value) in frame.wave.enumerated() {
            let point = CGPoint(x: CGFloat(index) / last * size.width, y: middle + CGFloat(value) * amplitude)
            if index == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        for stroke in strokes {
            stroke.shape.path = path
        }
        glow.shadowOpacity = Float(0.5 + 0.45 * frame.level) // the glow swells with loudness
    }
}
