import SwiftUI

/// The 24-hour dial: each hour is a wedge whose length is the time used in that hour, stacked by category.
/// A thin outline shows your usual day, so you can see where this one differs.
struct DialStage: View {
    @Environment(UsageStore.self) private var store
    @State private var reveal: Double = 0
    @State private var hoverHour: Int?

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            ZStack {
                OrbitalDial(stats: store.day, highlight: store.selectedApp, usual: store.usualHours, isToday: store.isToday, reveal: reveal, hoverHour: $hoverHour)
                    .frame(width: side, height: side)
                centerReadout(side: side)
                    .allowsHitTesting(false)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .onAppear { animateIn() }
        .onChange(of: store.selectedDay) { animateIn() }
        .onChange(of: store.source) { animateIn() }
    }

    private func animateIn() {
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { reveal = 0 }
        DispatchQueue.main.async {
            withAnimation(.spring(duration: 1.6, bounce: 0.12)) { reveal = 1 }
        }
    }

    @ViewBuilder
    private func centerReadout(side: CGFloat) -> some View {
        let catalog = AppCatalog.shared
        VStack(spacing: 6) {
            if hoverHour == nil, let id = store.selectedApp, let app = store.day.app(id) {
                Text(catalog.name(for: id))
                    .font(.system(size: side * 0.03, weight: .semibold, design: Theme.current.numeralDesign))
                    .foregroundStyle(app.category.color)
                BigDuration(seconds: app.seconds, size: side * 0.085)
                Text("\(Int((app.seconds / max(store.day.total, 1) * 100).rounded()))% of the day · \(app.sessions) session\(app.sessions == 1 ? "" : "s")")
                    .font(.system(size: side * 0.021, weight: .medium, design: Theme.current.numeralDesign))
                    .foregroundStyle(Ink.o(0.55))
                Text("Click it again in the list for the whole day")
                    .font(.system(size: max(10, side * 0.019)))
                    .foregroundStyle(Ink.o(0.45))
            } else if let h = hoverHour {
                Text(Fmt.hour(h) + " – " + Fmt.hour((h + 1) % 24))
                    .font(.system(size: side * 0.024, weight: .semibold, design: Theme.current.numeralDesign))
                    .foregroundStyle(Ink.o(0.6))
                BigDuration(seconds: store.day.hourTotal(h), size: side * 0.085)
                if store.usualHours.count == 24 {
                    Text(store.usualHours[h] >= 60 ? "usually \(Fmt.duration(store.usualHours[h]))" : "usually nothing")
                        .font(.system(size: max(10.5, side * 0.021))).foregroundStyle(Ink.o(0.5))
                }
                let tops = store.day.apps.filter { $0.hourly[h] > 30 }.sorted { $0.hourly[h] > $1.hourly[h] }.prefix(3)
                HStack(spacing: 6) {
                    ForEach(Array(tops), id: \.bundleID) { a in
                        AppIcon(id: a.bundleID, size: side * 0.034)
                    }
                }
                if let first = tops.first {
                    Text(catalog.name(for: first.bundleID))
                        .font(.system(size: side * 0.02, weight: .medium, design: Theme.current.numeralDesign))
                        .foregroundStyle(first.category.color)
                }
            } else {
                Text(store.isToday ? "Screen time today" : "Screen time")
                    .font(.system(size: max(11.5, side * 0.023), weight: .medium))
                    .foregroundStyle(Ink.o(0.5))
                BigDuration(seconds: store.day.total * reveal, size: side * 0.118)
                if store.usualTotal >= 5 * 60 {
                    Text("usually \(Fmt.duration(store.usualTotal))\(store.isToday ? " by now" : "")")
                        .font(.system(size: max(11.5, side * 0.024), weight: .medium)).foregroundStyle(Ink.o(0.65))
                    HStack(spacing: 6) {
                        Capsule().fill(Ink.o(0.75)).frame(width: 14, height: 1.5)
                        Text("your usual day").font(.system(size: max(10, side * 0.019)))
                    }
                    .foregroundStyle(Ink.o(0.45))
                }
            }
        }
        .frame(width: side * 0.4)
        .multilineTextAlignment(.center)
        .animation(.smooth(duration: 0.25), value: hoverHour)
        .animation(.smooth(duration: 0.25), value: store.selectedApp)
    }
}

struct BigDuration: View {
    var seconds: TimeInterval
    var size: CGFloat
    var body: some View {
        let p = Fmt.durationParts(seconds)
        let t = Theme.current
        let design = t.numeralDesign
        let w: Font.Weight = design == .serif ? .regular : .light
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(p.0).font(.system(size: size, weight: w, design: design))
            Text(p.1).font(.system(size: size * 0.36, weight: .regular, design: design)).foregroundStyle(Ink.o(0.5))
            if let m = p.2, let u = p.3 {
                Text(m).font(.system(size: size, weight: w, design: design)).padding(.leading, size * 0.08)
                Text(u).font(.system(size: size * 0.36, weight: .regular, design: design)).foregroundStyle(Ink.o(0.5))
            }
        }
        .monospacedDigit()
        .foregroundStyle(Ink.c)
        .contentTransition(.numericText())
        .lineLimit(1)
        .minimumScaleFactor(0.5)
    }
}

struct OrbitalDial: View, Animatable {
    let stats: DayStats
    let highlight: String?
    let usual: [TimeInterval]
    let isToday: Bool
    var reveal: Double
    @Binding var hoverHour: Int?

    var animatableData: Double {
        get { reveal }
        set { reveal = newValue }
    }

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let base = size * 0.24
            let maxLen = size * 0.19
            ZStack {
                Canvas { ctx, _ in
                    drawGuides(&ctx, center: center, size: size, base: base, maxLen: maxLen)
                    drawWedges(&ctx, center: center, base: base, maxLen: maxLen)
                    drawUsual(&ctx, center: center, base: base, maxLen: maxLen)
                    drawLabels(&ctx, center: center, size: size, base: base, maxLen: maxLen)
                }
                if isToday {
                    NowComet(center: center, radius: base + maxLen + size * 0.018, size: size)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p):
                    let dx = p.x - center.x, dy = p.y - center.y
                    let r = sqrt(dx * dx + dy * dy)
                    guard r > base - size * 0.03, r < base + maxLen + size * 0.05 else { hoverHour = nil; return }
                    var a = atan2(dy, dx) + .pi / 2
                    if a < 0 { a += 2 * .pi }
                    hoverHour = min(23, Int(a / (2 * .pi) * 24))
                case .ended:
                    hoverHour = nil
                }
            }
        }
    }

    private func angle(_ h: Double) -> Double { h / 24 * 2 * .pi - .pi / 2 }

    private func sector(center: CGPoint, r0: CGFloat, r1: CGFloat, a0: Double, a1: Double) -> Path {
        var p = Path()
        p.addArc(center: center, radius: r1, startAngle: .radians(a0), endAngle: .radians(a1), clockwise: false)
        p.addArc(center: center, radius: r0, startAngle: .radians(a1), endAngle: .radians(a0), clockwise: true)
        p.closeSubpath()
        return p
    }

    private func drawGuides(_ ctx: inout GraphicsContext, center: CGPoint, size: CGFloat, base: CGFloat, maxLen: CGFloat) {
        let theme = Theme.current
        // corona: a soft halo ring hugging the dial, like light around an eclipse
        do {
            let r = base + maxLen * 0.5
            ctx.stroke(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)),
                       with: .color(theme.corona.opacity(theme.isLight ? 0.07 : 0.05)), lineWidth: maxLen + 8)
        }
        // empty hour tracks give the dial structure before data arrives
        for h in 0..<24 {
            let a0 = angle(Double(h)) + 0.014, a1 = angle(Double(h + 1)) - 0.014
            ctx.fill(sector(center: center, r0: base + 3, r1: base + maxLen, a0: a0, a1: a1), with: .color(Ink.o(0.05)))
        }
        // inner glow disc
        let disc = Path(ellipseIn: CGRect(x: center.x - base, y: center.y - base, width: base * 2, height: base * 2))
        ctx.fill(disc, with: .radialGradient(Gradient(colors: [Ink.o(0.07), Ink.o(0.015), .clear]),
                                              center: center, startRadius: 0, endRadius: base))
        ctx.stroke(Path(ellipseIn: CGRect(x: center.x - base, y: center.y - base, width: base * 2, height: base * 2)),
                   with: .color(Ink.o(0.14)), lineWidth: 1)
        let outer = base + maxLen
        ctx.stroke(Path(ellipseIn: CGRect(x: center.x - outer, y: center.y - outer, width: outer * 2, height: outer * 2)),
                   with: .color(Ink.o(0.07)), style: StrokeStyle(lineWidth: 1, dash: [1, 5]))
        // ticks
        for h in 0..<24 {
            let a = angle(Double(h))
            let major = h % 6 == 0
            let r0 = base - (major ? 10 : 6), r1 = base - 2
            var p = Path()
            p.move(to: CGPoint(x: center.x + cos(a) * r0, y: center.y + sin(a) * r0))
            p.addLine(to: CGPoint(x: center.x + cos(a) * r1, y: center.y + sin(a) * r1))
            ctx.stroke(p, with: .color(Ink.o(major ? 0.45 : 0.18)), lineWidth: major ? 1.5 : 1)
        }
        // hover highlight
        if let h = hoverHour {
            let gap = 0.008
            let path = sector(center: center, r0: base + 1, r1: base + maxLen + 6, a0: angle(Double(h)) + gap, a1: angle(Double(h + 1)) - gap)
            ctx.fill(path, with: .color(Ink.o(0.07)))
        }
    }

    private func drawWedges(_ ctx: inout GraphicsContext, center: CGPoint, base: CGFloat, maxLen: CGFloat) {
        let gap = 0.014
        let selected = stats.app(highlight)
        for h in 0..<24 {
            // staggered reveal sweeping clockwise from midnight
            let local = max(0, min(1, reveal * 1.6 - Double(h) / 24 * 0.6))
            guard local > 0 else { continue }
            let a0 = angle(Double(h)) + gap, a1 = angle(Double(h + 1)) - gap
            var r = base + 3
            let dimOthers = selected != nil
            let hovered = hoverHour == h
            for cat in Category.allCases {
                let secs = stats.hourly[h][cat] ?? 0
                guard secs > 0 else { continue }
                let len = maxLen * CGFloat(min(secs, 3600) / 3600) * CGFloat(local)
                let path = sector(center: center, r0: r, r1: r + len, a0: a0, a1: a1)
                let c = cat.color
                let alpha = dimOthers ? 0.18 : 1.0
                ctx.fill(path, with: .radialGradient(Gradient(colors: [c.opacity((hovered ? 0.95 : 0.8) * alpha), c.opacity(alpha)]),
                                                     center: center, startRadius: r, endRadius: r + max(len, 1)))
                // a hairline in the background color keeps stacked segments crisp
                if len > 2 { ctx.stroke(path, with: .color(Theme.current.base.opacity(0.9)), lineWidth: 1) }
                r += len
            }
            if let app = selected, app.hourly[h] > 0 {
                let len = maxLen * CGFloat(min(app.hourly[h], 3600) / 3600) * CGFloat(local)
                let path = sector(center: center, r0: base + 3, r1: base + 3 + len, a0: a0, a1: a1)
                let c = app.category.color
                ctx.fill(path, with: .color(c))
                ctx.stroke(path, with: .color(Ink.o(0.9)), lineWidth: 1)
            }
        }
    }

    /// The usual height of each hour: a line across the wedge, with a faint fill where this day hasn't reached it.
    private func drawUsual(_ ctx: inout GraphicsContext, center: CGPoint, base: CGFloat, maxLen: CGFloat) {
        guard usual.count == 24 else { return }
        for h in 0..<24 where usual[h] >= 60 {
            let a0 = angle(Double(h)) + 0.014, a1 = angle(Double(h + 1)) - 0.014
            let r = base + 3 + maxLen * CGFloat(min(usual[h], 3600) / 3600)
            let used = base + 3 + maxLen * CGFloat(min(stats.hourTotal(h), 3600) / 3600)
            if r > used {
                ctx.fill(sector(center: center, r0: used, r1: r, a0: a0, a1: a1), with: .color(Ink.o(0.07 * reveal)))
            }
            var line = Path()
            line.addArc(center: center, radius: r, startAngle: .radians(a0), endAngle: .radians(a1), clockwise: false)
            ctx.stroke(line, with: .color(Ink.o(0.75).opacity(reveal)), lineWidth: 1.5)
        }
    }

    private func drawLabels(_ ctx: inout GraphicsContext, center: CGPoint, size: CGFloat, base: CGFloat, maxLen: CGFloat) {
        let rLabel = base + maxLen + size * 0.042
        for h in stride(from: 0, to: 24, by: 3) {
            let a = angle(Double(h))
            let pt = CGPoint(x: center.x + cos(a) * rLabel, y: center.y + sin(a) * rLabel)
            let label: String
            switch h {
            case 0: label = "Midnight"
            case 12: label = "Noon"
            default: label = Fmt.shortHour(h)
            }
            let isHover = hoverHour.map { $0 / 3 == h / 3 } ?? false
            let text = Text(label)
                .font(.system(size: max(9, size * 0.018), weight: .semibold, design: Theme.current.numeralDesign))
                .foregroundColor(Ink.o(isHover ? 1 : 0.5))
            ctx.draw(text, at: pt, anchor: .center)
        }
    }
}

/// Marks the current time on today's dial: a dot, with a comet's tail against a night sky.
struct NowComet: View {
    var center: CGPoint
    var radius: CGFloat
    var size: CGFloat

    var body: some View {
        TimelineView(.everyMinute) { tl in
            Canvas { ctx, _ in
                let cal = Calendar.current
                let comps = cal.dateComponents([.hour, .minute, .second], from: max(tl.date, UsageStore.shared.clock))
                let hours = Double(comps.hour ?? 0) + Double(comps.minute ?? 0) / 60 + Double(comps.second ?? 0) / 3600
                let a = hours / 24 * 2 * .pi - .pi / 2
                let sky = Theme.current.stars
                // tail, only against a night sky
                let steps = sky ? 26 : 0
                for i in 0..<steps {
                    let k = Double(i) / Double(steps)
                    let aa = a - (1 - k) * 0.42
                    let p = CGPoint(x: center.x + cos(aa) * radius, y: center.y + sin(aa) * radius)
                    let r = 0.6 + k * 2.4
                    ctx.opacity = k * k * 0.8
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(Ink.c))
                }
                let head = CGPoint(x: center.x + cos(a) * radius, y: center.y + sin(a) * radius)
                ctx.opacity = sky ? 0.35 : 0
                let g = 12.0
                ctx.fill(Path(ellipseIn: CGRect(x: head.x - g, y: head.y - g, width: g * 2, height: g * 2)),
                         with: .radialGradient(Gradient(colors: [Ink.c, .clear]), center: head, startRadius: 0, endRadius: g))
                ctx.opacity = 1
                ctx.fill(Path(ellipseIn: CGRect(x: head.x - 3.5, y: head.y - 3.5, width: 7, height: 7)), with: .color(Ink.c))
            }
        }
        .allowsHitTesting(false)
    }
}

struct AppIcon: View {
    var id: String
    var size: CGFloat

    var body: some View {
        let catalog = AppCatalog.shared
        if let img = catalog.icon(for: id) {
            Image(nsImage: img)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
        } else {
            let cat = catalog.category(for: id)
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                    .fill(LinearGradient(colors: [cat.color.opacity(0.9), cat.color.opacity(0.45)], startPoint: .topLeading, endPoint: .bottomTrailing))
                Text(String(catalog.name(for: id).prefix(1)))
                    .font(.system(size: size * 0.5, weight: .bold, design: Theme.current.numeralDesign))
                    .foregroundStyle(Ink.c)
            }
            .frame(width: size * 0.84, height: size * 0.84)
            .frame(width: size, height: size)
        }
    }
}
