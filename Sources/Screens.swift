import SwiftUI
import AppKit

// MARK: - Day

struct DayScreen: View {
    @Environment(UsageStore.self) private var store
    @Environment(\.narrowLayout) private var narrow

    var body: some View {
        VStack(spacing: 18) {
            AdaptiveColumns(equalHeight: false) {
                DialStage()
                    .frame(maxWidth: .infinity)
                    .frame(height: narrow ? 440 : 520)
                TopAppsCard(apps: store.day.apps, total: store.day.total)
                    .frame(width: narrow ? nil : 340, height: narrow ? 360 : 520)
            }
            AdaptiveColumns {
                FocusCard(stats: store.day)
                SpectrumCard(stats: store.day)
            }
            RhythmCard(stats: store.day)
                .frame(height: 210)
            AdaptiveColumns(equalHeight: false) {
                InsightsCard(insights: store.insights)
                if !store.day.websites.isEmpty {
                    SitesCard(sites: store.day.websites).frame(width: narrow ? nil : 420, height: 230)
                }
            }
        }
    }
}

// MARK: - Week

struct WeekScreen: View {
    @Environment(UsageStore.self) private var store
    @Environment(\.narrowLayout) private var narrow

    var weekStats: DayStats {
        var s = DayStats(day: store.selectedDay)
        var cats: [Category: TimeInterval] = [:]
        for d in store.week {
            s.total += d.total
            s.deepTime += d.deepTime
            s.longestFocus = max(s.longestFocus, d.longestFocus)
            for (c, v) in d.categories { cats[c, default: 0] += v }
            for h in 0..<24 { for (c, v) in d.hourly[h] { s.hourly[h][c, default: 0] += v } }
            if let sw = d.switches { s.switches = (s.switches ?? 0) + sw }
            if let f = d.firstUse, s.firstUse == nil || Calendar.current.component(.hour, from: f) < Calendar.current.component(.hour, from: s.firstUse!) { s.firstUse = f }
        }
        s.categories = cats.sorted { $0.value > $1.value }
        let active = store.week.filter { $0.total > 0 }
        let weighted = active.reduce(0.0) { $0 + $1.focusScore * $1.total }
        s.focusScore = s.total > 0 ? weighted / s.total : 0
        s.apps = store.weekApps
        return s
    }

    var body: some View {
        let ws = weekStats
        VStack(spacing: 18) {
            AdaptiveColumns(equalHeight: false) {
                WeekConstellation(days: store.week, average: store.week.filter { $0.total > 0 }.map(\.total).reduce(0, +) / Double(max(1, store.week.filter { $0.total > 0 }.count)))
                    .frame(maxWidth: .infinity)
                    .frame(height: narrow ? 400 : 480)
                TopAppsCard(apps: store.weekApps, total: ws.total, title: "Week's top apps")
                    .frame(width: narrow ? nil : 340, height: narrow ? 360 : 480)
            }
            AdaptiveColumns {
                FocusCard(stats: ws, title: "Week focus")
                SpectrumCard(stats: ws, title: "Week spectrum")
            }
            WeekHeatmap(days: store.week)
                .frame(height: 210)
        }
    }
}

struct WeekConstellation: View {
    @Environment(UsageStore.self) private var store
    var days: [DayStats]
    var average: TimeInterval
    @State private var grow: Double = 0
    @State private var hover: Int?

    var body: some View {
        GeometryReader { geo in
            let maxT = max(days.map(\.total).max() ?? 1, 3600)
            let labelBlock: CGFloat = 46
            let chartH = max(60, geo.size.height - 150 - labelBlock - 24)
            let colW = geo.size.width / CGFloat(max(days.count, 1))
            ZStack(alignment: .topLeading) {
                VStack(spacing: 4) {
                    Text("THIS WEEK").font(.system(size: 12, weight: .semibold)).tracking(2.2).foregroundStyle(Ink.o(0.5))
                    BigDuration(seconds: days.reduce(0) { $0 + $1.total }, size: 52)
                    Text("avg \(Fmt.duration(average)) a day").font(.system(size: 13, weight: .medium, design: Theme.current.numeralDesign)).foregroundStyle(Ink.o(0.55))
                }
                .frame(width: geo.size.width)

                // average line
                let avgY = geo.size.height - labelBlock - chartH * CGFloat(average / maxT)
                if average > 0 {
                    Path { p in p.move(to: CGPoint(x: 10, y: avgY)); p.addLine(to: CGPoint(x: geo.size.width - 10, y: avgY)) }
                        .stroke(Ink.o(0.25), style: StrokeStyle(lineWidth: 1, dash: [4, 6]))
                    Text("AVG").font(.system(size: 9, weight: .bold)).tracking(1.2).foregroundStyle(Ink.o(0.4))
                        .position(x: geo.size.width - 24, y: avgY - 9)
                }

                ForEach(Array(days.enumerated()), id: \.offset) { i, d in
                    let k = max(0, min(1, grow * 1.5 - Double(i) * 0.08))
                    let barH = chartH * CGFloat(d.total / maxT) * CGFloat(k)
                    let isSel = Calendar.current.isDate(d.day, inSameDayAs: store.selectedDay)
                    VStack(spacing: 8) {
                        Spacer(minLength: 0)
                        Text(Fmt.duration(d.total))
                            .font(.system(size: 12, weight: .semibold, design: Theme.current.numeralDesign)).monospacedDigit()
                            .foregroundStyle(Ink.o(hover == i || isSel ? 1 : 0.65))
                        ZStack(alignment: .bottom) {
                            VStack(spacing: 2) {
                                ForEach(d.categories.reversed(), id: \.0) { cat, secs in
                                    Rectangle().fill(cat.color)
                                        .frame(height: max(0, barH * CGFloat(secs / max(d.total, 1)) - 2))
                                }
                            }
                            .clipShape(Capsule())
                            .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                        }
                        .frame(width: min(54, colW * 0.42), height: barH, alignment: .bottom)
                        VStack(spacing: 2) {
                            Text(d.day.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                                .font(.system(size: 11, weight: .bold)).tracking(1.2)
                            Text(d.day.formatted(.dateTime.day()))
                                .font(.system(size: 11, weight: .medium, design: Theme.current.numeralDesign))
                        }
                        .foregroundStyle(isSel ? Ink.c : Ink.o(0.5))
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Capsule().fill(isSel ? Ink.o(0.14) : .clear))
                        .frame(height: labelBlock - 8)
                    }
                    .frame(width: colW, height: geo.size.height)
                    // Hit area first, then move the column: a content shape added after .offset stays at x = 0.
                    .contentShape(Rectangle())
                    .onHover { hover = $0 ? i : (hover == i ? nil : hover) }
                    .onTapGesture {
                        withAnimation(.smooth) { store.selectedDay = d.day; store.mode = .day }
                    }
                    .help("Open \(d.day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))")
                    .offset(x: CGFloat(i) * colW)
                }
            }
        }
        .onAppear { withAnimation(.spring(duration: 1.4, bounce: 0.15)) { grow = 1 } }
    }
}

struct WeekHeatmap: View {
    var days: [DayStats]
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeader(title: "When you're on", symbol: "square.grid.3x3.fill", trailing: "brighter = more time")
            GeometryReader { geo in
                let labelW: CGFloat = 36
                let cellW = (geo.size.width - labelW) / 24
                let cellH = (geo.size.height - 14) / CGFloat(max(days.count, 1))
                Canvas { ctx, size in
                    for (r, d) in days.enumerated() {
                        let label = Text(d.day.formatted(.dateTime.weekday(.abbreviated))).font(.system(size: 9, weight: .semibold)).foregroundColor(Ink.o(0.45))
                        ctx.draw(label, at: CGPoint(x: 0, y: CGFloat(r) * cellH + cellH / 2), anchor: .leading)
                        for h in 0..<24 {
                            let rect = CGRect(x: labelW + CGFloat(h) * cellW + 1.5, y: CGFloat(r) * cellH + 1.5, width: cellW - 3, height: cellH - 3)
                            let t = d.hourTotal(h)
                            if let c = d.dominant(hour: h), t > 0 {
                                let k = min(t / 3600, 1)
                                ctx.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color(c.color.opacity(0.22 + 0.78 * k)))
                            } else {
                                ctx.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color(Ink.o(0.035)))
                            }
                        }
                    }
                    for h in stride(from: 0, to: 24, by: 3) {
                        let t = Text(Fmt.shortHour(h)).font(.system(size: 9, weight: .semibold, design: Theme.current.numeralDesign)).foregroundColor(Ink.o(0.35))
                        ctx.draw(t, at: CGPoint(x: labelW + CGFloat(h) * cellW + 2, y: size.height - 4), anchor: .leading)
                    }
                }
            }
        }
        .glassCard()
    }
}

// MARK: - Menu bar

struct MenuBarPanel: View {
    @Environment(UsageStore.self) private var store
    @Environment(\.openWindow) private var openWindow
    @State private var onCall = false
    @State private var tools = ToolsStore.shared

    var body: some View {
        let d = store.today
        let t = Theme.current
        VStack(alignment: .leading, spacing: 0) {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        MiniDial(stats: d).frame(width: 74, height: 74)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("TODAY").font(.system(size: 10, weight: .bold)).tracking(1.6).foregroundStyle(.secondary)
                            Text(Fmt.duration(d.total)).font(.system(size: 28, weight: .light, design: t.numeralDesign)).monospacedDigit()
                            Text("Focus \(Int(d.focusScore.rounded())) · deep work \(Fmt.duration(d.deepTime))").font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                    }
                    if let s = tools.session {
                        HStack(spacing: 10) {
                            Image(systemName: "scope").foregroundStyle(t.accent)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Focus session").font(.system(size: 12, weight: .semibold))
                                Text("\(Fmt.duration(max(0, s.end.timeIntervalSince(tools.now)))) left · \(Int(tools.progress.onTrack * 100))% on track")
                                    .font(.system(size: 11)).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("End") { tools.finishSession(completed: false) }.softButton(compact: true)
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 12).fill(t.accent.opacity(0.1)))
                    } else {
                        HStack(spacing: 6) {
                            Text("Focus").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                            ForEach([25, 50, 90], id: \.self) { m in
                                Button("\(m)m") { tools.startSession(minutes: m) }.softButton(compact: true)
                            }
                        }
                    }
                    if onCall {
                        Label("On a call. Reminders are waiting.", systemImage: "video.fill")
                            .font(.system(size: 11.5)).foregroundStyle(.secondary)
                    }
                    MenuNextMeetingRow()
                    MenuWellnessRow()
                    MenuAwakeRow()
                    if !AgentWatch.shared.current.isEmpty {
                        AgentList(limit: 3)
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.05)))
                    }
                    if TokenStore.shared.burn.active || TokenStore.shared.burn.windowStart != nil {
                        BurnMeterView()
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.05)))
                    }
                    VStack(spacing: 8) {
                        ForEach(d.apps.prefix(4)) { a in
                            HStack(spacing: 8) {
                                AppIcon(id: a.bundleID, size: 20)
                                Text(AppCatalog.shared.name(for: a.bundleID)).font(.system(size: 12)).lineLimit(1)
                                Spacer()
                                Text(Fmt.duration(a.seconds)).font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                    }
                    MenuPins()
                }
                .padding(16)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.automatic)
            .frame(maxHeight: 540)

            Divider()
            HStack {
                Button("Open Daybench") {
                    NSApp.setActivationPolicy(.regular)
                    openWindow(id: "main")
                    NSApp.activate()
                }
                .accentButton(compact: true)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }.softButton(compact: true)
                    .help("Quit Daybench completely. To keep it in the menu bar, just close its window.")
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
        .frame(width: 330)
        .onAppear {
            store.reloadIfStale()
            onCall = CallWatch.shared.isQuiet
            Task { await MeetingStore.shared.refreshUpcoming() }
        }
        .id(store.themeID)
    }
}

struct MenuWellnessRow: View {
    @State private var w = WellnessStore.shared
    var body: some View {
        let t = Theme.current
        HStack(spacing: 10) {
            WaterGlass(fill: w.waterProgress, color: t.water, lineWidth: 1.2)
                .frame(width: 18, height: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(w.glassesToday)/\(w.settings.waterGoal) glasses").font(.system(size: 12, weight: .semibold))
                Text("Stretch in \(Fmt.duration(max(60, w.nextIn(.stretch))))").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            Button { w.logGlass() } label: { Image(systemName: "plus") }
                .buttonStyle(TintButtonStyle(tint: t.water))
                .help("Log a glass of water")
            Button { w.startRoutine(w.suggestion().0) } label: { Image(systemName: "figure.cooldown") }
                .softButton(compact: true)
                .help("Start a guided stretch")
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(t.water.opacity(0.08)))
    }
}

struct MiniDial: View {
    var stats: DayStats
    var body: some View {
        Canvas { ctx, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let base = size.width * 0.26, maxLen = size.width * 0.22
            ctx.stroke(Path(ellipseIn: CGRect(x: c.x - base, y: c.y - base, width: base * 2, height: base * 2)), with: .color(.secondary.opacity(0.3)), lineWidth: 1)
            for h in 0..<24 {
                let a0 = Double(h) / 24 * 2 * .pi - .pi / 2 + 0.03, a1 = Double(h + 1) / 24 * 2 * .pi - .pi / 2 - 0.03
                var r = base + 1
                for cat in Category.allCases {
                    guard let s = stats.hourly[h][cat], s > 0 else { continue }
                    let len = maxLen * CGFloat(min(s, 3600) / 3600)
                    var p = Path()
                    p.addArc(center: c, radius: r + len, startAngle: .radians(a0), endAngle: .radians(a1), clockwise: false)
                    p.addArc(center: c, radius: r, startAngle: .radians(a1), endAngle: .radians(a0), clockwise: true)
                    ctx.fill(p, with: .color(cat.color))
                    r += len
                }
            }
        }
    }
}

struct MenuAwakeRow: View {
    @State private var awake = KeepAwake.shared
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: awake.isOn ? "cup.and.heat.waves.fill" : "moon.zzz")
                .foregroundStyle(awake.isOn ? ToolID.keepAwake.tint : .secondary)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text("Keep awake").font(.system(size: 12, weight: .semibold))
                Text(awake.isOn ? (awake.remaining.map { "\(Fmt.clock($0)) left" } ?? "Until you turn it off") : "Mac sleeps normally")
                    .font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer()
            Menu {
                Section(awake.isOn ? "Keep awake for (from now)" : "Keep awake for") {
                    ForEach(KeepAwake.durations, id: \.0) { label, secs in
                        Button(label) { awake.stopForRestart(); awake.start(seconds: secs) }
                    }
                }
                Section {
                    Button("Until tonight (midnight)") { awake.stopForRestart(); awake.start(seconds: KeepAwake.untilMidnight) }
                    Button("Until I turn it off") { awake.stopForRestart(); awake.start(seconds: nil) }
                }
                if awake.isOn {
                    Divider()
                    Button("Let Mac sleep now", role: .destructive) { awake.stop() }
                }
            } label: {
                Label(awake.isOn ? "Change" : "For…", systemImage: "timer")
                    .font(.system(size: 11.5, weight: .medium))
            }
            .menuStyle(.button)
            .menuIndicator(.visible)
            .buttonStyle(.glass)
            .controlSize(.small)
            .fixedSize()
            .help("Choose how long to keep your Mac awake")
            Toggle("", isOn: Binding(get: { awake.isOn }, set: { $0 ? awake.start(seconds: nil) : awake.stop() }))
                .labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
    }
}

/// The tools you pinned, one click away. Text Grab, Clipboard and the like do their job right here; others open their page.
struct MenuPins: View {
    @State private var box = ToolboxStore.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        // Keep awake and the world clock have rows of their own.
        let pins = box.pinned.filter { $0 != .keepAwake && $0 != .worldClock }
        if box.isPinned(.worldClock) { Divider(); MenuClockRows() }
        if !pins.isEmpty {
            Divider()
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 8) {
                ForEach(pins.prefix(10)) { t in
                    Button { dismiss(); NSApp.keyWindow?.orderOut(nil); t.act() } label: {
                        VStack(spacing: 4) {
                            ToolGlyph(tool: t, size: 28)
                            Text(t.name).font(.system(size: 9.5)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(t.info.quick == nil ? "Open \(t.name)" : t.blurb)
                }
            }
        }
    }
}
