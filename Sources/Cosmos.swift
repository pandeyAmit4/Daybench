import SwiftUI
import AppKit

/// Themed living background.
/// - A flowing mesh of the theme's light, drifting slowly.
/// - A signature layer per theme: aurora curtains, rising embers with sun rays, nebula with
///   shooting stars, or drifting bokeh on paper.
/// - A parallax star field that follows the pointer.
/// `mood` (0…1, the focus score) gently raises the light when you're focused.
/// Runs at 30 fps while Daybench is in front, slows to a crawl behind other apps, and stops under Reduce Motion.
struct CosmosBackground: View {
    var mood: Double
    private var pointer: CGPoint { motion.pointer }   // -1…1

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var motion = Motion.shared

    struct Star { var p: CGPoint; var r: CGFloat; var phase: Double; var depth: Double; var bright: Bool }
    struct Mote { var x: Double; var speed: Double; var sway: Double; var phase: Double; var size: CGFloat; var depth: Double }

    private static let stars: [Star] = {
        var rng = SampleData.RNG(state: 42)
        return (0..<260).map { i in
            Star(p: CGPoint(x: rng.next(), y: rng.next()), r: CGFloat(rng.range(0.4, 1.5)),
                 phase: rng.range(0, 6.28), depth: rng.range(0.15, 1.0), bright: i % 37 == 0)
        }
    }()

    private static let motes: [Mote] = {
        var rng = SampleData.RNG(state: 7)
        return (0..<70).map { _ in
            Mote(x: rng.next(), speed: rng.range(0.006, 0.02), sway: rng.range(0.004, 0.02),
                 phase: rng.range(0, 6.28), size: CGFloat(rng.range(1.0, 3.2)), depth: rng.range(0.2, 1))
        }
    }()

    private static let bokeh: [Mote] = {
        var rng = SampleData.RNG(state: 3)
        return (0..<16).map { _ in
            Mote(x: rng.next(), speed: rng.range(0.004, 0.012), sway: rng.range(0.02, 0.06),
                 phase: rng.range(0, 6.28), size: CGFloat(rng.range(60, 220)), depth: rng.range(0.2, 1))
        }
    }()

    var body: some View {
        let theme = Theme.current
        TimelineView(.animation(minimumInterval: motion.interval(front: 1.0 / 15.0), paused: reduceMotion || motion.paused)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            ZStack {
                theme.base
                mesh(t, theme)
                    .offset(x: pointer.x * -14, y: pointer.y * -10)
                signature(t, theme)
                if theme.stars { starfield(t, theme) }
                if theme.isLight { paperGrain } else { vignette }
            }
        }
        .drawingGroup()
        .ignoresSafeArea()
    }

    // MARK: Flowing light

    private func mesh(_ t: Double, _ theme: Theme) -> some View {
        let k = theme.glowStrength * (0.75 + 0.4 * max(0, min(1, mood)))
        let g = theme.glows
        let b = theme.base
        func tint(_ i: Int, _ a: Double) -> Color { b.mix(with: g[i], by: min(1, a * k)) }
        // 4×4 grid: edges slide along their edge, interior points wander.
        var pts: [SIMD2<Float>] = []
        for j in 0..<4 {
            for i in 0..<4 {
                var x = Double(i) / 3, y = Double(j) / 3
                let s = Double(i * 4 + j)
                let edgeX = i == 0 || i == 3, edgeY = j == 0 || j == 3
                if !edgeX { x += 0.09 * sin(t * 0.11 + s * 1.7) }
                if !edgeY { y += 0.08 * cos(t * 0.09 + s * 2.3) }
                pts.append(SIMD2(Float(x), Float(y)))
            }
        }
        let colors: [Color] = [
            b, tint(0, 0.45), tint(0, 0.2), tint(0, 0.75),
            tint(2, 0.35), b, tint(1, 0.3), tint(0, 0.25),
            tint(1, 0.25), tint(2, 0.4), b, tint(2, 0.35),
            tint(1, 0.7), tint(1, 0.3), tint(2, 0.25), b,
        ]
        return MeshGradient(width: 4, height: 4, points: pts, colors: colors, smoothsColors: true)
            .scaleEffect(1.08)
    }

    // MARK: Signature layers

    @ViewBuilder
    private func signature(_ t: Double, _ theme: Theme) -> some View {
        switch theme.id {
        case "aurora": aurora(t, theme)
        case "eclipse": ZStack { rays(t, theme); motes(t, color: theme.glows[0], rising: true) }
        case "daylight": bokehLayer(t, theme)
        default: ZStack { motes(t, color: theme.starTint, rising: false); meteors(t, theme) }
        }
    }

    /// Curtains of polar light: wavy bands, bright at the lower hem and fading upward, shimmering along their length.
    private func aurora(_ t: Double, _ theme: Theme) -> some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let bands: [(Color, Double, Double, Double)] = [   // color, baseline, height, speed
                (theme.glows[0], 0.34, 0.30, 0.12),
                (theme.glows[1], 0.46, 0.22, 0.09),
                (theme.glows[2], 0.28, 0.26, 0.07),
            ]
            let n = 110
            ctx.blendMode = .screen
            for (bi, band) in bands.enumerated() {
                let (c, baseY, height, speed) = band
                let seg = w / CGFloat(n)
                for s in 0..<n {
                    let xn = Double(s) / Double(n)
                    let x = CGFloat(xn) * w
                    let wave = 0.07 * sin(xn * 6.28 * 1.2 + t * speed + Double(bi) * 2) + 0.025 * sin(xn * 6.28 * 4.5 - t * speed * 2.6)
                    let hem = CGFloat(baseY + wave) * h
                    let shimmer = 0.55 + 0.45 * sin(xn * 31 + t * 0.9 + Double(bi)) * sin(xn * 7 - t * 0.35)
                    let top = hem - CGFloat(height * (0.7 + 0.3 * shimmer)) * h
                    let a = 0.32 * shimmer * (0.6 + 0.4 * sin(xn * 3.14))
                    let rect = CGRect(x: x, y: top, width: seg + 1, height: hem - top + 6)
                    ctx.fill(Path(rect), with: .linearGradient(
                        Gradient(stops: [.init(color: c.opacity(0), location: 0),
                                         .init(color: c.opacity(a * 0.5), location: 0.7),
                                         .init(color: c.opacity(a), location: 0.96),
                                         .init(color: c.opacity(0), location: 1)]),
                        startPoint: CGPoint(x: x, y: top), endPoint: CGPoint(x: x, y: rect.maxY)))
                }
            }
        }
        .blur(radius: 10)
        .offset(x: pointer.x * -22, y: pointer.y * -8)
    }

    /// Slow sun rays fanning from beyond the top-right corner.
    private func rays(_ t: Double, _ theme: Theme) -> some View {
        Canvas { ctx, size in
            let origin = CGPoint(x: size.width * 1.02, y: -size.height * 0.12)
            let len = hypot(size.width, size.height) * 1.2
            ctx.blendMode = .screen
            for i in 0..<16 {
                let base = 1.75 + Double(i) * 0.06 + 0.03 * sin(t * 0.05 + Double(i))
                let spread = 0.012 + 0.01 * (0.5 + 0.5 * sin(t * 0.3 + Double(i) * 1.9))
                var p = Path()
                p.move(to: origin)
                p.addLine(to: CGPoint(x: origin.x + cos(base - spread) * len, y: origin.y + sin(base - spread) * len))
                p.addLine(to: CGPoint(x: origin.x + cos(base + spread) * len, y: origin.y + sin(base + spread) * len))
                p.closeSubpath()
                let a = 0.05 + 0.04 * sin(t * 0.21 + Double(i) * 2.7)
                ctx.fill(p, with: .radialGradient(Gradient(colors: [theme.corona.opacity(a), theme.corona.opacity(0)]),
                                                  center: origin, startRadius: 0, endRadius: len * 0.8))
            }
        }
        .blur(radius: 6)
    }

    /// Dust (drifting) or embers (rising, flickering).
    private func motes(_ t: Double, color: Color, rising: Bool) -> some View {
        Canvas { ctx, size in
            for m in Self.motes {
                let life = (t * m.speed + m.phase / 6.28).truncatingRemainder(dividingBy: 1)
                let y = rising ? (1.05 - life * 1.1) : (0.5 + 0.5 * sin(t * m.speed * 2 + m.phase))
                let x = m.x + m.sway * sin(t * 0.4 + m.phase) + (rising ? 0 : t * m.speed * 0.3).truncatingRemainder(dividingBy: 1)
                let px = CGFloat(x.truncatingRemainder(dividingBy: 1)) * size.width + pointer.x * CGFloat(m.depth) * 26
                let py = CGFloat(y) * size.height + pointer.y * CGFloat(m.depth) * 18
                let fade = rising ? sin(life * .pi) : 0.6
                let flicker = rising ? (0.7 + 0.3 * sin(t * 6 + m.phase * 9)) : 1
                let r = m.size * CGFloat(0.6 + m.depth * 0.6)
                ctx.opacity = fade * flicker * (0.15 + 0.45 * m.depth)
                ctx.fill(Path(ellipseIn: CGRect(x: px - r * 2.2, y: py - r * 2.2, width: r * 4.4, height: r * 4.4)),
                         with: .radialGradient(Gradient(colors: [color.opacity(0.35), color.opacity(0)]), center: CGPoint(x: px, y: py), startRadius: 0, endRadius: r * 2.2))
                ctx.fill(Path(ellipseIn: CGRect(x: px - r * 0.5, y: py - r * 0.5, width: r, height: r)), with: .color(color))
            }
        }
    }

    /// Occasional shooting stars: one chance every few seconds, placed by a seeded generator.
    private func meteors(_ t: Double, _ theme: Theme) -> some View {
        Canvas { ctx, size in
            let period = 6.5
            for back in 0..<2 {
                let n = Int(t / period) - back
                var rng = SampleData.RNG(state: UInt64(abs(n) &* 2654435761 % 1_000_003) + 11)
                guard rng.next() < 0.65 else { continue }
                let startT = Double(n) * period + rng.range(0, period - 1.4)
                let dur = rng.range(0.7, 1.2)
                let k = (t - startT) / dur
                guard k > 0, k < 1 else { continue }
                let x0 = rng.range(0.15, 0.95) * size.width, y0 = rng.range(0.02, 0.35) * size.height
                let ang = rng.range(2.4, 2.75)   // heading down-left
                let travel = rng.range(220, 420)
                let head = CGPoint(x: x0 + cos(ang) * travel * k, y: y0 + sin(ang) * travel * k)
                let tailLen = 140 * sin(k * .pi)
                let tail = CGPoint(x: head.x - cos(ang) * tailLen, y: head.y - sin(ang) * tailLen)
                var p = Path(); p.move(to: tail); p.addLine(to: head)
                let fade = sin(k * .pi)
                ctx.stroke(p, with: .linearGradient(Gradient(colors: [theme.starTint.opacity(0), theme.starTint.opacity(0.9 * fade)]),
                                                    startPoint: tail, endPoint: head), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                ctx.fill(Path(ellipseIn: CGRect(x: head.x - 2, y: head.y - 2, width: 4, height: 4)), with: .color(theme.starTint.opacity(fade)))
            }
        }
    }

    /// Big soft circles of colored light drifting over paper.
    private func bokehLayer(_ t: Double, _ theme: Theme) -> some View {
        Canvas { ctx, size in
            ctx.blendMode = .multiply
            for (i, b) in Self.bokeh.enumerated() {
                let c = theme.glows[i % theme.glows.count]
                let x = (b.x + t * b.speed * 0.2).truncatingRemainder(dividingBy: 1.3) - 0.15
                let y = 0.5 + 0.42 * sin(t * b.speed + b.phase)
                let px = CGFloat(x) * size.width + pointer.x * CGFloat(b.depth) * 30
                let py = CGFloat(y) * size.height + pointer.y * CGFloat(b.depth) * 20
                let r = b.size * CGFloat(0.8 + 0.2 * sin(t * 0.3 + b.phase))
                ctx.opacity = 0.18 + 0.12 * b.depth
                ctx.fill(Path(ellipseIn: CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2)),
                         with: .radialGradient(Gradient(colors: [c, c.opacity(0)]), center: CGPoint(x: px, y: py), startRadius: r * 0.2, endRadius: r))
            }
        }
    }

    // MARK: Stars

    private func starfield(_ t: Double, _ theme: Theme) -> some View {
        Canvas { ctx, size in
            for s in Self.stars {
                let x = s.p.x * size.width + pointer.x * CGFloat(s.depth) * 22
                let y = s.p.y * size.height + pointer.y * CGFloat(s.depth) * 16
                let tw = 0.55 + 0.45 * sin(t * (0.5 + s.depth) + s.phase)
                let r = s.r * CGFloat(0.55 + s.depth * 0.5)
                ctx.opacity = tw * (0.25 + s.depth * 0.55)
                ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(theme.starTint))
                if s.bright {
                    // four-point flare on a few bright stars
                    let f = CGFloat(5 + 4 * tw)
                    var p = Path()
                    p.move(to: CGPoint(x: x - f, y: y)); p.addLine(to: CGPoint(x: x + f, y: y))
                    p.move(to: CGPoint(x: x, y: y - f)); p.addLine(to: CGPoint(x: x, y: y + f))
                    ctx.opacity = tw * 0.55
                    ctx.stroke(p, with: .color(theme.starTint), lineWidth: 0.7)
                }
            }
        }
    }

    private var vignette: some View {
        RadialGradient(colors: [.clear, .black.opacity(0.55)], center: .center, startRadius: 320, endRadius: 1150)
            .allowsHitTesting(false)
    }

    private var paperGrain: some View {
        Canvas { ctx, size in
            var rng = SampleData.RNG(state: 9)
            for _ in 0..<1400 {
                let p = CGPoint(x: rng.next() * size.width, y: rng.next() * size.height)
                ctx.opacity = rng.range(0.02, 0.06)
                ctx.fill(Path(ellipseIn: CGRect(x: p.x, y: p.y, width: 1.2, height: 1.2)), with: .color(.black))
            }
        }
        .allowsHitTesting(false)
    }
}
