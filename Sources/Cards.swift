import SwiftUI

// MARK: - Shared chrome

struct CardHeader: View {
    var title: String
    var symbol: String
    var trailing: String? = nil
    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
            Text(title.uppercased()).font(.system(size: 11, weight: .semibold)).tracking(1.8)
            Spacer()
            if let trailing {
                Text(trailing).font(.system(size: 11, weight: .medium, design: Theme.current.numeralDesign)).foregroundStyle(Ink.o(0.45))
            }
        }
        .foregroundStyle(Ink.o(0.55))
    }
}

// MARK: - Focus

struct FocusCard: View {
    @Environment(UsageStore.self) private var store
    var stats: DayStats
    var title = "Focus"

    var label: (String, String) {
        switch stats.focusScore {
        case 80...: ("Deep focus", "Long, steady stretches of real work.")
        case 62..<80: ("Steady", "Mostly on track with a few detours.")
        case 42..<62: ("Drifting", "Work and distraction in equal measure.")
        case 1..<42: ("Scattered", "Attention spread thin across apps.")
        default: ("Still", "Nothing recorded yet.")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            CardHeader(title: title, symbol: "scope")
            HStack(spacing: 16) {
                FocusRing(score: stats.focusScore)
                    .frame(width: 96, height: 96)
                VStack(alignment: .leading, spacing: 4) {
                    Text(label.0)
                        .font(.system(size: 21, weight: .semibold, design: Theme.current.numeralDesign))
                        .foregroundStyle(Ink.c)
                    Text(label.1)
                        .font(.system(size: 12))
                        .foregroundStyle(Ink.o(0.55))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                StatTile(symbol: "bolt.fill", title: "Deep work", value: Fmt.duration(stats.deepTime), tint: Category.develop.color)
                StatTile(symbol: "timer", title: "Longest run", value: stats.longestFocus > 0 ? Fmt.duration(stats.longestFocus) : "–", tint: Category.work.color)
                if let s = stats.switches {
                    StatTile(symbol: "arrow.triangle.swap", title: "Switches", value: "\(s)", tint: Category.social.color)
                } else if let n = stats.notifications {
                    StatTile(symbol: "bell.badge", title: "Notifications", value: "\(n)", tint: Category.social.color)
                } else {
                    StatTile(symbol: "square.stack.3d.up", title: "Apps used", value: "\(stats.apps.count)", tint: Category.social.color)
                }
                StatTile(symbol: "sunrise", title: "First active", value: stats.firstUse.map(Fmt.time) ?? "–", tint: Category.ai.color)
            }
        }
        .glassCard()
    }
}

struct FocusRing: View {
    var score: Double
    @State private var shown: Double = 0

    var body: some View {
        ZStack {
            Circle().stroke(Ink.o(0.08), lineWidth: 10)
            Circle()
                .trim(from: 0, to: shown / 100)
                .stroke(AngularGradient(colors: [Category.play.color, Category.ai.color, Category.connect.color, Category.develop.color, Category.work.color, Category.play.color],
                                        center: .center, startAngle: .degrees(-90), endAngle: .degrees(270)),
                        style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: -2) {
                Text("\(Int(shown.rounded()))")
                    .font(.system(size: 34, weight: .regular, design: Theme.current.numeralDesign))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text("SCORE").font(.system(size: 9, weight: .bold)).tracking(1.5).foregroundStyle(Ink.o(0.45))
            }
            .foregroundStyle(Ink.c)
        }
        .onAppear { withAnimation(.spring(duration: 1.4)) { shown = score } }
        .onChange(of: score) { withAnimation(.spring(duration: 1.0)) { shown = score } }
    }
}

struct StatTile: View {
    var symbol: String
    var title: String
    var value: String
    var tint: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 10, weight: .bold)).foregroundStyle(tint)
                Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.o(0.55))
            }
            Text(value)
                .font(.system(size: 19, weight: .medium, design: Theme.current.numeralDesign))
                .monospacedDigit()
                .foregroundStyle(Ink.c)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Ink.o(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Ink.o(0.06)))
    }
}

// MARK: - Spectrum (categories)

struct SpectrumCard: View {
    var stats: DayStats
    var title = "Spectrum"

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: title, symbol: "rainbow")
            GeometryReader { geo in
                HStack(spacing: 3) {
                    ForEach(stats.categories, id: \.0) { cat, secs in
                        Capsule()
                            .fill(cat.color)
                            .frame(width: max(4, (geo.size.width - CGFloat(stats.categories.count) * 3) * CGFloat(secs / max(stats.total, 1))))
                    }
                }
            }
            .frame(height: 12)
            VStack(spacing: 8) {
                ForEach(stats.categories.prefix(5), id: \.0) { cat, secs in
                    HStack(spacing: 10) {
                        Image(systemName: cat.symbol)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(cat.color)
                            .frame(width: 22, height: 22)
                            .background(Circle().fill(cat.color.opacity(0.14)))
                        Text(cat.title).font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.o(0.85))
                        Spacer()
                        Text(Fmt.duration(secs)).font(.system(size: 13, weight: .medium, design: Theme.current.numeralDesign)).monospacedDigit().foregroundStyle(Ink.c)
                        Text("\(Int((secs / max(stats.total, 1) * 100).rounded()))%")
                            .font(.system(size: 11, weight: .medium, design: Theme.current.numeralDesign)).monospacedDigit()
                            .foregroundStyle(Ink.o(0.4)).frame(width: 34, alignment: .trailing)
                    }
                }
                if stats.categories.isEmpty {
                    Text("Nothing yet").font(.system(size: 12)).foregroundStyle(Ink.o(0.4)).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .glassCard()
    }
}

// MARK: - Top apps

struct TopAppsCard: View {
    @Environment(UsageStore.self) private var store
    var apps: [AppUsage]
    var total: TimeInterval
    var title = "Top apps"
    var showHistory = true

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: title, symbol: "square.stack.3d.up.fill", trailing: "\(apps.count) apps")
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 4) {
                    ForEach(Array(apps.prefix(14).enumerated()), id: \.element.bundleID) { i, app in
                        AppRow(app: app, top: apps.first?.seconds ?? 1, total: total, rank: i + 1,
                               selected: store.selectedApp == app.bundleID,
                               history: showHistory ? store.appHistory[app.bundleID] : nil,
                               endDay: store.selectedDay)
                            .onTapGesture {
                                withAnimation(.smooth(duration: 0.35)) {
                                    store.selectedApp = store.selectedApp == app.bundleID ? nil : app.bundleID
                                }
                            }
                    }
                    if apps.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "sparkle").font(.system(size: 22)).foregroundStyle(Ink.o(0.3))
                            Text("No apps yet").font(.system(size: 13)).foregroundStyle(Ink.o(0.4))
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 30)
                    }
                }
            }
            .scrollClipDisabled(false)
        }
        .glassCard()
    }
}

struct AppRow: View {
    var app: AppUsage
    var top: TimeInterval
    var total: TimeInterval
    var rank: Int
    var selected: Bool
    var history: [TimeInterval]?
    var endDay: Date = Date()
    @State private var hovering = false

    var body: some View {
        let catalog = AppCatalog.shared
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 11) {
                AppIcon(id: app.bundleID, size: 30)
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(catalog.name(for: app.bundleID))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Ink.c)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(Fmt.duration(app.seconds))
                            .font(.system(size: 13, weight: .medium, design: Theme.current.numeralDesign))
                            .monospacedDigit()
                            .foregroundStyle(Ink.o(0.9))
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Ink.o(0.06))
                            Capsule()
                                .fill(app.category.color)
                                .frame(width: max(4, geo.size.width * CGFloat(app.seconds / max(top, 1))))
                        }
                    }
                    .frame(height: 4)
                }
            }
            if selected {
                HStack(alignment: .bottom, spacing: 14) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(app.category.title.uppercased()).font(.system(size: 9, weight: .bold)).tracking(1.2).foregroundStyle(app.category.color)
                        Text("\(app.sessions) sessions").font(.system(size: 11)).foregroundStyle(Ink.o(0.6))
                        Text("\(Int((app.seconds / max(total, 1) * 100).rounded()))% of time").font(.system(size: 11)).foregroundStyle(Ink.o(0.6))
                        if app.notifications > 0 {
                            Text("\(app.notifications) notifications").font(.system(size: 11)).foregroundStyle(Ink.o(0.6))
                        }
                    }
                    Spacer()
                    if let history {
                        MiniBars(values: history, tint: app.category.color, endDay: endDay)
                            .frame(width: 128, height: 44)
                    }
                }
                .padding(.leading, 41)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(selected ? app.category.color.opacity(0.13) : (hovering ? Ink.o(0.05) : .clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(selected ? app.category.color.opacity(0.35) : .clear)
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}

struct MiniBars: View {
    var values: [TimeInterval]
    var tint: Color
    var endDay: Date = Date()
    var body: some View {
        let mx = max(values.max() ?? 1, 1)
        let cal = Calendar.current
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(Array(values.enumerated()), id: \.offset) { i, v in
                VStack(spacing: 3) {
                    Capsule()
                        .fill(i == values.count - 1 ? tint : tint.opacity(0.6))
                        .frame(height: max(2, 30 * CGFloat(v / mx)))
                    let d = cal.date(byAdding: .day, value: i - (values.count - 1), to: endDay)!
                    Text(String(d.formatted(.dateTime.weekday(.narrow))))
                        .font(.system(size: 8, weight: .semibold)).foregroundStyle(Ink.o(0.35))
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

// MARK: - Websites

struct SitesCard: View {
    var sites: [(String, TimeInterval)]
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Websites", symbol: "globe")
            let top = sites.first?.1 ?? 1
            ForEach(sites.prefix(5), id: \.0) { domain, secs in
                HStack(spacing: 10) {
                    Text(String(domain.prefix(1)).uppercased())
                        .font(.system(size: 11, weight: .bold, design: Theme.current.numeralDesign))
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Category.browse.color.opacity(0.25)))
                        .foregroundStyle(Ink.c)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(domain).font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.o(0.9)).lineLimit(1)
                            Spacer()
                            Text(Fmt.duration(secs)).font(.system(size: 12, design: Theme.current.numeralDesign)).monospacedDigit().foregroundStyle(Ink.o(0.7))
                        }
                        GeometryReader { g in
                            Capsule().fill(Category.browse.color.opacity(0.7)).frame(width: max(3, g.size.width * CGFloat(secs / top)))
                        }.frame(height: 3)
                    }
                }
            }
        }
        .glassCard()
    }
}

// MARK: - Rhythm (timeline)

struct RhythmCard: View {
    @Environment(UsageStore.self) private var store
    var stats: DayStats
    @State private var hoverX: CGFloat?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Rhythm", symbol: "waveform", trailing: stats.precise ? "\(stats.sessions.count) sessions" : "hourly")
            GeometryReader { geo in
                let w = geo.size.width, h = geo.size.height
                let dayStart = stats.day
                ZStack(alignment: .topLeading) {
                    // equalizer: hourly totals
                    Canvas { ctx, size in
                        let colW = size.width / 24
                        for hr in 0..<24 {
                            let total = stats.hourTotal(hr)
                            let hh = (size.height - 54) * CGFloat(min(total, 3600) / 3600)
                            var y = size.height - 16
                            for cat in Category.allCases {
                                guard let s = stats.hourly[hr][cat], s > 0 else { continue }
                                let seg = hh * CGFloat(s / max(total, 1))
                                let rect = CGRect(x: CGFloat(hr) * colW + colW * 0.2, y: y - seg, width: colW * 0.6, height: seg)
                                ctx.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(cat.color))
                                y -= seg
                            }
                        }
                        for hr in stride(from: 0, through: 24, by: 3) {
                            let x = CGFloat(hr) * colW
                            let t = Text(hr == 24 ? "" : Fmt.shortHour(hr)).font(.system(size: 9, weight: .semibold, design: Theme.current.numeralDesign)).foregroundColor(Ink.o(0.35))
                            ctx.draw(t, at: CGPoint(x: x + 2, y: size.height - 5), anchor: .leading)
                        }
                    }
                    // session ribbon
                    Canvas { ctx, size in
                        let ribbon = CGRect(x: 0, y: 0, width: size.width, height: 24)
                        ctx.fill(Path(roundedRect: ribbon, cornerRadius: 8), with: .color(Ink.o(0.04)))
                        if stats.precise {
                            for s in stats.sessions {
                                let x0 = CGFloat(s.start.timeIntervalSince(dayStart) / 86400) * size.width
                                let x1 = CGFloat(s.end.timeIntervalSince(dayStart) / 86400) * size.width
                                let cat = AppCatalog.shared.category(for: s.bundleID)
                                let dim = store.selectedApp != nil && store.selectedApp != s.bundleID
                                let r = CGRect(x: x0, y: 3, width: max(1.2, x1 - x0), height: 18)
                                ctx.fill(Path(roundedRect: r, cornerRadius: 2), with: .color(cat.color.opacity(dim ? 0.12 : 0.9)))
                            }
                        } else {
                            let colW = size.width / 24
                            for hr in 0..<24 {
                                guard let c = stats.dominant(hour: hr) else { continue }
                                let k = min(stats.hourTotal(hr) / 3600, 1)
                                ctx.fill(Path(roundedRect: CGRect(x: CGFloat(hr) * colW + 1, y: 3, width: colW - 2, height: 18), cornerRadius: 3),
                                         with: .color(c.color.opacity(0.3 + 0.7 * k)))
                            }
                        }
                        if Calendar.current.isDateInToday(dayStart) {
                            let x = CGFloat(Date().timeIntervalSince(dayStart) / 86400) * size.width
                            var p = Path(); p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: size.height - 14))
                            ctx.stroke(p, with: .color(Ink.o(0.7)), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                        }
                    }
                    if let x = hoverX {
                        let t = dayStart.addingTimeInterval(Double(x / w) * 86400)
                        let session = stats.sessions.first { $0.start <= t && $0.end >= t }
                        Rectangle().fill(Ink.o(0.6)).frame(width: 1, height: h - 14).offset(x: x)
                        HStack(spacing: 6) {
                            if let s = session { AppIcon(id: s.bundleID, size: 16) }
                            Text(Fmt.time(t)).font(.system(size: 11, weight: .semibold, design: Theme.current.numeralDesign))
                            if let s = session {
                                Text(AppCatalog.shared.name(for: s.bundleID)).font(.system(size: 11))
                                Text(Fmt.duration(s.duration)).font(.system(size: 11, design: Theme.current.numeralDesign)).foregroundStyle(Ink.o(0.6))
                            }
                        }
                        .foregroundStyle(Ink.c)
                        .padding(.horizontal, 8).padding(.vertical, 5)
                        .background(Capsule().fill(Theme.current.base.opacity(0.88)))
                        .fixedSize()
                        .offset(x: min(max(0, x - 60), w - 200), y: 28)
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    if case .active(let p) = phase { hoverX = max(0, min(w, p.x)) } else { hoverX = nil }
                }
            }
        }
        .glassCard()
    }
}

// MARK: - Insights

struct InsightsCard: View {
    var insights: [Insight]
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Insights", symbol: "sparkles")
            VStack(alignment: .leading, spacing: 8) {
                ForEach(insights) { i in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: i.symbol)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(i.tint)
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(i.tint.opacity(0.15)))
                        Text(i.text)
                            .font(.system(size: 12))
                            .foregroundStyle(Ink.o(0.85))
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .glassCard()
    }
}
