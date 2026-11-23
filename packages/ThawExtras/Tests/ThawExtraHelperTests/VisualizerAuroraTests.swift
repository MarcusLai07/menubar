//
//  VisualizerAuroraTests.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import Foundation
import Metal
import Testing
@testable import ThawExtraHelper

@Suite("Visualizer Aurora")
@MainActor
struct VisualizerAuroraTests {
    private static let width = 160
    private static let height = 90

    private static func frame(loudness: Float, beat: Float) -> VisualizerFrame {
        let bands = [Float](repeating: loudness, count: VisualizerAnalyzer.bandCount)
        return VisualizerFrame(
            bands: bands,
            peaks: bands,
            wave: [Float](repeating: 0, count: VisualizerAnalyzer.waveCount),
            level: loudness,
            bass: loudness,
            beat: beat
        )
    }

    /// One frame drawn on the GPU, as rows of BGRA bytes from the top.
    private func render(_ renderer: AuroraRenderer, _ frame: VisualizerFrame, fadeFrom: Float) throws -> [UInt8] {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: AuroraRenderer.pixelFormat, width: Self.width, height: Self.height, mipmapped: false
        )
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        let texture = try #require(renderer.device.makeTexture(descriptor: descriptor))
        let buffer = try #require(renderer.makeCommandBuffer())
        renderer.draw(into: texture, in: buffer, time: 12, frame: frame, palette: DeskPalette(hue: 0.02), fadeFrom: fadeFrom)
        buffer.commit()
        buffer.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: Self.width * Self.height * 4)
        texture.getBytes(&bytes, bytesPerRow: Self.width * 4, from: MTLRegionMake2D(0, 0, Self.width, Self.height), mipmapLevel: 0)
        return bytes
    }

    /// The summed alpha of rows (counted from the top).
    private func cover(_ bytes: [UInt8], rows: Range<Int>) -> Int {
        rows.reduce(0) { total, row in
            total + (0 ..< Self.width).reduce(0) { $0 + Int(bytes[(row * Self.width + $1) * 4 + 3]) }
        }
    }

    @Test("The shader's inputs are laid out as the shader reads them")
    func uniformsLayout() {
        #expect(MemoryLayout<AuroraRenderer.Uniforms>.offset(of: \.size) == 48)
        #expect(MemoryLayout<AuroraRenderer.Uniforms>.offset(of: \.bandCount) == 68)
        #expect(MemoryLayout<AuroraRenderer.Uniforms>.stride == 80)
    }

    @Test("The shader compiles, and the ribbons glow brighter with louder music and on the beat")
    func respondsToMusic() throws {
        let renderer = try AuroraRenderer()
        let quiet = try render(renderer, Self.frame(loudness: 0, beat: 0), fadeFrom: 1)
        let loud = try render(renderer, Self.frame(loudness: 0.9, beat: 1), fadeFrom: 1)
        let all = 0 ..< Self.height
        #expect(cover(quiet, rows: all) > 0, "Faint ribbons even in silence")
        #expect(cover(loud, rows: all) > cover(quiet, rows: all) * 2)
        #expect(cover(loud, rows: Self.height * 9 / 10 ..< Self.height) == 0, "The bottom stays clear, under the ribbons' lower edges")
    }

    @Test("On the lock screen the Aurora fades out before the top, keeping the clock clear")
    func lockScreenFade() throws {
        let renderer = try AuroraRenderer()
        let loud = Self.frame(loudness: 0.9, beat: 1)
        let away = try render(renderer, loud, fadeFrom: VisualizerScreenWindow.Kind.away.fadeFrom)
        let locked = try render(renderer, loud, fadeFrom: VisualizerScreenWindow.Kind.lockScreen.fadeFrom)
        let top = 0 ..< Self.height / 10
        #expect(cover(away, rows: top) > 0, "Away, the glow reaches the top")
        #expect(cover(locked, rows: top) == 0)
        let middle = Self.height * 4 / 10 ..< Self.height * 6 / 10
        #expect(cover(locked, rows: middle) == cover(away, rows: middle), "The middle is the same either way")
    }

    @Test("The palette reaches the shader as sRGB components")
    func paletteComponents() {
        let palette = DeskPalette(hue: 0.58)
        let colour = palette.colour(at: 0.5)
        let components = palette.components(at: 0.5)
        #expect(abs(Double(components.x) - Double(colour.components?[0] ?? -1)) < 1e-6)
        #expect(components.w == 1)
    }
}
