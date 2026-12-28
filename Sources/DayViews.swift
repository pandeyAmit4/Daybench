import SwiftUI

// MARK: - Focus figures

/// One figure with a line that says what it means.
struct Figure: Identifiable {
    var symbol: String
    var title: String
    var value: String
    var note: String? = nil
    var tint: Color
    /// 0 to 1, when the figure has a goal.
    var progress: Double? = nil
    var id: String { title }
}

/// The focus score with the figures behind it: a tall column beside the dial, or a wide strip in a smaller window.
struct FocusFigures: View {
    @Environment(\.narrowLayout) private var narrow
    var title = "Focus"
    var score: Double
    var figures: [Figure]
    var wide = false

    private var label: (String, String) {
        switch score {
        case 80...: ("Deep focus", "Long, steady stretches of real work.")
        case 62..<80: ("Steady", "Mostly on track, with a few detours.")
        case 42..<62: ("Drifting", "Work and distraction in equal measure.")
        case 1..<42: ("Scattered", "Attention spread thin across apps.")
        default: ("Still", "Nothing recorded yet.")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            CardHeader(title: title, symbol: "scope")
            if wide {
                let layout = narrow ? AnyLayout(VStackLayout(alignment: .leading, spacing: 20)) : AnyLayout(HStackLayout(alignment: .center, spacing: 30))
                layout {
                    HStack(spacing: 22) {
                        FocusRing(score: score, size: 104)
                        words.frame(width: 170, alignment: .leading)
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 18, alignment: .topLeading), count: narrow ? 2 : max(figures.count, 1)), alignment: .leading, spacing: 18) {
                        ForEach(figures) { tile($0) }
                    }
                }
            } else {
                FocusRing(score: score, size: 132).frame(maxWidth: .infinity)
                words
                Divider().overlay(Ink.o(0.08))
                VStack(alignment: .leading, spacing: 20) { ForEach(figures) { row($0) } }
                Spacer(minLength: 0)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .glassCard()
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label.0).font(.system(size: 19, weight: .semibold, design: Theme.current.numeralDesign)).foregroundStyle(Ink.c)
            Text(label.1).font(.system(size: 12)).foregroundStyle(Ink.o(0.55)).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func tile(_ f: Figure) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Image(systemName: f.symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(f.tint)
                Text(f.title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Ink.o(0.75))
            }
            Text(f.value).font(.system(size: 24, weight: .medium, design: Theme.current.numeralDesign)).monospacedDigit()
                .foregroundStyle(Ink.c).lineLimit(1).minimumScaleFactor(0.7)
            if let note = f.note { Text(note).font(.system(size: 11)).foregroundStyle(Ink.o(0.5)).fixedSize(horizontal: false, vertical: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func row(_ f: Figure) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: f.symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(f.tint).frame(width: 16)
                VStack(alignment: .leading, spacing: 1) {
                    Text(f.title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Ink.o(0.8))
                    if let note = f.note { Text(note).font(.system(size: 10.5)).foregroundStyle(Ink.o(0.5)) }
                }
                Spacer(minLength: 6)
                Text(f.value).font(.system(size: 16, weight: .semibold, design: Theme.current.numeralDesign)).monospacedDigit()
                    .foregroundStyle(Ink.c).lineLimit(1)
            }
            if let p = f.progress {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Ink.o(0.08))
                        Capsule().fill(f.tint).frame(width: max(4, g.size.width * min(1, p)))
                    }
                }
                .frame(height: 4).padding(.leading, 24)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - The day as a timeline

/// The day in stretches: what you were doing, in which app, for how long. Exact sessions run underneath.
struct DayTimeline: View {
    @Environment(UsageStore.self) private var store
    @State private var hover: Date?

    var body: some View {
        let day = store.day, blocks = store.blocks
        let (lo, hi) = range(day, blocks)
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: store.isToday ? "Your day so far" : "The day", symbol: "calendar.day.timeline.left", trailing: readout(day, blocks))
            GeometryReader { geo in
                let w = geo.size.width
                let x = { (d: Date) -> CGFloat in w * CGFloat((d.timeIntervalSince(day.day) / 3600 - lo) / (hi - lo)) }
                ZStack(alignment: .topLeading) {
                    grid(lo, hi)
                    ForEach(blocks) { b in
                        block(b, width: max(3, x(b.end) - x(b.start) - 2)).offset(x: x(b.start) + 1)
                    }
                    sessions(day, x)
                    if store.isToday {
                        Rectangle().fill(Theme.current.accent).frame(width: 1.5, height: 82).offset(x: min(w - 1.5, x(store.clock)))
                    }
                    if let hover {
                        Rectangle().fill(Ink.o(0.6)).frame(width: 1, height: 82).offset(x: x(hover)).allowsHitTesting(false)
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    guard case .active(let p) = phase else { hover = nil; return }
                    hover = day.day.addingTimeInterval((lo + Double(max(0, min(w, p.x)) / max(w, 1)) * (hi - lo)) * 3600)
                }
            }
            .frame(height: 102)
        }
        .glassCard()
    }

    /// Only the hours you used, at least six of them, so a normal day fills the card.
    private func range(_ day: DayStats, _ blocks: [DayBlock]) -> (Double, Double) {
        func hour(_ d: Date) -> Double { d.timeIntervalSince(day.day) / 3600 }
        guard let a = blocks.first, let b = blocks.last else { return (8, 20) }
        var lo = hour(a.start).rounded(.down)
        var hi = max(hour(b.end), store.isToday ? hour(store.clock) : 0).rounded(.up)
        if hi - lo < 6 { hi = min(24, lo + 6); lo = min(lo, hi - 6) }
        return (lo, max(hi, lo + 1))
    }

    private func readout(_ day: DayStats, _ blocks: [DayBlock]) -> String? {
        let catalog = AppCatalog.shared
        if let t = hover {
            if let s = day.sessions.first(where: { $0.start <= t && $0.end >= t }) {
                return "\(Fmt.time(t)) · \(catalog.name(for: s.bundleID)) · \(Fmt.duration(s.duration))"
            }
            if let b = blocks.first(where: { $0.start <= t && $0.end >= t }) {
                return "\(Fmt.time(b.start)) – \(Fmt.time(b.end)) · \(b.category.title) · \(Fmt.duration(b.seconds))"
            }
            return "\(Fmt.time(t)) · away"
        }
        guard let a = blocks.first, let b = blocks.last else { return nil }
        return "\(Fmt.time(a.start)) – \(store.isToday ? "now" : Fmt.time(b.end))"
    }

    private func grid(_ lo: Double, _ hi: Double) -> some View {
        Canvas { ctx, size in
            let step = hi - lo > 14 ? 2 : 1
            for h in stride(from: Int(lo), through: Int(hi), by: step) {
                let x = size.width * CGFloat((Double(h) - lo) / (hi - lo))
                ctx.stroke(Path { $0.move(to: CGPoint(x: x, y: 0)); $0.addLine(to: CGPoint(x: x, y: 82)) }, with: .color(Ink.o(0.07)), lineWidth: 1)
                guard Double(h) < hi else { continue }
                ctx.draw(Text(Fmt.shortHour(h % 24)).font(.system(size: 10, weight: .medium, design: Theme.current.numeralDesign)).foregroundColor(Ink.o(0.45)),
                         at: CGPoint(x: x + 2, y: 95), anchor: .leading)
            }
        }
        .allowsHitTesting(false)
    }

    private func sessions(_ day: DayStats, _ x: @escaping (Date) -> CGFloat) -> some View {
        let kind = Dictionary(day.apps.map { ($0.bundleID, $0.category) }, uniquingKeysWith: { a, _ in a })
        let selected = store.selectedApp
        return Canvas { ctx, _ in
            for s in day.sessions {
                let a = x(s.start)
                let c = (kind[s.bundleID] ?? .other).color
                ctx.fill(Path(CGRect(x: a, y: 74, width: max(1, x(s.end) - a), height: 8)),
                         with: .color(c.opacity(selected != nil && selected != s.bundleID ? 0.15 : 1)))
            }
        }
        .allowsHitTesting(false)
    }

    private func block(_ b: DayBlock, width: CGFloat) -> some View {
        let dim = store.selectedApp.map { !b.apps.contains($0) } ?? false
        return BlockShape(block: b, vertical: false)
            .overlay(alignment: .leading) {
                if width >= 30, let app = b.apps.first {
                    HStack(spacing: 8) {
                        AppIcon(id: app, size: 22)
                        if width >= 104 {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(AppCatalog.shared.name(for: app)).font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.c)
                                Text("\(b.category.title) · \(Fmt.duration(b.seconds))").font(.system(size: 10.5)).foregroundStyle(Ink.o(0.65)).monospacedDigit()
                            }
                            .lineLimit(1)
                        }
                    }
                    .padding(.leading, width >= 104 ? 10 : max(3, (width - 22) / 2 + 1))
                }
            }
            .frame(width: width, height: 66)
            .clipped()
            .opacity(dim ? 0.3 : 1)
    }
}

/// A tinted block with a solid edge, like an event in a calendar.
struct BlockShape: View {
    var block: DayBlock
    var vertical: Bool

    var body: some View {
        let c = block.category.color
        RoundedRectangle(cornerRadius: vertical ? 5 : 8, style: .continuous)
            .fill(c.opacity(Theme.current.isLight ? 0.28 : 0.34))
            .overlay(alignment: .leading) { Rectangle().fill(c).frame(width: 3) }
            .clipShape(RoundedRectangle(cornerRadius: vertical ? 5 : 8, style: .continuous))
    }
}

// MARK: - The week as a calendar

/// Seven days side by side, with each stretch of work at the time it happened.
struct WeekCalendar: View {
    @Environment(UsageStore.self) private var store
    @State private var hover: DayBlock?
    @State private var hoverDay: Date?

    private let axis: CGFloat = 34, top: CGFloat = 62

    var body: some View {
        let days = store.week, blocks = store.weekBlocks
        let most = max(days.map(\.total).max() ?? 1, 1)
        let hours = positions(days, blocks)
        let (lo, hi) = range(days, blocks)
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "Your week", symbol: "calendar", trailing: hover.map(readout) ?? "Click a day to open it")
            GeometryReader { geo in
                let col = (geo.size.width - axis) / CGFloat(max(days.count, 1))
                let unit = (geo.size.height - top - 8) / CGFloat(max(1, hours[hi] - hours[lo]))
                // Hours since midnight to a height in the column.
                let y = { (t: Double) -> CGFloat in
                    let t = min(Double(hi), max(Double(lo), t)), h = min(23, Int(t))
                    // In steps: as one expression it took GitHub's Mac too long to compile.
                    let part: Double = (hours[h + 1] - hours[h]) * (t - Double(h))
                    let passed: Double = hours[h] + part - hours[lo]
                    return top + CGFloat(passed) * unit
                }
                ZStack(alignment: .topLeading) {
                    Canvas { ctx, size in
                        var last = -CGFloat.infinity
                        for h in lo...hi {
                            let at = y(Double(h))
                            // Inside squeezed hours, and where labels would touch, there's no line.
                            let squeezed = h > lo && h < hi && hours[h] - hours[h - 1] < 1 && hours[h + 1] - hours[h] < 1
                            guard !squeezed, at - last >= 17 else { continue }
                            last = at
                            ctx.stroke(Path { $0.move(to: CGPoint(x: axis, y: at)); $0.addLine(to: CGPoint(x: size.width, y: at)) }, with: .color(Ink.o(0.07)), lineWidth: 1)
                            ctx.draw(Text(Fmt.shortHour(h % 24)).font(.system(size: 10, weight: .medium, design: Theme.current.numeralDesign)).foregroundColor(Ink.o(0.45)),
                                     at: CGPoint(x: 0, y: at), anchor: .leading)
                        }
                    }
                    ForEach(Array(days.enumerated()), id: \.element.day) { i, d in
                        column(d, blocks.indices.contains(i) ? blocks[i] : [], most: most, lo: lo, hi: hi, y: y, width: col)
                            .offset(x: axis + CGFloat(i) * col)
                    }
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .glassCard()
    }

    /// The hours that any block touches.
    private func used(_ days: [DayStats], _ blocks: [[DayBlock]]) -> [Bool] {
        var u = Array(repeating: false, count: 24)
        for (d, bs) in zip(days, blocks) {
            for b in bs {
                let a = Int(b.start.timeIntervalSince(d.day) / 3600), z = Int((b.end.timeIntervalSince(d.day) / 3600).rounded(.up))
                for h in max(0, a)..<max(a + 1, min(24, z)) where h < 24 { u[h] = true }
            }
        }
        return u
    }

    private func positions(_ days: [DayStats], _ blocks: [[DayBlock]]) -> [Double] { DayStory.hourPositions(used: used(days, blocks)) }

    /// From the first to the last hour used on any day, and at least eight hours.
    private func range(_ days: [DayStats], _ blocks: [[DayBlock]]) -> (Int, Int) {
        let used = used(days, blocks).enumerated().filter(\.element).map(\.offset)
        guard let a = used.first, let b = used.last else { return (9, 18) }
        let hi = min(24, max(b + 1, a + 8))
        return (min(a, hi - 8), hi)
    }

    private func readout(_ b: DayBlock) -> String {
        let names = b.apps.map { AppCatalog.shared.name(for: $0) }.joined(separator: ", ")
        return "\(b.start.formatted(.dateTime.weekday(.abbreviated))) \(Fmt.time(b.start)) – \(Fmt.time(b.end)) · \(b.category.title) · \(names) · \(Fmt.duration(b.seconds))"
    }

    private func column(_ d: DayStats, _ blocks: [DayBlock], most: TimeInterval, lo: Int, hi: Int, y: @escaping (Double) -> CGFloat, width: CGFloat) -> some View {
        let small = width < 74
        let today = Calendar.current.isDateInToday(d.day)
        let open = { withAnimation(.smooth) { store.selectedDay = d.day; store.mode = .day } }
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Ink.o(hoverDay == d.day ? 0.07 : (today ? 0.045 : 0)))
                .padding(.horizontal, 2)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(d.day.formatted(.dateTime.weekday(.abbreviated))).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Ink.o(today ? 1 : 0.6)).fixedSize()
                    if !small { Text(d.day.formatted(.dateTime.day())).font(.system(size: 11.5)).foregroundStyle(Ink.o(0.45)) }
                }
                Text(d.total <= 0 ? "–" : (small && d.total >= 3600 ? "\(Int((d.total / 3600).rounded()))h" : Fmt.duration(d.total))).font(.system(size: 15, weight: .semibold, design: Theme.current.numeralDesign)).monospacedDigit()
                    .foregroundStyle(Ink.o(d.total > 0 ? 1 : 0.35)).lineLimit(1).minimumScaleFactor(0.7)
                Capsule().fill(Ink.o(0.08)).frame(height: 3)
                    .overlay(alignment: .leading) {
                        Capsule().fill(Theme.current.accent).frame(width: d.total > 0 ? max(3, (width - 16) * CGFloat(d.total / most)) : 0)
                    }
            }
            .padding(.horizontal, 8).padding(.top, 6)
            ForEach(blocks) { b in
                let a = y(b.start.timeIntervalSince(d.day) / 3600), z = y(b.end.timeIntervalSince(d.day) / 3600)
                block(b, width: width - 8, height: max(3, z - a - 1.5)).offset(x: 4, y: a)
            }
            if today {
                let now = store.clock.timeIntervalSince(d.day) / 3600
                if now >= Double(lo), now <= Double(hi) {
                    Rectangle().fill(Theme.current.accent).frame(width: width - 4, height: 1.5).offset(x: 2, y: y(now))
                }
            }
        }
        // The hit area comes before the caller's offset: added after it, it would stay in the first column.
        .frame(width: width)
        .contentShape(Rectangle())
        .onHover { hoverDay = $0 ? d.day : (hoverDay == d.day ? nil : hoverDay) }
        .onTapGesture(perform: open)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(d.day.formatted(.dateTime.weekday(.wide).month(.wide).day())), \(Fmt.duration(d.total))")
        .accessibilityHint("Opens this day")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, open)
    }

    private func block(_ b: DayBlock, width: CGFloat, height: CGFloat) -> some View {
        BlockShape(block: b, vertical: true)
            .overlay(alignment: .topLeading) {
                if height >= 17, let app = b.apps.first {
                    HStack(alignment: .top, spacing: 5) {
                        AppIcon(id: app, size: 15)
                        if width >= 74 {
                            VStack(alignment: .leading, spacing: 0) {
                                let name = AppCatalog.shared.name(for: app)
                                let lines = DayStory.titleLines(name, width: width - 30, height: height)
                                ViewThatFits(in: .horizontal) {
                                    Text(name)
                                    if lines == 1 { Text(DayStory.shortName(name)) }
                                }
                                .font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Ink.c).lineLimit(lines)
                                if height >= 34 {
                                    // The block's color already says the category, so the time is what stays.
                                    ViewThatFits(in: .horizontal) {
                                        Text("\(b.category.title) · \(Fmt.duration(b.seconds))")
                                        Text(Fmt.duration(b.seconds))
                                    }
                                    .font(.system(size: 10)).foregroundStyle(Ink.o(0.65)).monospacedDigit().lineLimit(1)
                                }
                            }
                            .padding(.trailing, 3)
                        }
                    }
                    .padding(.leading, 7).padding(.top, height < 24 ? max(0, (height - 15) / 2) : 4)
                }
            }
            .frame(width: width, height: height)
            .clipped()
            .overlay(hover == b ? RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(b.category.color, lineWidth: 1.5) : nil)
            .onHover { hover = $0 ? b : (hover == b ? nil : hover) }
    }
}

// MARK: - Against the week before

struct WeekChangesCard: View {
    @Environment(UsageStore.self) private var store

    var body: some View {
        let changes = store.weekBefore.isEmpty ? [] : DayStory.changes(store.weekApps, DayStory.total(store.weekBefore))
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "What changed", symbol: "arrow.up.arrow.down", trailing: "against the week before")
            if changes.isEmpty {
                Text(store.weekBefore.isEmpty ? "There are no records for the whole week before this one yet." : "Nothing moved by more than ten minutes.")
                    .font(.system(size: 12)).foregroundStyle(Ink.o(0.55)).fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 10) {
                ForEach(changes, id: \.id) { c in
                    HStack(spacing: 10) {
                        AppIcon(id: c.id, size: 22)
                        Text(AppCatalog.shared.name(for: c.id)).font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.o(0.85)).lineLimit(1)
                        Spacer(minLength: 6)
                        Image(systemName: c.delta > 0 ? "arrow.up" : "arrow.down").font(.system(size: 9.5, weight: .bold)).foregroundStyle(Ink.o(0.5))
                        Text(Fmt.duration(abs(c.delta))).font(.system(size: 13, weight: .semibold, design: Theme.current.numeralDesign)).monospacedDigit().foregroundStyle(Ink.c)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(AppCatalog.shared.name(for: c.id)), \(Fmt.duration(abs(c.delta))) \(c.delta > 0 ? "more" : "less")")
                }
            }
        }
        .glassCard()
    }
}
