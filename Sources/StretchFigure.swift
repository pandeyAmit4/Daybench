import SwiftUI

// MARK: - Pose

/// A body pose as joint angles, so limbs keep their length while they move.
/// Angles are degrees measured clockwise from straight up on screen: 0 up, 90 right, 180 down, 270 left.
/// Upper arms and thighs are world angles; forearms, shins and hands are bends relative to the parent.
struct FigurePose {
    var lean = 0.0          // torso
    var headTilt = 0.0      // relative to torso
    var headX = 0.0         // head slide (chin tucks, turning)
    var shrug = 0.0         // shoulders up
    var shoulderW = 1.0     // < 1 reads as a twist, > 1 as the chest opening
    var lUpper = 188.0, lFore = 0.0, lHand = 0.0
    var rUpper = 172.0, rFore = 0.0, rHand = 0.0
    var lThigh = 184.0, lShin = 0.0
    var rThigh = 176.0, rShin = 0.0
    var lift = 0.0          // whole body up (calf raises)
    var drop = 0.0          // pelvis down (lunges)
    var spread = 1.0        // 0 fist, 1 fingers spread
    var palms = 0.0         // cupped hands over the eyes
    var gaze = 0.0          // look toward the far point

    /// Blends two poses. Every field is a plain number, so this is a straight mix.
    static func mix(_ a: FigurePose, _ b: FigurePose, _ t: Double) -> FigurePose {
        func m(_ x: Double, _ y: Double) -> Double { x + (y - x) * t }
        return FigurePose(lean: m(a.lean, b.lean), headTilt: m(a.headTilt, b.headTilt), headX: m(a.headX, b.headX),
                          shrug: m(a.shrug, b.shrug), shoulderW: m(a.shoulderW, b.shoulderW),
                          lUpper: m(a.lUpper, b.lUpper), lFore: m(a.lFore, b.lFore), lHand: m(a.lHand, b.lHand),
                          rUpper: m(a.rUpper, b.rUpper), rFore: m(a.rFore, b.rFore), rHand: m(a.rHand, b.rHand),
                          lThigh: m(a.lThigh, b.lThigh), lShin: m(a.lShin, b.lShin),
                          rThigh: m(a.rThigh, b.rThigh), rShin: m(a.rShin, b.rShin),
                          lift: m(a.lift, b.lift), drop: m(a.drop, b.drop), spread: m(a.spread, b.spread),
                          palms: m(a.palms, b.palms), gaze: m(a.gaze, b.gaze))
    }
}

/// How one stretch moves: the view, whether there's a chair, and timed keyframes over one cycle.
struct FigureScript {
    enum View { case front, side }
    var view: View
    var seated: Bool
    var cycle: Double
    var keys: [(Double, FigurePose)]

    func pose(at time: Double) -> FigurePose {
        let p = (time / cycle).truncatingRemainder(dividingBy: 1)
        guard let next = keys.firstIndex(where: { $0.0 >= p }), next > 0 else { return keys[0].1 }
        let (t0, a) = keys[next - 1], (t1, b) = keys[next]
        let k = t1 > t0 ? (p - t0) / (t1 - t0) : 1
        let eased = k * k * (3 - 2 * k)   // smoothstep: settle into and out of every hold
        return .mix(a, b, eased)
    }

    /// The pose a still preview shows: the stretch at its fullest.
    var peak: FigurePose { keys.count > 2 ? keys[keys.count / 2].1 : keys[0].1 }
}

// MARK: - Choreography

enum Choreography {
    static let frontSit: FigurePose = {
        var p = FigurePose(); p.lThigh = 205; p.lShin = -25; p.rThigh = 155; p.rShin = 25
        p.lUpper = 192; p.rUpper = 168; return p
    }()
    static let sideSit: FigurePose = {
        var p = FigurePose(); p.lThigh = 90; p.lShin = 90; p.rThigh = 92; p.rShin = 88
        p.lUpper = 165; p.lFore = -70; p.rUpper = 160; p.rFore = -68; return p
    }()
    static let sideStand: FigurePose = {
        var p = FigurePose(); p.lThigh = 181; p.rThigh = 179; p.lUpper = 182; p.rUpper = 178; return p
    }()

    static func with(_ base: FigurePose, _ edit: (inout FigurePose) -> Void) -> FigurePose { var p = base; edit(&p); return p }

    static func script(for id: String) -> FigureScript {
        switch id {
        case "neck-tilt":
            let tilt = with(frontSit) { $0.headTilt = 34; $0.lUpper = 196 }
            return FigureScript(view: .front, seated: true, cycle: 7, keys: [(0, frontSit), (0.3, tilt), (0.72, tilt), (1, frontSit)])
        case "chin-tuck":
            let forward = with(sideSit) { $0.headX = 0.022 }
            let tucked = with(sideSit) { $0.headX = -0.016; $0.headTilt = -4 }
            return FigureScript(view: .side, seated: true, cycle: 3.4, keys: [(0, forward), (0.4, tucked), (0.7, tucked), (1, forward)])
        case "shoulder-rolls":
            let up = with(frontSit) { $0.shrug = 0.035; $0.shoulderW = 1.04 }
            let back = with(frontSit) { $0.shrug = 0.012; $0.shoulderW = 1.13 }
            let down = with(frontSit) { $0.shrug = -0.008; $0.shoulderW = 1.02 }
            return FigureScript(view: .front, seated: true, cycle: 3, keys: [(0, frontSit), (0.3, up), (0.55, back), (0.8, down), (1, frontSit)])
        case "chest-opener":
            let open = with(frontSit) { $0.lUpper = 262; $0.lFore = 96; $0.rUpper = 98; $0.rFore = -96; $0.shoulderW = 1.12; $0.headTilt = 0 }
            let wider = with(open) { $0.shoulderW = 1.18 }
            return FigureScript(view: .front, seated: true, cycle: 6, keys: [(0, frontSit), (0.3, open), (0.75, wider), (1, frontSit)])
        case "upper-back":
            let reach = with(sideSit) { $0.lean = 16; $0.headTilt = 22; $0.rUpper = 92; $0.rFore = 0; $0.lUpper = 96; $0.lFore = 0 }
            let round = with(reach) { $0.lean = 21 }
            return FigureScript(view: .side, seated: true, cycle: 6, keys: [(0, sideSit), (0.35, reach), (0.75, round), (1, sideSit)])
        case "side-reach":
            let reach = with(frontSit) { $0.lean = -17; $0.rUpper = -22; $0.rFore = -12; $0.lUpper = 205; $0.headTilt = -6 }
            let deeper = with(reach) { $0.lean = -22; $0.rUpper = -30 }
            return FigureScript(view: .front, seated: true, cycle: 7, keys: [(0, frontSit), (0.35, reach), (0.75, deeper), (1, frontSit)])
        case "seated-twist":
            let twist = with(frontSit) { $0.shoulderW = 0.55; $0.headX = 0.026; $0.lUpper = 150; $0.lFore = 18; $0.rUpper = 196; $0.rFore = 8 }
            return FigureScript(view: .front, seated: true, cycle: 7, keys: [(0, frontSit), (0.35, twist), (0.75, twist), (1, frontSit)])
        case "wrist-flexor":
            let out = with(sideSit) { $0.rUpper = 90; $0.rFore = 0; $0.rHand = 0; $0.lUpper = 120; $0.lFore = -28 }
            let stretch = with(out) { $0.rHand = -62 }
            return FigureScript(view: .side, seated: true, cycle: 6, keys: [(0, sideSit), (0.25, out), (0.45, stretch), (0.8, stretch), (1, sideSit)])
        case "wrist-extensor":
            let out = with(sideSit) { $0.rUpper = 90; $0.rFore = 0; $0.rHand = 0; $0.lUpper = 120; $0.lFore = -28 }
            let stretch = with(out) { $0.rHand = 64 }
            return FigureScript(view: .side, seated: true, cycle: 6, keys: [(0, sideSit), (0.25, out), (0.45, stretch), (0.8, stretch), (1, sideSit)])
        case "fist-spread":
            let up = with(frontSit) { $0.lUpper = 196; $0.lFore = 150; $0.rUpper = 164; $0.rFore = -150 }
            let fist = with(up) { $0.spread = 0 }
            return FigureScript(view: .front, seated: true, cycle: 2, keys: [(0, fist), (0.4, up), (0.6, up), (1, fist)])
        case "hip-flexor":
            let lunge = with(sideStand) {
                $0.rThigh = 128; $0.rShin = 52; $0.lThigh = 214; $0.lShin = -14; $0.drop = 0.045
                $0.rUpper = 196; $0.rFore = -105; $0.lUpper = 200; $0.lFore = -105; $0.lean = -3
            }
            let deeper = with(lunge) { $0.drop = 0.056; $0.lThigh = 220 }
            return FigureScript(view: .side, seated: false, cycle: 8, keys: [(0, sideStand), (0.3, lunge), (0.75, deeper), (1, sideStand)])
        case "forward-fold":
            let fold = with(sideStand) { $0.lean = 112; $0.headTilt = 18; $0.rUpper = 176; $0.lUpper = 183; $0.rThigh = 170; $0.rShin = 14; $0.lThigh = 172; $0.lShin = 12 }
            let deeper = with(fold) { $0.lean = 122 }
            return FigureScript(view: .side, seated: false, cycle: 7, keys: [(0, sideStand), (0.4, fold), (0.75, deeper), (1, sideStand)])
        case "calf-raises":
            let up = with(sideStand) { $0.lift = 0.032 }
            return FigureScript(view: .side, seated: false, cycle: 2.4, keys: [(0, sideStand), (0.4, up), (0.6, up), (1, sideStand)])
        case "eyes-20":
            let look = with(frontSit) { $0.headX = 0.012; $0.headTilt = 5; $0.gaze = 1 }
            return FigureScript(view: .front, seated: true, cycle: 6, keys: [(0, frontSit), (0.25, look), (0.85, look), (1, frontSit)])
        case "palming":
            let cup = with(frontSit) { $0.lUpper = 206; $0.lFore = 150; $0.rUpper = 154; $0.rFore = -150; $0.palms = 1; $0.headTilt = 0 }
            return FigureScript(view: .front, seated: true, cycle: 6, keys: [(0, frontSit), (0.25, cup), (0.85, cup), (1, frontSit)])
        default:
            return FigureScript(view: .front, seated: true, cycle: 6, keys: [(0, frontSit), (0.5, frontSit), (1, frontSit)])
        }
    }
}

// MARK: - Figure

/// An animated figure that performs a stretch. Pass `time` to drive it (the coach uses the stretch's own
/// clock, so pausing freezes it); leave `animated` off for a still preview of the stretch at its fullest.
struct StretchFigure: View {
    var stretch: Stretch
    var mirrored = false
    var animated = true
    var paused = false
    /// In the coach's own window, a panel over the main window shouldn't freeze the exercise.
    var live = false

    var body: some View {
        let script = Choreography.script(for: stretch.id)
        let tint = stretch.area.tint
        let ink = Ink.c
        if animated {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: paused || (!live && Motion.shared.paused))) { tl in
                let t = tl.date.timeIntervalSinceReferenceDate
                Canvas { ctx, size in
                    FigureRenderer.draw(&ctx, size: size, script: script, pose: script.pose(at: t), breath: sin(t * .pi / 4),
                                        area: stretch.area, tint: tint, ink: ink, mirrored: mirrored)
                }
            }
        } else {
            Canvas { ctx, size in
                FigureRenderer.draw(&ctx, size: size, script: script, pose: script.peak, breath: 0,
                                    area: stretch.area, tint: tint, ink: ink, mirrored: mirrored)
            }
        }
    }
}

enum FigureRenderer {
    // Segment lengths in a unit box.
    static let torso = 0.23, neck = 0.045, headR = 0.058, upper = 0.13, fore = 0.12, hand = 0.045
    static let thigh = 0.165, shin = 0.165, shoulderHalf = 0.085, hipHalf = 0.048

    static func v(_ deg: Double) -> CGVector {
        let r = deg * .pi / 180
        return CGVector(dx: sin(r), dy: -cos(r))
    }

    static func draw(_ ctx: inout GraphicsContext, size: CGSize, script: FigureScript, pose p: FigurePose, breath: Double,
                     area: BodyArea, tint: Color, ink: Color, mirrored: Bool) {
        let s = min(size.width, size.height)
        let origin = CGPoint(x: (size.width - s) / 2, y: (size.height - s) / 2)
        let side = script.view == .side
        func P(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: origin.x + (mirrored ? 1 - x : x) * s, y: origin.y + y * s)
        }
        func add(_ a: (Double, Double), _ len: Double, _ deg: Double) -> (Double, Double) {
            let d = v(deg); return (a.0 + d.dx * len, a.1 + d.dy * len)
        }

        // Body layout
        let pelvis = (0.5 + (side ? -0.04 : 0), (script.seated ? 0.57 : 0.5) + p.drop - p.lift)
        let floorY = script.seated ? (side ? 0.86 : 0.8) : 0.86
        let thighScale = script.seated && !side ? 0.36 : 1.0
        let chest = add(pelvis, torso, p.lean)
        let breathe = 1 + 0.025 * breath
        let sw = shoulderHalf * p.shoulderW * breathe * (side ? 0 : 1)
        let perp = v(p.lean + 90)
        let shoulderMid = (chest.0, chest.1 - p.shrug)
        let lS = (shoulderMid.0 - perp.dx * sw, shoulderMid.1 - perp.dy * sw)
        let rS = (shoulderMid.0 + perp.dx * sw, shoulderMid.1 + perp.dy * sw)
        let neckTop = add(chest, neck, p.lean)
        let headC0 = add(neckTop, headR * 0.95, p.lean + p.headTilt)
        let headC = (headC0.0 + p.headX, headC0.1)
        let hw = hipHalf * (side ? 0 : 1)
        let lH = (pelvis.0 - hw, pelvis.1), rH = (pelvis.0 + hw, pelvis.1)

        // Limbs
        let lE = add(lS, upper, p.lUpper), lW = add(lE, fore, p.lUpper + p.lFore), lF = add(lW, hand, p.lUpper + p.lFore + p.lHand)
        let rE = add(rS, upper, p.rUpper), rW = add(rE, fore, p.rUpper + p.rFore), rF = add(rW, hand, p.rUpper + p.rFore + p.rHand)
        let lK = add(lH, thigh * thighScale, p.lThigh), lA = add(lK, shin, p.lThigh + p.lShin)
        let rK = add(rH, thigh * thighScale, p.rThigh), rA = add(rK, shin, p.rThigh + p.rShin)

        let w = s * 0.052
        func stroke(_ pts: [(Double, Double)], _ color: Color, _ width: CGFloat) {
            var path = Path()
            path.move(to: P(pts[0].0, pts[0].1))
            for q in pts.dropFirst() { path.addLine(to: P(q.0, q.1)) }
            ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
        }

        // Floor and chair
        stroke([(0.18, floorY), (0.82, floorY)], ink.opacity(0.12), s * 0.008)
        if script.seated {
            let chair = ink.opacity(0.14)
            if side {
                stroke([(pelvis.0 - 0.07, pelvis.1 + 0.035), (pelvis.0 + 0.13, pelvis.1 + 0.035)], chair, s * 0.022)
                stroke([(pelvis.0 - 0.07, pelvis.1 + 0.035), (pelvis.0 - 0.09, pelvis.1 - 0.2)], chair, s * 0.022)
                stroke([(pelvis.0 - 0.05, pelvis.1 + 0.04), (pelvis.0 - 0.05, floorY)], chair, s * 0.016)
                stroke([(pelvis.0 + 0.11, pelvis.1 + 0.04), (pelvis.0 + 0.11, floorY)], chair, s * 0.016)
            } else {
                let back = Path(roundedRect: CGRect(origin: P(0.33, pelvis.1 - 0.27), size: CGSize(width: s * 0.34, height: s * 0.3)), cornerRadius: s * 0.04)
                ctx.fill(back, with: .color(ink.opacity(0.06)))
                stroke([(0.34, pelvis.1 + 0.03), (0.66, pelvis.1 + 0.03)], chair, s * 0.024)
                stroke([(0.37, pelvis.1 + 0.04), (0.36, floorY)], chair, s * 0.016)
                stroke([(0.63, pelvis.1 + 0.04), (0.64, floorY)], chair, s * 0.016)
            }
        }

        // The area being stretched glows softly, in time with the breath.
        let focus: (Double, Double) = {
            switch area {
            case .neck: return neckTop
            case .shoulders: return shoulderMid
            case .back: return add(pelvis, torso * 0.55, p.lean)
            case .wrists: return side ? rW : ((lW.0 + rW.0) / 2, (lW.1 + rW.1) / 2)
            case .hips: return pelvis
            case .legs: return side ? rA : ((lK.0 + rK.0) / 2, (lK.1 + rK.1) / 2)
            case .eyes: return headC
            }
        }()
        let fr = s * (0.13 + 0.025 * breath)
        let fc = P(focus.0, focus.1)
        ctx.fill(Path(ellipseIn: CGRect(x: fc.x - fr, y: fc.y - fr, width: fr * 2, height: fr * 2)),
                 with: .radialGradient(Gradient(colors: [tint.opacity(0.45), tint.opacity(0)]), center: fc, startRadius: 0, endRadius: fr))

        // Far limbs first, dimmer, so the figure reads in depth.
        let far = ink.opacity(side ? 0.38 : 0.85), near = ink.opacity(0.95)
        stroke([lH, lK, lA], side ? far : near, w)
        if side { stroke([lS, lE, lW, lF], far, w * 0.85) }

        // Feet
        func foot(_ a: (Double, Double), _ dir: Double) {
            if side {
                // Toes stay on the floor, so lifting the body tilts the foot by itself.
                let toe = (a.0 + 0.055, floorY)
                stroke([a, toe], ink.opacity(0.9), w * 0.8)
            } else {
                stroke([a, (a.0 + dir * 0.03, a.1 + 0.008)], ink.opacity(0.9), w * 0.8)
            }
        }
        foot(lA, -1)

        // Torso: a soft capsule from hips to shoulders.
        stroke([pelvis, chest], near, s * (side ? 0.075 : 0.11))
        if !side { stroke([lS, rS], near, w) }
        stroke([chest, neckTop], near, w * 0.8)

        stroke([rH, rK, rA], near, w)
        foot(rA, 1)

        // Arms (both in front view; the near one in side view).
        if !side { stroke([lS, lE, lW], near, w * 0.85) }
        stroke([rS, rE, rW], near, w * 0.85)

        // Hands: a fist or open fingers.
        func handShape(_ wrist: (Double, Double), _ tip: (Double, Double), _ color: Color) {
            if p.spread < 0.5 && !side {
                let c = P(wrist.0, wrist.1)
                let r = s * 0.022
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(color))
            } else if p.spread < 0.99 || !side {
                let base = atan2(tip.0 - wrist.0, -(tip.1 - wrist.1)) * 180 / .pi
                for k in -2...2 {
                    let f = add(wrist, hand * 0.85, base + Double(k) * 14 * p.spread)
                    stroke([wrist, f], color, w * 0.32)
                }
            } else {
                stroke([wrist, tip], color, w * 0.6)
            }
        }
        if side { handShape(lW, lF, far) } else { handShape(lW, lF, near) }
        handShape(rW, rF, near)

        // Head
        let hc = P(headC.0, headC.1)
        let hr = s * headR
        ctx.fill(Path(ellipseIn: CGRect(x: hc.x - hr, y: hc.y - hr, width: hr * 2, height: hr * 2)), with: .color(near))
        if !side && p.palms < 0.5 {
            // Eyes, looking toward the far point when gazing.
            let look = (mirrored ? -1.0 : 1.0) * (0.25 + 0.35 * p.gaze)
            for dx in [-0.35, 0.35] {
                let e = CGPoint(x: hc.x + hr * (dx + look * 0.35), y: hc.y - hr * 0.05)
                let er = hr * 0.13
                ctx.fill(Path(ellipseIn: CGRect(x: e.x - er, y: e.y - er, width: er * 2, height: er * 2)), with: .color(tint))
            }
        }
        if p.palms > 0.01 {
            for dx in [-0.45, 0.45] {
                let c = CGPoint(x: hc.x + hr * dx, y: hc.y - hr * 0.05)
                let r = hr * 0.55
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r * 0.8, width: r * 2, height: r * 1.6)),
                         with: .color(ink.opacity(0.75 * p.palms)))
            }
        }
        if p.gaze > 0.01 {
            // A sight line to something about 20 feet away.
            let from = P(headC.0 + 0.06, headC.1)
            let to = P(0.9, 0.16)
            var line = Path(); line.move(to: from); line.addLine(to: to)
            ctx.stroke(line, with: .color(tint.opacity(0.55 * p.gaze)), style: StrokeStyle(lineWidth: s * 0.006, lineCap: .round, dash: [s * 0.012, s * 0.018]))
            let r = s * (0.018 + 0.006 * breath)
            ctx.fill(Path(ellipseIn: CGRect(x: to.x - r, y: to.y - r, width: r * 2, height: r * 2)), with: .color(tint.opacity(p.gaze)))
        }
    }
}
