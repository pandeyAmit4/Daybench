import SwiftUI
import AppKit

// MARK: - Day

struct DayScreen: View {
    @Environment(UsageStore.self) private var store
    @Environment(\.narrowLayout) private var narrow
    @State private var tools = ToolsStore.shared
    @State private var width: CGFloat = 1200

    private var figures: [Figure] {
        let d = store.day
        let goal = TimeInterval(tools.settings.goalFocusMinutes * 60)
        var f = [
            Figure(symbol: "bolt.fill", title: "Deep work", value: Fmt.duration(d.deepTime), note: "of your \(Fmt.duration(goal)) goal",
                   tint: Category.develop.color, progress: goal > 0 ? d.deepTime / goal : nil),
            Figure(symbol: "timer", title: "Longest run", value: d.longestFocus > 0 ? Fmt.duration(d.longestFocus) : "–",
                   note: d.longestFocus > 0 ? d.longestFocusStart.map { "from \(Fmt.time($0))" } : nil, tint: Category.work.color)
        ]
        if let s = d.switches {
            let every = d.total / Double(max(s, 1))
            f.append(Figure(symbol: "arrow.triangle.swap", title: "App switches", value: "\(s)",
                            note: s > 0 ? "one every \(every < 60 ? "\(Int(every))s" : Fmt.duration(every))" : nil, tint: Category.social.color))
        } else {
            f.append(Figure(symbol: "square.stack.3d.up", title: "Apps used", value: "\(d.apps.count)", tint: Category.social.color))
        }
        f.append(Figure(symbol: "sunrise", title: "Started", value: d.firstUse.map(Fmt.time) ?? "–", tint: Category.ai.color))
        return f
    }

    var body: some View {
        let score = store.day.focusScore
        VStack(spacing: 18) {
            if narrow {
                DialStage().frame(maxWidth: .infinity).frame(height: 440)
                FocusFigures(score: score, figures: figures, wide: true)
                TopAppsCard(apps: store.day.apps, total: store.day.total).frame(height: 360)
            } else if width < 1060 {
                HStack(alignment: .top, spacing: 18) {
                    DialStage().frame(maxWidth: .infinity)
                    TopAppsCard(apps: store.day.apps, total: store.day.total).frame(width: 310)
                }
                .frame(height: 500)
                FocusFigures(score: score, figures: figures, wide: true)
            } else {
                HStack(alignment: .top, spacing: 18) {
                    FocusFigures(score: score, figures: figures).frame(width: 250)
                    DialStage().frame(maxWidth: .infinity)
                    TopAppsCard(apps: store.day.apps, total: store.day.total).frame(width: 310)
                }
                .frame(height: 560)
            }
            if !store.blocks.isEmpty { DayTimeline() }
            AdaptiveColumns {
                SpectrumCard(stats: store.day)
                InsightsCard(insights: store.insights)
                if !store.day.websites.isEmpty { SitesCard(sites: store.day.websites) }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

// MARK: - Week

struct WeekScreen: View {
    @Environment(UsageStore.self) private var store
    @Environment(\.narrowLayout) private var narrow

    /// The whole week as one day, for the category bar.
    private var sum: DayStats {
        var s = DayStats(day: store.selectedDay)
        var cats: [Category: TimeInterval] = [:]
        for d in store.week {
            s.total += d.total
            s.deepTime += d.deepTime
            for (c, v) in d.categories { cats[c, default: 0] += v }
        }
        s.categories = cats.sorted { $0.value > $1.value }
        // Weighted by hours, so a short Sunday doesn't count as much as a long Monday.
        s.focusScore = s.total > 0 ? store.week.reduce(0) { $0 + $1.focusScore * $1.total } / s.total : 0
        return s
    }

    private func figures(_ s: DayStats) -> [Figure] {
        let name = { (d: Date) in d.formatted(.dateTime.weekday(.wide)) }
        let before = store.weekBefore.reduce(0) { $0 + $1.deepTime }
        var f = [Figure(symbol: "bolt.fill", title: "Deep work", value: Fmt.duration(s.deepTime),
                        note: store.weekBefore.isEmpty ? nil : DayStory.change(s.deepTime, from: before).map { "\($0) on the week before" } ?? "same as the week before",
                        tint: Category.develop.color)]
        if let d = store.week.max(by: { $0.longestFocus < $1.longestFocus }), d.longestFocus > 0 {
            f.append(Figure(symbol: "timer", title: "Longest run", value: Fmt.duration(d.longestFocus), note: "on \(name(d.day))", tint: Category.work.color))
        }
        if let d = store.week.filter({ $0.total >= 3600 }).max(by: { $0.focusScore < $1.focusScore }) {
            f.append(Figure(symbol: "star.fill", title: "Best focus", value: "\(Int(d.focusScore.rounded()))", note: "on \(name(d.day))", tint: Category.ai.color))
        }
        if let t = DayStory.usualTimes(store.weekBlocks) {
            let at = { (m: Int) in Fmt.time(Calendar.current.startOfDay(for: store.selectedDay).addingTimeInterval(Double(m) * 60)) }
            f.append(Figure(symbol: "sunrise", title: "Usual start", value: at(t.start), note: "until about \(at(t.end))", tint: Category.connect.color))
        }
        return f
    }

    var body: some View {
        let s = sum
        VStack(spacing: 18) {
            AdaptiveColumns(equalHeight: false) {
                WeekCalendar().frame(height: narrow ? 480 : 560)
                TopAppsCard(apps: store.weekApps, total: s.total, title: "Top apps")
                    .frame(width: narrow ? nil : 310, height: narrow ? 360 : 560)
            }
            FocusFigures(score: s.focusScore, figures: figures(s), wide: true)
            AdaptiveColumns {
                SpectrumCard(stats: s)
                WeekChangesCard()
            }
        }
    }
}

// MARK: - Menu bar

struct MenuBarPanel: View {
    @Environment(UsageStore.self) private var store
    @Environment(\.openWindow) private var openWindow
    @State private var onCall = false
    @State private var tools = ToolsStore.shared
    @State private var contentHeight: CGFloat = 460

    /// Room for the panel's scrolling part on this screen: all of it but the menu bar, the bottom row and a margin.
    private var roomHeight: CGFloat { max(240, (NSScreen.main?.visibleFrame.height ?? 800) - 90) }

    var body: some View {
        let d = store.today
        let t = Theme.current
        VStack(alignment: .leading, spacing: 0) {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        MiniDial(stats: d).frame(width: 74, height: 74)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Today").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.secondary)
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
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.automatic)
            // A set height, not a maximum: macOS makes this panel as small as it can, and a scroll view can shrink to nothing.
            .frame(height: min(contentHeight, roomHeight))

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
        .id(store.lookID)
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
