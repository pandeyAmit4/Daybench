import SwiftUI
import AppKit

/// Everything that names the app lives here, so a rename touches one file plus the copy.
enum Brand {
    static let name = "Daybench"
    static let bundleID = "app.daybench.mac"
    static let tagline = "The everyday workbench for your Mac."
    static let promise = "See your day. Fix the small stuff."

    /// ~/Library/Application Support/Daybench
    static var supportDir: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    // MARK: Moving in from Orbit

    /// The app was called Orbit before it became Daybench. On first launch, bring the old settings,
    /// live-tracking history and clipboard history across once. Must run before any store reads defaults.
    static let legacyBundleID = "app.orbit.screentime"
    private static let migratedKey = "brand.migratedFromOrbit"

    /// Touch this before reading settings or files. Runs the move from Orbit once per launch.
    static let ready: Void = moveInFromOrbit()

    private static func moveInFromOrbit() {
        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: migratedKey) {
            defaults.set(true, forKey: migratedKey)
            if let old = defaults.persistentDomain(forName: legacyBundleID) {
                for (key, value) in old where defaults.object(forKey: key) == nil
                    && !key.hasPrefix("NS") && !key.hasPrefix("Apple") && !key.hasPrefix("com.apple") {
                    defaults.set(value, forKey: key)
                }
                // Notification style "orbit" was renamed to "inApp".
                if defaults.string(forKey: "nudgeStyle") == "orbit" { defaults.set(NudgeStyle.inApp.rawValue, forKey: "nudgeStyle") }
            }
        }
        // Files move whenever any are left behind, so an interrupted move finishes next launch.
        let fm = FileManager.default
        let oldDir = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Orbit", isDirectory: true)
        guard fm.fileExists(atPath: oldDir.path) else { return }
        merge(oldDir, into: supportDir, skipping: ["Signing"])
    }

    /// Moves everything in `from` into `to`. Days of live tracking that exist in both are combined.
    private static func merge(_ from: URL, into to: URL, skipping: Set<String> = []) {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(atPath: from.path) else { return }
        for item in items where !skipping.contains(item) && !item.hasPrefix(".") {
            let src = from.appendingPathComponent(item), dst = to.appendingPathComponent(item)
            var isDir: ObjCBool = false
            if !fm.fileExists(atPath: dst.path) {
                try? fm.moveItem(at: src, to: dst)
            } else if fm.fileExists(atPath: src.path, isDirectory: &isDir), isDir.boolValue {
                merge(src, into: dst)
                try? fm.removeItem(at: src)   // only removes it once it's empty
            } else if to.lastPathComponent == "Live", item.hasSuffix(".json"),
                      let a = try? JSONDecoder().decode([LiveTracker.Session].self, from: Data(contentsOf: src)),
                      let b = try? JSONDecoder().decode([LiveTracker.Session].self, from: Data(contentsOf: dst)),
                      let data = try? JSONEncoder().encode((a + b).sorted { $0.s < $1.s }) {
                if (try? data.write(to: dst, options: .atomic)) != nil { try? fm.removeItem(at: src) }
            }
        }
    }
}

// MARK: - Mark

/// The Daybench mark: a sun rising over a bench, its rays colored like the stretches of a day.
/// Rays breathe gently while the app is in front and hold still otherwise.
struct DaybenchMark: View {
    var animated = true

    static let rays: [(Color, Double)] = [
        (Color(red: 1.00, green: 0.74, blue: 0.40), 0.55), (Color(red: 1.00, green: 0.55, blue: 0.45), 0.85),
        (Color(red: 1.00, green: 0.45, blue: 0.80), 0.75), (Color(red: 0.62, green: 0.50, blue: 1.00), 1.00),
        (Color(red: 0.40, green: 0.58, blue: 1.00), 0.80), (Color(red: 0.31, green: 0.84, blue: 1.00), 0.90),
        (Color(red: 0.30, green: 0.92, blue: 0.66), 0.60)]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 12.0, paused: !animated || !Motion.shared.active || Motion.shared.paused)) { tl in
            let time = animated ? tl.date.timeIntervalSinceReferenceDate : 0
            Canvas { ctx, size in
                Self.draw(in: &ctx, size: size, time: time, bench: Theme.current.isLight ? Ink.c : .white)
            }
        }
        .shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
    }

    static func draw(in ctx: inout GraphicsContext, size: CGSize, time: Double, bench: Color) {
        let s = min(size.width, size.height)
        let o = CGPoint(x: (size.width - s) / 2, y: (size.height - s) / 2)
        func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: o.x + x * s, y: o.y + y * s) }
        let cx = 0.5, cy = 0.66

        for (i, ray) in rays.enumerated() {
            let a = Double.pi * (1 - (Double(i) + 0.5) / Double(rays.count))
            let breathe = time == 0 ? 1 : 0.86 + 0.14 * sin(time * 1.3 + Double(i) * 0.9)
            let r0 = 0.235, r1 = r0 + 0.205 * ray.1 * breathe
            var path = Path()
            path.move(to: p(cx + cos(a) * r0, cy - sin(a) * r0))
            path.addLine(to: p(cx + cos(a) * r1, cy - sin(a) * r1))
            ctx.stroke(path, with: .color(ray.0), style: StrokeStyle(lineWidth: 0.085 * s, lineCap: .round))
        }

        let r = 0.165 * s, c = p(cx, cy)
        var sun = Path()
        sun.addArc(center: c, radius: r, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
        sun.closeSubpath()
        ctx.fill(sun, with: .linearGradient(Gradient(colors: [Color(red: 1, green: 0.95, blue: 0.82), Color(red: 1, green: 0.62, blue: 0.42)]),
                                            startPoint: CGPoint(x: c.x, y: c.y - r), endPoint: c))

        var seat = Path(); seat.move(to: p(0.10, 0.705)); seat.addLine(to: p(0.90, 0.705))
        ctx.stroke(seat, with: .color(bench), style: StrokeStyle(lineWidth: 0.095 * s, lineCap: .round))
        var legs = Path()
        legs.move(to: p(0.25, 0.73)); legs.addLine(to: p(0.25, 0.87))
        legs.move(to: p(0.75, 0.73)); legs.addLine(to: p(0.75, 0.87))
        ctx.stroke(legs, with: .color(bench), style: StrokeStyle(lineWidth: 0.075 * s, lineCap: .round))
    }
}

/// Wordmark: the mark plus the name, used in the sidebar.
struct DaybenchWordmark: View {
    var body: some View {
        let t = Theme.current
        HStack(spacing: 9) {
            DaybenchMark().frame(width: 26, height: 26)
            Text(Brand.name)
                .font(.system(size: 19, weight: .semibold, design: t.numeralDesign))
                .tracking(-0.2)
                .foregroundStyle(Ink.c)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Brand.name)
    }
}
