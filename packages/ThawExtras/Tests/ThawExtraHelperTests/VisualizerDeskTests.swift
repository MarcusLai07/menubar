//
//  VisualizerDeskTests.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit
import Foundation
import Metal
import QuartzCore
import Testing
@testable import ThawExtraHelper

@Suite("Visualizer desktop widgets")
@MainActor
struct VisualizerDeskTests {
    /// A made-up loud frame, so every part of a widget has something to draw.
    private static let frame: VisualizerFrame = {
        let bands = (0 ..< VisualizerAnalyzer.bandCount).map { index in
            let x = Double(index) / Double(VisualizerAnalyzer.bandCount)
            return Float(min(1, max(0.05, 0.72 * exp(-x * 2.2) + 0.24 * pow(sin(x * 19), 2))))
        }
        let wave = (0 ..< VisualizerAnalyzer.waveCount).map { index in
            Float(0.55 * sin(Double(index) / 256 * 2 * .pi * 3))
        }
        return VisualizerFrame(bands: bands, peaks: bands.map { min(1, $0 + 0.07) }, wave: wave, level: 0.6, bass: 0.75, beat: 0.5)
    }()

    @Test("Each widget first appears inside the area, at its own size")
    func defaultFrames() {
        let area = CGRect(x: 0, y: 25, width: 1440, height: 875)
        for kind in DeskWidgetKind.allCases {
            let frame = kind.defaultFrame(in: area)
            #expect(area.contains(frame), "\(kind) fits")
            #expect(frame.size == kind.size)
        }
    }

    @Test("Places chosen in Settings are saved and handed back once per request")
    func placesFromSettings() throws {
        let suite = "VisualizerDeskTests.places.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let request = MenubarVisualizerPlaces(serial: 42, frames: [
            "ring": NSStringFromRect(CGRect(x: 100, y: 200, width: 320, height: 320)),
            "nope": NSStringFromRect(CGRect(x: 1, y: 1, width: 1, height: 1)),
            "wave": "garbage",
        ])

        let moved = VisualizerDesk.takePlaces(request, defaults: defaults)
        #expect(moved == [.ring: CGRect(x: 100, y: 200, width: 320, height: 320)], "Unknown widgets and unreadable frames are skipped")
        #expect(defaults.string(forKey: "deskFrame.ring") == request.frames["ring"], "Saved, so the widget opens there next time too")
        #expect(VisualizerDesk.takePlaces(request, defaults: defaults).isEmpty, "The same request again moves nothing, so a widget dragged since stays")
        #expect(VisualizerDesk.takePlaces(nil, defaults: defaults).isEmpty)
    }

    @Test("A saved place is kept only while a display still shows it")
    func savedPlaces() {
        let screens = [CGRect(x: 0, y: 0, width: 1440, height: 900)]
        #expect(DeskWidgetKind.place(saved: "{{100, 100}, {520, 220}}", screens: screens) == CGRect(x: 100, y: 100, width: 520, height: 220))
        #expect(DeskWidgetKind.place(saved: "{{3000, 100}, {520, 220}}", screens: screens) == nil, "Its display is gone")
        #expect(DeskWidgetKind.place(saved: "nonsense", screens: screens) == nil)
        #expect(DeskWidgetKind.place(saved: nil, screens: screens) == nil)
    }

    @Test("A widget keeps a size from half its own to twice it, and is drawn at that size")
    func sizes() {
        let bars = DeskWidgetKind.bars
        #expect(bars.fitted(CGRect(x: 10, y: 20, width: 700, height: 300)) == CGRect(x: 10, y: 20, width: 700, height: 300))
        #expect(bars.fitted(CGRect(x: 10, y: 20, width: 100, height: 5000)) == CGRect(x: 10, y: 20, width: 260, height: 440))
        let ring = DeskWidgetKind.ring.makeWidget(size: CGSize(width: 480, height: 480))
        #expect(ring.size == CGSize(width: 480, height: 480))
        #expect(ring.root.frame.size == CGSize(width: 480, height: 480))
        #expect(DeskWidgetKind.wave.makeWidget().size == DeskWidgetKind.wave.size, "Without a size, its own")
    }

    @Test("Edges and corners grab a resize, the middle doesn't, and the far edges stay put")
    func resizing() {
        let bounds = CGRect(x: 0, y: 0, width: 300, height: 200)
        #expect(DeskWidgetResize.edges(at: CGPoint(x: 296, y: 4), in: bounds) == [.right, .bottom])
        #expect(DeskWidgetResize.edges(at: CGPoint(x: 150, y: 196), in: bounds) == .top)
        #expect(DeskWidgetResize.edges(at: CGPoint(x: 150, y: 100), in: bounds).isEmpty)
        let frame = CGRect(x: 100, y: 100, width: 520, height: 220)
        let bars = DeskWidgetKind.bars
        #expect(DeskWidgetResize.resized(frame, edges: [.left, .top], by: CGSize(width: -40, height: 20), min: bars.minSize, max: bars.maxSize)
            == CGRect(x: 60, y: 100, width: 560, height: 240))
        #expect(DeskWidgetResize.resized(frame, edges: .bottom, by: CGSize(width: 0, height: 500), min: bars.minSize, max: bars.maxSize)
            == CGRect(x: 100, y: 210, width: 520, height: 110), "Stops at half its height, anchored at the top")
    }

    @Test("Named gradients differ, and unknown names fall back to violet")
    func palettes() {
        let violet = DeskPalette(named: "violet", accent: .systemBlue)
        #expect(DeskPalette(named: nil, accent: .systemBlue) == violet)
        #expect(DeskPalette(named: "mint", accent: .systemBlue) != violet)
        #expect(DeskPalette(named: "accent", accent: .systemGreen) == DeskPalette(named: "accent", accent: .systemGreen))
        #expect(DeskPalette(named: "accent", accent: .systemGreen) != DeskPalette(named: "accent", accent: .systemRed))
    }

    @Test("The helper reads the desktop settings from the app's snapshot")
    func readsDesktopOptions() throws {
        let json = #"{"visualizer":{"desktop":["bars","ring"],"desktopColours":"ocean","moving":true}}"#
        let options = try #require(try JSONDecoder().decode(MenubarWidgetSnapshot.self, from: Data(json.utf8)).visualizer)
        #expect(options.desktop == ["bars", "ring"])
        #expect(options.desktopColours == "ocean")
        #expect(options.moving == true)
    }

    /// Draws each widget offscreen through CARenderer, the window server's own
    /// renderer, and checks it put colour on the page. Set
    /// VISUALIZER_SHOTS to a folder to keep the pictures.
    @Test("Each widget draws something", .enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func rendersEachWidget() throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let queue = try #require(device.makeCommandQueue())
        for kind in DeskWidgetKind.allCases {
            let widget = kind.makeWidget()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            widget.setPalette(DeskPalette(named: "violet", accent: .systemBlue))
            widget.update(Self.frame)
            CATransaction.commit()
            let pixels = try Self.render(widget.root, size: kind.size, device: device, queue: queue)
            let lit = stride(from: 0, to: pixels.count, by: 4).count(where: { pixels[$0 + 3] > 40 })
            #expect(lit > pixels.count / 4 / 50, "\(kind) lights more than 2% of its pixels")
            if let folder = ProcessInfo.processInfo.environment["VISUALIZER_SHOTS"] {
                try Self.writePNG(pixels, size: kind.size, to: URL(filePath: folder).appending(path: "\(kind.rawValue).png"))
            }
        }
    }

    private static func render(_ layer: CALayer, size: CGSize, device: MTLDevice, queue: MTLCommandQueue) throws -> [UInt8] {
        let width = Int(size.width), height = Int(size.height)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        let texture = try #require(device.makeTexture(descriptor: descriptor))
        let renderer = CARenderer(mtlTexture: texture, options: [kCARendererMetalCommandQueue: queue])
        renderer.layer = layer
        renderer.bounds = layer.bounds
        CATransaction.flush() // only after the renderer owns the tree, or it draws nothing
        renderer.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
        renderer.addUpdate(renderer.bounds)
        renderer.render()
        renderer.endFrame()
        let fence = try #require(queue.makeCommandBuffer())
        fence.commit()
        fence.waitUntilCompleted()
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        texture.getBytes(&pixels, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        return pixels
    }

    /// Over a dark backdrop, flipped (CARenderer's rows run bottom-up).
    private static func writePNG(_ pixels: [UInt8], size: CGSize, to url: URL) throws {
        let width = Int(size.width), height = Int(size.height)
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ))
        context.setFillColor(CGColor(srgbRed: 0.06, green: 0.06, blue: 0.08, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        var rows = pixels
        let image = try rows.withUnsafeMutableBytes { bytes -> CGImage in
            let provider = try #require(CGDataProvider(data: Data(bytes) as CFData))
            return try #require(CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
            ))
        }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let output = try #require(context.makeImage())
        let rep = NSBitmapImageRep(cgImage: output)
        try #require(rep.representation(using: .png, properties: [:])).write(to: url)
    }
}
