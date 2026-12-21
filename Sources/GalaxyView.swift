import SwiftUI
import AppKit
import MetalKit

/// The dark themes' background, drawn on the GPU: layered nebula with parallax, a tilted spiral galaxy
/// with dust lanes and resolved stars, five depths of stars that drift and follow the pointer at different
/// speeds, and the occasional shooting star. Costs almost no CPU; the shader is compiled once at launch.
struct GalaxyBackground: NSViewRepresentable {
    var mood: Double
    var themeID: String

    static var available: Bool { GalaxyMTKView.pipeline != nil }

    func makeNSView(context: Context) -> GalaxyMTKView {
        let v = GalaxyMTKView()
        v.apply(Theme.current, mood: mood)
        return v
    }

    func updateNSView(_ v: GalaxyMTKView, context: Context) {
        v.apply(Theme.current, mood: mood)
    }
}

struct GalaxyUniforms {
    var base: SIMD4<Float> = .zero
    var g0: SIMD4<Float> = .zero
    var g1: SIMD4<Float> = .zero
    var g2: SIMD4<Float> = .zero
    var star: SIMD4<Float> = .zero
    var params: SIMD4<Float> = .zero    // time, mood, unused, stars on
    var params2: SIMD4<Float> = .zero   // resolution x, y, pointer x, y
    var params3: SIMD4<Float> = .zero   // nebula strength, galaxy, unused, unused
}

final class GalaxyMTKView: MTKView, MTKViewDelegate {
    static let sharedDevice = MTLCreateSystemDefaultDevice()

    static let pipeline: MTLRenderPipelineState? = {
        guard let device = sharedDevice,
              let lib = try? device.makeLibrary(source: GalaxyShader.source, options: nil),
              let v = lib.makeFunction(name: "galaxyVertex"), let f = lib.makeFunction(name: "galaxyFragment") else { return nil }
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = v
        d.fragmentFunction = f
        d.colorAttachments[0].pixelFormat = .bgra8Unorm
        return try? device.makeRenderPipelineState(descriptor: d)
    }()

    private var uniforms = GalaxyUniforms()
    private var queue: MTLCommandQueue?
    private var pointer = SIMD2<Float>(0, 0)
    private let startTime = CACurrentMediaTime()
    private var frozenTime: Float?
    private var governor: Timer?
    /// Points, not Retina pixels: the background is soft and sits behind glass, and this quarters the GPU work.
    private let renderScale: CGFloat = 1.0

    init() {
        super.init(frame: .zero, device: Self.sharedDevice)
        delegate = self
        colorPixelFormat = .bgra8Unorm
        framebufferOnly = true
        autoResizeDrawable = false
        preferredFramesPerSecond = 20
        queue = device?.makeCommandQueue()
        governor = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.govern() }
        }
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not used") }

    deinit { governor?.invalidate() }

    /// Never takes clicks: it's only a background.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        drawableSize = CGSize(width: max(1, newSize.width * renderScale), height: max(1, newSize.height * renderScale))
    }

    /// Smooth in front, a slow drift behind other apps, stopped when the window can't be seen.
    private func govern() {
        let m = Motion.shared
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if reduce {
            if frozenTime == nil { frozenTime = Float(CACurrentMediaTime() - startTime) }
            preferredFramesPerSecond = 1
        } else {
            frozenTime = nil
            preferredFramesPerSecond = m.active ? 20 : 4
        }
        isPaused = m.paused
    }

    func apply(_ t: Theme, mood: Double) {
        func rgba(_ c: Color) -> SIMD4<Float> {
            let n = NSColor(c).usingColorSpace(.sRGB) ?? .black
            return SIMD4(Float(n.redComponent), Float(n.greenComponent), Float(n.blueComponent), 1)
        }
        uniforms.base = rgba(t.base)
        uniforms.g0 = rgba(t.glows[0])
        uniforms.g1 = rgba(t.glows[min(1, t.glows.count - 1)])
        uniforms.g2 = rgba(t.glows[min(2, t.glows.count - 1)])
        uniforms.star = rgba(t.starTint)
        uniforms.params.y = Float(mood)
        uniforms.params.w = t.stars ? 1 : 0
        uniforms.params3.x = Float(t.glowStrength)
        uniforms.params3.y = t.stars ? 1 : 0
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let pipeline = Self.pipeline, let queue,
              let pass = currentRenderPassDescriptor, let drawable = currentDrawable,
              let buffer = queue.makeCommandBuffer(),
              let enc = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        // Ease the pointer so the parallax glides rather than jumps.
        let target = MainActor.assumeIsolated { SIMD2<Float>(Float(Motion.shared.pointer.x), Float(Motion.shared.pointer.y)) }
        pointer += (target - pointer) * 0.12
        uniforms.params.x = frozenTime ?? Float(CACurrentMediaTime() - startTime)
        uniforms.params2 = SIMD4(Float(drawableSize.width), Float(drawableSize.height), pointer.x, -pointer.y)
        enc.setRenderPipelineState(pipeline)
        enc.setFragmentBytes(&uniforms, length: MemoryLayout<GalaxyUniforms>.stride, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }
}

enum GalaxyShader {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct U { float4 base; float4 g0; float4 g1; float4 g2; float4 star; float4 params; float4 params2; float4 params3; };
    struct VOut { float4 pos [[position]]; float2 uv; };

    vertex VOut galaxyVertex(uint vid [[vertex_id]]) {
        float2 p = float2((vid << 1) & 2, vid & 2);
        VOut o; o.pos = float4(p * 2.0 - 1.0, 0.0, 1.0); o.uv = float2(p.x, 1.0 - p.y); return o;
    }

    float hash21(float2 p) { p = fract(p * float2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }

    float noise(float2 p) {
        float2 i = floor(p), f = fract(p);
        float2 u = f * f * (3.0 - 2.0 * f);
        float a = hash21(i), b = hash21(i + float2(1, 0)), c = hash21(i + float2(0, 1)), d = hash21(i + float2(1, 1));
        return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
    }

    float fbm(float2 p) {
        float v = 0.0, a = 0.5;
        float2x2 m = float2x2(1.6, 1.2, -1.2, 1.6);
        for (int i = 0; i < 5; i++) { v += a * noise(p); p = m * p; a *= 0.5; }
        return v;
    }

    float2 rot(float2 p, float a) { float c = cos(a), s = sin(a); return float2(c * p.x - s * p.y, s * p.x + c * p.y); }

    fragment float4 galaxyFragment(VOut in [[stage_in]], constant U& u [[buffer(0)]]) {
        float t = u.params.x, mood = u.params.y, starsOn = u.params.w;
        float2 res = u.params2.xy, ptr = u.params2.zw;
        float strength = u.params3.x, galaxyOn = u.params3.y;
        float2 frag = in.uv * res;
        float2 p = (frag - 0.5 * res) / res.y;

        float3 col = u.base.rgb;
        col += u.g2.rgb * 0.07 * smoothstep(0.9, -0.7, p.y);

        // Nebula: three depths of domain-warped clouds, the nearer ones moving more with the pointer.
        for (int i = 0; i < 3; i++) {
            float fi = float(i);
            float d = (fi + 1.0) / 3.0;
            float2 q = p * (1.05 + fi * 0.65) + ptr * (0.012 + 0.05 * d) + float2(t * 0.0035 * (1.0 + fi), -t * 0.0018) + fi * 7.31;
            float w = fbm(q * 1.25 + float2(t * 0.005, 0.0));
            float n = fbm(q + 1.7 * float2(w, fbm(q * 1.1 + 4.1)));
            float3 c = mix(u.g0.rgb, u.g1.rgb, smoothstep(0.25, 0.8, w));
            c = mix(c, u.g2.rgb, smoothstep(0.55, 0.95, n) * 0.55);
            float a = smoothstep(0.42, 0.95, n) * strength * (0.78 - 0.2 * fi) * (0.85 + 0.3 * mood);
            col += c * a * 0.5;
            // A faint darker filament between the clouds adds volume.
            col *= 1.0 - 0.18 * smoothstep(0.55, 0.75, fbm(q * 2.3 + 9.0)) * (1.0 - a);
        }

        // Spiral galaxy, tilted away from us, slowly turning.
        if (galaxyOn > 0.5) {
            float2 gc = float2(0.27, -0.06) + ptr * 0.03;
            float2 d = rot(p - gc, -0.5);
            float2 dp = float2(d.x, d.y / 0.36) / 0.44;          // undo the tilt: disk-plane coordinates
            float r = length(dp);
            float spin = t * 0.018;
            float2 dr = rot(dp, spin);
            float ang = atan2(dp.y, dp.x);
            float arms = cos(2.0 * (ang - spin) - log(r + 0.02) * 3.3);
            float armMask = pow(0.5 + 0.5 * arms, 2.0);
            float disk = exp(-r * 2.4) * smoothstep(1.35, 0.15, r);
            float tex = fbm(dr * 3.2 + 5.0);
            float dens = disk * (0.22 + 1.0 * armMask) * (0.5 + 0.8 * tex);
            float dust = smoothstep(0.52, 0.78, fbm(dr * 6.5 + 11.0)) * (0.35 + armMask) * exp(-r * 2.6);
            float bulge = exp(-dot(d, d) * 260.0) * 0.55 + exp(-length(d) * 16.0) * 0.22;
            float3 armCol = mix(float3(0.55, 0.6, 0.95), mix(u.g0.rgb, u.g1.rgb, 0.5), 0.55) * 0.9 + float3(0.1);
            float3 coreCol = mix(u.star.rgb, float3(1.0, 0.82, 0.58), 0.55);
            // Individual stars resolved in the arms.
            float2 gg = dr * 95.0;
            float2 gi = floor(gg);
            float2 gf = fract(gg) - 0.5 - (float2(hash21(gi + 3.1), hash21(gi + 7.7)) - 0.5) * 0.6;
            float grain = step(0.84, hash21(gi)) * exp(-dot(gf, gf) * 38.0) * dens * 3.2;
            col *= 1.0 - 0.45 * dust;
            float3 g = armCol * dens * 1.15 + coreCol * bulge + float3(0.92, 0.94, 1.0) * grain;
            g *= 0.8 + 0.3 * mood;
            col += g / (1.0 + g * 0.9);   // soft roll-off so the core glows instead of clipping
        }

        // Stars at five depths: far ones small, dim and slow; near ones larger, brighter, faster.
        if (starsOn > 0.5) {
            for (int k = 0; k < 5; k++) {
                float z = float(k) / 4.0;
                float scale = mix(72.0, 9.0, z);
                float2 q = p * scale + ptr * (0.25 + 2.8 * z) + float2(t * (0.015 + 0.11 * z), t * 0.008 * z) + float(k) * 13.1;
                float2 cell = floor(q);
                float2 f = fract(q) - 0.5;
                float h = hash21(cell + float(k) * 17.0);
                if (h > mix(0.6, 0.82, z)) {
                    float2 o = (float2(hash21(cell + 1.7), hash21(cell + 9.2)) - 0.5) * 0.7;
                    float2 dd = (f - o) / scale * res.y;
                    float size = mix(0.5, 1.45, z) * (0.6 + 0.8 * hash21(cell + 4.4));
                    float tw = 0.62 + 0.38 * sin(t * (0.8 + 3.0 * hash21(cell + 2.2)) + h * 40.0);
                    float s = exp(-dot(dd, dd) / (size * size)) * tw;
                    float3 sc = mix(u.star.rgb, mix(float3(0.7, 0.8, 1.0), float3(1.0, 0.78, 0.58), hash21(cell + 6.6)), 0.5);
                    if (z > 0.7 && h > 0.965) {
                        s += exp(-length(dd) / 5.0) * 0.28 * tw;
                        s += (exp(-abs(dd.x) * 0.8) * exp(-dd.y * dd.y * 0.015) + exp(-abs(dd.y) * 0.8) * exp(-dd.x * dd.x * 0.015)) * 0.3 * tw;
                    }
                    col += sc * s * mix(0.5, 1.1, z);
                }
            }

            // A shooting star every so often.
            float slot = floor(t / 9.0);
            float lt = t - slot * 9.0;
            if (lt < 1.2 && hash21(float2(slot, 5.0)) > 0.35) {
                float2 a0 = float2(hash21(float2(slot, 1.0)) * 1.6 - 0.4, 0.15 + hash21(float2(slot, 2.0)) * 0.35);
                float2 dir = normalize(float2(-1.0, -0.42));
                float2 head = a0 + dir * lt * 0.85;
                float2 tail = head - dir * 0.24;
                float2 pa = p - tail, ba = head - tail;
                float hh = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
                float dist = length(pa - ba * hh) * res.y;
                float fade = smoothstep(0.0, 0.12, lt) * smoothstep(1.2, 0.7, lt);
                col += u.star.rgb * exp(-dist * dist / 2.2) * hh * hh * fade;
            }
        }

        // Vignette, then a whisper of grain so gradients don't band.
        col *= mix(1.0, 0.55, smoothstep(0.45, 1.25, length(p * float2(0.85, 1.0))));
        col += (hash21(frag + fract(t) * 91.0) - 0.5) / 255.0;
        return float4(col, 1.0);
    }
    """
}
