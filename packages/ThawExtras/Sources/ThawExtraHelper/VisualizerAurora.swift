//
//  VisualizerAurora.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import AppKit
import Metal
import QuartzCore

struct AuroraError: Error, CustomStringConvertible {
    let description: String
}

/// The Aurora: three glowing ribbons across a whole display, one each for the
/// bass, the mids and the highs, drifting and swelling with the music and
/// pulsing on the beat. Ported from the DeskViz prototype's shader.
///
/// It needs shading per pixel, so unlike the desktop widgets it draws with
/// Metal. Metal holds about 40 MB while it draws, which macOS gives back
/// about 12 s after it stops, so a renderer is made only while a full-screen
/// window is up.
@MainActor
final class AuroraRenderer {
    /// What the shader reads, laid out as `Uniforms` in the shader, field for field.
    struct Uniforms {
        var c0: SIMD4<Float>
        var c1: SIMD4<Float>
        var c2: SIMD4<Float>
        /// The drawable's size in pixels.
        var size: SIMD2<Float>
        /// Seconds since the window opened.
        var time: Float
        /// 0…1, high just after a beat.
        var beat: Float
        /// The height (0…1, from the bottom) above which the scene fades out; 1 for none.
        var fadeFrom: Float
        var bandCount: Int32
    }

    static let pixelFormat = MTLPixelFormat.bgra8Unorm

    let device: any MTLDevice
    private let queue: any MTLCommandQueue
    private let pipeline: any MTLRenderPipelineState

    /// Compiles the shader, which takes a moment, so it's done once per renderer.
    init() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw AuroraError(description: "This Mac has no Metal device")
        }
        let library = try device.makeLibrary(source: Self.shaderSource, options: nil)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "aurora_vertex")
        descriptor.fragmentFunction = library.makeFunction(name: "aurora_fragment")
        descriptor.colorAttachments[0].pixelFormat = Self.pixelFormat
        pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        self.device = device
        self.queue = queue
    }

    func makeCommandBuffer() -> (any MTLCommandBuffer)? {
        queue.makeCommandBuffer()
    }

    /// Encodes one frame into texture, clearing it first. The output is
    /// premultiplied alpha, which a non-opaque Metal layer expects.
    func draw(
        into texture: any MTLTexture,
        in buffer: any MTLCommandBuffer,
        time: Float,
        frame: VisualizerFrame,
        palette: DeskPalette,
        fadeFrom: Float
    ) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        // The shader reads at least one band, so silence before the first analysis is one zero.
        let bands = frame.bands.isEmpty ? [Float(0)] : frame.bands
        var uniforms = Uniforms(
            c0: palette.components(at: 0),
            c1: palette.components(at: 0.5),
            c2: palette.components(at: 1),
            size: SIMD2(Float(texture.width), Float(texture.height)),
            time: time,
            beat: frame.beat,
            fadeFrom: fadeFrom,
            bandCount: Int32(bands.count)
        )
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        bands.withUnsafeBytes { bytes in
            if let base = bytes.baseAddress {
                encoder.setFragmentBytes(base, length: bytes.count, index: 1)
            }
        }
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    /// Compiled by macOS when the renderer is made, so the build needs no
    /// Metal toolchain. One triangle covers the drawable; every pixel works
    /// out its own glow, so there are no extra passes or textures.
    static let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct Uniforms {
        float4 c0;
        float4 c1;
        float4 c2;
        float2 size;
        float time;
        float beat;
        float fadeFrom;
        int bandCount;
    };

    struct VOut {
        float4 position [[position]];
        float2 uv;       // 0..1, origin bottom-left
    };

    vertex VOut aurora_vertex(uint vid [[vertex_id]]) {
        float2 p = float2(vid == 1 ? 3.0 : -1.0, vid == 2 ? 3.0 : -1.0);
        VOut out;
        out.position = float4(p, 0.0, 1.0);
        out.uv = (p + 1.0) * 0.5;
        return out;
    }

    inline float3 palette(constant Uniforms& u, float t) {
        t = saturate(t);
        return t < 0.5 ? mix(u.c0.rgb, u.c1.rgb, t * 2.0) : mix(u.c1.rgb, u.c2.rgb, t * 2.0 - 1.0);
    }

    inline float sampleBands(constant float* bands, int count, float x) {
        float f = clamp(x, 0.0, 1.0) * float(max(count - 1, 0));
        int i = int(f);
        int j = min(i + 1, count - 1);
        return mix(bands[i], bands[j], f - float(i));
    }

    inline float hash21(float2 p) {
        p = fract(p * float2(123.34, 456.21));
        p += dot(p, p + 45.32);
        return fract(p.x * p.y);
    }

    inline float noise2(float2 p) {
        float2 i = floor(p);
        float2 f = fract(p);
        float a = hash21(i);
        float b = hash21(i + float2(1.0, 0.0));
        float c = hash21(i + float2(0.0, 1.0));
        float d = hash21(i + float2(1.0, 1.0));
        float2 w = f * f * (3.0 - 2.0 * f);
        return mix(mix(a, b, w.x), mix(c, d, w.x), w.y);
    }

    inline float fbm(float2 p) {
        float v = 0.0;
        float a = 0.5;
        for (int i = 0; i < 4; i++) {
            v += a * noise2(p);
            p = p * 2.03 + 17.1;
            a *= 0.5;
        }
        return v;
    }

    // Three ribbons, for the bass, the mids and the highs. Each drifts with a
    // slow wave and some noise, glows upward from a sharp lower edge, is
    // streaked with rays, and brightens with its band and the beat.
    fragment float4 aurora_fragment(VOut in [[stage_in]],
                                    constant Uniforms& u [[buffer(0)]],
                                    constant float* bands [[buffer(1)]]) {
        float2 uv = in.uv;
        float aspect = u.size.x / max(u.size.y, 1.0);
        float t = u.time * 0.06;
        float3 colour = float3(0.0);
        float cover = 0.0;
        for (int k = 0; k < 3; k++) {
            float fk = float(k);
            float energy = sampleBands(bands, u.bandCount, 0.06 + 0.32 * fk);
            float drift = 0.07 * sin(uv.x * aspect * (1.6 + 0.5 * fk) + t * (4.0 + fk) + fk * 2.1)
                        + 0.16 * (fbm(float2(uv.x * aspect * 1.2 + t * (0.8 + 0.4 * fk), fk * 7.3 + t * 0.5)) - 0.5);
            float d = uv.y - (0.42 + 0.14 * fk + drift);
            float ribbon = d > 0.0 ? exp(-d * (7.0 - 3.5 * energy)) : exp(d * 45.0);
            float rays = 0.55 + 0.45 * fbm(float2(uv.x * aspect * 14.0 + fk * 5.0, t * 3.0));
            float glow = ribbon * rays * (0.18 + 0.85 * energy) * (0.8 + 0.4 * u.beat);
            colour += palette(u, 0.15 + 0.35 * fk) * glow;
            cover += glow;
        }
        float a = saturate(cover * 0.75);
        float3 rgb = min(colour * 0.75, float3(a));
        if (u.fadeFrom < 1.0) {
            float keep = 1.0 - smoothstep(u.fadeFrom, min(u.fadeFrom + 0.2, 1.0), uv.y);
            a *= keep;
            rgb *= keep;
        }
        return float4(rgb, a);
    }
    """
}

extension DeskPalette {
    /// The gradient at t as sRGB components, for the shader.
    func components(at t: Double) -> SIMD4<Float> {
        guard let values = colour(at: t).components, values.count >= 4 else { return SIMD4(0, 0, 0, 1) }
        return SIMD4(Float(values[0]), Float(values[1]), Float(values[2]), Float(values[3]))
    }
}

/// The Aurora's view: a Metal layer drawn at half the display's resolution.
/// The scene is soft, so the compositor scaling it up doesn't show, and it
/// draws a quarter of the pixels. The prototype measured 56 MB saved that way
/// on a 1440p display beside a Retina one.
final class AuroraView: NSView {
    static let renderScale: CGFloat = 0.5

    let metalLayer = CAMetalLayer()

    init(frame: CGRect, device: any MTLDevice) {
        super.init(frame: frame)
        metalLayer.device = device
        metalLayer.pixelFormat = AuroraRenderer.pixelFormat
        metalLayer.framebufferOnly = true
        metalLayer.isOpaque = false
        // Two frames in flight instead of the default three: a third less memory.
        metalLayer.maximumDrawableCount = 2
        metalLayer.magnificationFilter = .linear
        metalLayer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        updateDrawableSize()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    override func makeBackingLayer() -> CALayer {
        metalLayer
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateDrawableSize()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateDrawableSize()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateDrawableSize()
    }

    private func updateDrawableSize() {
        let scale = (window?.backingScaleFactor ?? NSScreen.screens.first?.backingScaleFactor ?? 2) * Self.renderScale
        metalLayer.drawableSize = CGSize(
            width: max(1, (bounds.width * scale).rounded()),
            height: max(1, (bounds.height * scale).rounded())
        )
    }
}
