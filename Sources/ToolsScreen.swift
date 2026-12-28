import SwiftUI

struct ToolsScreen: View {
    @Environment(\.narrowLayout) private var narrow

    var body: some View {
        VStack(spacing: 18) {
            AdaptiveColumns {
                FocusSessionCard()
                GoalsCard().frame(width: narrow ? nil : 330)
            }
            LimitsCard()
            AdaptiveColumns {
                RemindersCard()
                ExportCard()
            }
        }
    }
}

/// The small gear in a card's corner. Settings you change once live behind it, so the card shows what you use daily.
struct CardGear<Content: View>: View {
    var label: String
    @ViewBuilder var content: () -> Content
    @State private var open = false

    var body: some View {
        Button { open.toggle() } label: {
            Image(systemName: "gearshape")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Ink.o(0.55))
                .frame(width: 26, height: 26)
                .background(Circle().fill(Ink.o(0.06)))
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
        .popover(isPresented: $open) {
            VStack(alignment: .leading, spacing: 14) {
                Text(label).font(.system(size: 14, weight: .semibold))
                content()
            }
            .padding(16)
            .frame(width: 300)
        }
    }
}

// MARK: - Focus session

struct FocusSessionCard: View {
    @Environment(\.narrowLayout) private var narrow
    @State private var tools = ToolsStore.shared
    private let lengths = [25, 50, 90]
    private let shieldable: [Category] = [.play, .social, .connect, .browse]

    var body: some View {
        let t = Theme.current
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                CardHeader(title: "Focus session", symbol: "scope", trailing: tools.session == nil ? "\(tools.todaySessions.count) today" : "in progress")
                CardGear(label: "Focus session settings") { settings(t) }
            }
            if let s = tools.session {
                active(s, t)
            } else {
                idle(t)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .glassCard(padding: 22)
    }

    private func idle(_ t: Theme) -> some View {
        HStack(alignment: .center, spacing: 26) {
            ZStack {
                Circle().stroke(t.accent.opacity(0.28), lineWidth: 10)
                VStack(spacing: 0) {
                    Text("\(tools.settings.focusMinutes)")
                        .font(.system(size: 48, weight: .light, design: t.numeralDesign))
                        .foregroundStyle(Ink.c)
                        .contentTransition(.numericText())
                    Text("minutes").font(.system(size: 11.5)).foregroundStyle(Ink.o(0.5))
                }
            }
            .frame(width: 146, height: 146)

            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    ForEach(lengths, id: \.self) { m in
                        Button("\(m) min") { withAnimation(.smooth) { tools.settings.focusMinutes = m } }
                            .softButton(compact: true, selected: tools.settings.focusMinutes == m)
                    }
                }
                Button { withAnimation(.spring) { tools.startSession(minutes: tools.settings.focusMinutes) } } label: {
                    Label("Start focus session", systemImage: "play.fill").padding(.horizontal, 6)
                }
                .accentButton().controlSize(.large)
                Text(shieldText).font(.system(size: 12)).foregroundStyle(Ink.o(0.55)).fixedSize(horizontal: false, vertical: true)
                if let last = tools.lastCompleted ?? tools.todaySessions.first {
                    Text("Last: \(Fmt.duration(last.end.timeIntervalSince(last.start))) · \(Int(last.onTrack * 100))% on track")
                        .font(.system(size: 11.5)).foregroundStyle(Ink.o(0.5))
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var shieldText: String {
        let names = shieldable.filter { tools.settings.shieldCategories.contains($0) }.map(\.title)
        guard tools.settings.shieldEnabled, !names.isEmpty else { return "Distracting apps aren't hidden during a session." }
        return "Hides \(names.formatted(.list(type: .and))) apps if you switch to them."
    }

    @ViewBuilder private func settings(_ t: Theme) -> some View {
        HStack {
            Text("Length").font(.system(size: 12.5))
            Spacer()
            Stepper(value: Binding(get: { tools.settings.focusMinutes }, set: { tools.settings.focusMinutes = max(5, min(240, $0)) }), in: 5...240, step: 5) {
                Text("\(tools.settings.focusMinutes) min").font(.system(size: 12.5, weight: .semibold)).monospacedDigit()
            }
            .controlSize(.small)
        }
        Divider().opacity(0.4)
        Toggle("Hide distracting apps", isOn: Binding(get: { tools.settings.shieldEnabled }, set: { tools.settings.shieldEnabled = $0 }))
            .toggleStyle(.switch).tint(t.accent).controlSize(.small).font(.system(size: 12.5))
        VStack(alignment: .leading, spacing: 8) {
            ForEach(shieldable, id: \.self) { c in
                Toggle(isOn: Binding(get: { tools.settings.shieldCategories.contains(c) }, set: { on in
                    if on { tools.settings.shieldCategories.insert(c) } else { tools.settings.shieldCategories.remove(c) }
                })) { Label(c.title, systemImage: c.symbol).font(.system(size: 12.5)) }
                .toggleStyle(.checkbox)
            }
        }
        .disabled(!tools.settings.shieldEnabled)
        .opacity(tools.settings.shieldEnabled ? 1 : 0.45)
    }

    private func active(_ s: FocusSession, _ t: Theme) -> some View {
        let remaining = max(0, s.end.timeIntervalSince(tools.now))
        let frac = min(1, tools.now.timeIntervalSince(s.start) / s.planned)
        let p = tools.progress
        let layout = narrow ? AnyLayout(VStackLayout(alignment: .leading, spacing: 20)) : AnyLayout(HStackLayout(alignment: .top, spacing: 26))
        return layout {
            ZStack {
                Circle().stroke(Ink.o(0.07), lineWidth: 14)
                Circle().trim(from: 0, to: frac)
                    .stroke(t.accent, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 1), value: frac)
                VStack(spacing: 2) {
                    Text(clock(remaining))
                        .font(.system(size: 44, weight: .light, design: t.numeralDesign))
                        .monospacedDigit()
                        .foregroundStyle(Ink.c)
                        .contentTransition(.numericText())
                    Text("remaining").font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.o(0.45))
                }
            }
            .frame(width: 170, height: 170)

            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    if let id = p.currentApp { AppIcon(id: id, size: 28) }
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Now in").font(.system(size: 11)).foregroundStyle(Ink.o(0.5))
                        Text(p.currentApp.map { AppCatalog.shared.name(for: $0) } ?? "–")
                            .font(.system(size: 15, weight: .semibold)).foregroundStyle(Ink.c)
                    }
                }
                HStack(spacing: 10) {
                    StatTile(symbol: "checkmark.seal", title: "On track", value: "\(Int((p.onTrack * 100).rounded()))%", tint: Category.develop.color)
                    StatTile(symbol: "arrow.uturn.left", title: "Detours", value: "\(p.distractions)", tint: Category.play.color)
                    StatTile(symbol: "shield.lefthalf.filled", title: "Shielded", value: "\(s.shielded)", tint: Category.connect.color)
                }
                if !p.perCategory.isEmpty {
                    GeometryReader { g in
                        let total = p.perCategory.reduce(0) { $0 + $1.1 }
                        HStack(spacing: 2) {
                            ForEach(p.perCategory, id: \.0) { c, v in
                                Capsule().fill(c.color).frame(width: max(3, (g.size.width - CGFloat(p.perCategory.count) * 2) * CGFloat(v / max(total, 1))))
                            }
                        }
                    }
                    .frame(height: 8)
                }
                HStack(spacing: 10) {
                    Button("+10 min") { tools.extendSession(minutes: 10) }.softButton(compact: true)
                    Button("End session") { withAnimation(.spring) { tools.finishSession(completed: false) } }.softButton(compact: true)
                    Spacer()
                    Text("Ends \(Fmt.time(s.end))").font(.system(size: 11.5)).foregroundStyle(Ink.o(0.5))
                }
            }
        }
    }

    private func clock(_ t: TimeInterval) -> String {
        let s = Int(t.rounded())
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) : String(format: "%02d:%02d", s / 60, s % 60)
    }
}

// MARK: - Goals

struct GoalsCard: View {
    @Environment(UsageStore.self) private var store
    @State private var tools = ToolsStore.shared

    var body: some View {
        let d = store.today
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 8) {
                CardHeader(title: "Today's goals", symbol: "target")
                CardGear(label: "Goals") {
                    stepper("Screen time, at most", Binding(get: { tools.settings.goalScreenMinutes }, set: { tools.settings.goalScreenMinutes = max(30, min(960, $0)) }))
                    stepper("Deep work, at least", Binding(get: { tools.settings.goalFocusMinutes }, set: { tools.settings.goalFocusMinutes = max(15, min(720, $0)) }))
                }
            }
            GoalRing(title: "Deep work", value: d.deepTime, goal: TimeInterval(tools.settings.goalFocusMinutes * 60), lowerIsBetter: false)
            GoalRing(title: "Screen time", value: d.total, goal: TimeInterval(tools.settings.goalScreenMinutes * 60), lowerIsBetter: true)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .glassCard(padding: 22)
    }

    private func stepper(_ title: String, _ minutes: Binding<Int>) -> some View {
        HStack {
            Text(title).font(.system(size: 12.5))
            Spacer()
            Stepper(value: minutes, step: 15) {
                Text(Fmt.duration(TimeInterval(minutes.wrappedValue * 60))).font(.system(size: 12.5, weight: .semibold)).monospacedDigit()
            }
            .controlSize(.small)
        }
    }
}

struct GoalRing: View {
    var title: String
    var value: TimeInterval
    var goal: TimeInterval
    var lowerIsBetter: Bool

    var body: some View {
        let t = Theme.current
        let frac = goal > 0 ? value / goal : 0
        let over = lowerIsBetter && frac > 1
        let met = !lowerIsBetter && frac >= 1
        let color = over ? Category.play.color : (met ? Category.connect.color : t.accent)
        HStack(spacing: 14) {
            ZStack {
                Circle().stroke(Ink.o(0.07), lineWidth: 7)
                Circle().trim(from: 0, to: min(frac, 1))
                    .stroke(color, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(Int((frac * 100).rounded()))%")
                    .font(.system(size: 13, weight: .medium, design: t.numeralDesign)).monospacedDigit()
                    .foregroundStyle(Ink.c)
            }
            .frame(width: 58, height: 58)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Ink.o(0.75))
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(Fmt.duration(value)).font(.system(size: 18, weight: .semibold, design: t.numeralDesign)).foregroundStyle(Ink.c)
                    Text(lowerIsBetter ? "of \(Fmt.duration(goal)) at most" : "of \(Fmt.duration(goal))").font(.system(size: 11.5)).foregroundStyle(Ink.o(0.5))
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Limits

struct LimitsCard: View {
    @Environment(UsageStore.self) private var store
    @State private var tools = ToolsStore.shared
    @State private var adding = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                CardHeader(title: "App limits", symbol: "hourglass")
                if !adding {
                    Button { withAnimation(.smooth) { adding = true } } label: { Label("Add limit", systemImage: "plus") }
                        .accentButton(compact: true)
                }
            }
            if adding {
                LimitComposer { adding = false }
                    .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
            }
            if tools.settings.limits.isEmpty && !adding {
                HStack(spacing: 12) {
                    Image(systemName: "hourglass.badge.plus").font(.system(size: 22)).foregroundStyle(Theme.current.accent)
                    Text("Set a daily budget for an app or a whole category. Daybench warns you at 80%, and when time's up it hides the app each time it comes to the front, unless you give it 15 more minutes.")
                        .font(.system(size: 12.5)).foregroundStyle(Ink.o(0.6))
                }
                .padding(.vertical, 8)
            }
            VStack(spacing: 8) {
                ForEach(tools.settings.limits) { l in LimitRow(limit: l) }
            }
        }
        .glassCard(padding: 20)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// Two clear steps: pick what to limit (with how much you use it), then set the time with a big, steady readout.
struct LimitComposer: View {
    @Environment(\.narrowLayout) private var narrow
    @Environment(UsageStore.self) private var store
    @State private var tools = ToolsStore.shared
    @State private var target: LimitTarget?
    @State private var minutes = 60
    @State private var hides = true
    @State private var query = ""
    var done: () -> Void

    static let presets = [15, 30, 45, 60, 90, 120, 180, 240]

    private var days: Double { Double(max(1, store.week.filter { $0.total > 0 }.count)) }

    private var appCandidates: [AppUsage] {
        let src = store.weekApps.isEmpty ? store.today.apps : store.weekApps
        let taken = Set(tools.settings.limits.map(\.target))
        return src.filter { !taken.contains(.app($0.bundleID)) }
            .filter { query.isEmpty || AppCatalog.shared.name(for: $0.bundleID).localizedCaseInsensitiveContains(query) }
            .prefix(query.isEmpty ? 12 : 24).map { $0 }
    }

    private var categoryCandidates: [Category] {
        let taken = Set(tools.settings.limits.map(\.target))
        return [Category.play, .social, .browse, .connect]
            .filter { !taken.contains(.category($0)) }
            .filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) }
    }

    private func average(_ t: LimitTarget) -> TimeInterval {
        let src = store.weekApps.isEmpty ? store.today.apps : store.weekApps
        let div = store.weekApps.isEmpty ? 1 : days
        switch t {
        case .app(let id): return (src.first { $0.bundleID == id }?.seconds ?? 0) / div
        case .category(let c): return src.filter { $0.category == c }.reduce(0) { $0 + $1.seconds } / div
        }
    }

    var body: some View {
        let t = Theme.current
        VStack(alignment: .leading, spacing: 18) {
            step(1, "What do you want to limit?")
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(Ink.o(0.4))
                TextField("Search apps and categories", text: $query).textFieldStyle(.plain).font(.system(size: 13))
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Capsule().fill(Ink.o(0.06)))
            .overlay(Capsule().strokeBorder(Ink.o(0.08)))

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 8)], spacing: 8) {
                ForEach(appCandidates) { a in
                    tile(.app(a.bundleID)) { AppIcon(id: a.bundleID, size: 26) }
                }
                ForEach(categoryCandidates, id: \.self) { c in
                    tile(.category(c)) {
                        Image(systemName: c.symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(c.color)
                            .frame(width: 26, height: 26).background(Circle().fill(c.color.opacity(0.16)))
                    }
                }
            }

            Divider().overlay(Ink.o(0.08))

            step(2, "How much time per day?")
            let layout = narrow ? AnyLayout(VStackLayout(alignment: .leading, spacing: 18)) : AnyLayout(HStackLayout(alignment: .center, spacing: 28))
            layout {
                // Fixed-width readout with − and + that never move.
                HStack(spacing: 14) {
                    roundButton("minus") { minutes = max(5, minutes - (minutes > 60 ? 15 : 5)) }
                        .disabled(minutes <= 5)
                    VStack(spacing: 0) {
                        Text(Fmt.duration(TimeInterval(minutes * 60)))
                            .font(.system(size: 38, weight: .semibold, design: t.numeralDesign))
                            .monospacedDigit()
                            .contentTransition(.numericText(value: Double(minutes)))
                            .foregroundStyle(Ink.c)
                        Text("per day").font(.system(size: 11)).foregroundStyle(Ink.o(0.45))
                    }
                    .frame(width: 170)
                    roundButton("plus") { minutes = min(720, minutes + (minutes >= 60 ? 15 : 5)) }
                        .disabled(minutes >= 720)
                }
                VStack(alignment: .leading, spacing: 10) {
                    FlowRow(spacing: 6) {
                        ForEach(Self.presets, id: \.self) { m in
                            Button(Fmt.duration(TimeInterval(m * 60))) { minutes = m }
                                .softButton(compact: true, selected: minutes == m)
                        }
                    }
                    Slider(value: Binding(get: { Double(minutes) }, set: { minutes = Int(($0 / 5).rounded()) * 5 }), in: 5...360)
                        .tint(t.accent)
                    if let target { comparison(target) }
                }
            }
            .animation(.snappy(duration: 0.2), value: minutes)

            Toggle(isOn: $hides) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Hide the app when time's up").font(.system(size: 12.5, weight: .medium))
                    Text("You'll still be able to grab 15 more minutes from the reminder.").font(.system(size: 11)).foregroundStyle(Ink.o(0.5))
                }
            }
            .toggleStyle(.switch).tint(t.accent)

            HStack {
                if let target {
                    Text("Limit **\(tools.title(for: target))** to **\(Fmt.duration(TimeInterval(minutes * 60)))** a day")
                        .font(.system(size: 13)).foregroundStyle(Ink.o(0.8))
                } else {
                    Text("Pick an app or category above").font(.system(size: 12.5)).foregroundStyle(Ink.o(0.45))
                }
                Spacer()
                Button("Cancel") { withAnimation(.smooth) { done() } }.softButton()
                Button { add() } label: { Label("Add limit", systemImage: "checkmark") }
                    .accentButton()
                    .disabled(target == nil)
            }
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Ink.o(0.045)))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Ink.o(0.08)))
    }

    private func add() {
        guard let target else { return }
        withAnimation(.smooth) {
            tools.addLimit(target, minutes: minutes)
            if !hides, let l = tools.settings.limits.last { tools.setHides(l.id, false) }
            done()
        }
    }

    private func step(_ n: Int, _ title: String) -> some View {
        HStack(spacing: 10) {
            Text("\(n)").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                .frame(width: 22, height: 22).background(Circle().fill(Theme.current.accent.gradient))
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Ink.c)
        }
    }

    private func roundButton(_ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 15, weight: .bold)).frame(width: 22, height: 22)
        }
        .buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.large).tint(nil)
        .buttonRepeatBehavior(.enabled)
    }

    private func tile<Icon: View>(_ c: LimitTarget, @ViewBuilder icon: () -> Icon) -> some View {
        let on = target == c
        let avg = average(c)
        let t = Theme.current
        return Button {
            withAnimation(.snappy(duration: 0.2)) {
                target = c
                // Start from a sensible budget: about 75% of the usual, rounded to 15 minutes.
                if avg > 0 { minutes = min(360, max(15, Int((avg * 0.75 / 900).rounded()) * 15)) }
            }
        } label: {
            HStack(spacing: 10) {
                icon()
                VStack(alignment: .leading, spacing: 1) {
                    Text(tools.title(for: c)).font(.system(size: 12.5, weight: on ? .semibold : .medium)).lineLimit(1)
                        .foregroundStyle(Ink.c)
                    Text(avg > 0 ? "\(Fmt.duration(avg)) a day" : "No recent use")
                        .font(.system(size: 10.5)).foregroundStyle(Ink.o(0.45)).monospacedDigit()
                }
                Spacer(minLength: 0)
                if on { Image(systemName: "checkmark.circle.fill").foregroundStyle(t.accent) }
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(on ? t.accent.opacity(0.14) : Ink.o(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(on ? t.accent.opacity(0.6) : Ink.o(0.07), lineWidth: on ? 1.2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func comparison(_ target: LimitTarget) -> some View {
        let avg = average(target)
        let cap = TimeInterval(minutes * 60)
        let text: String
        let color: Color
        if avg <= 0 {
            text = "You haven't used this recently."; color = Ink.o(0.45)
        } else if cap < avg {
            text = "About \(Int(((avg - cap) / avg * 100).rounded()))% less than your usual \(Fmt.duration(avg))."; color = Category.connect.color
        } else {
            text = "More than your usual \(Fmt.duration(avg)), so it will rarely kick in."; color = Category.social.color
        }
        return Label(text, systemImage: cap < avg ? "arrow.down.right" : "info.circle")
            .font(.system(size: 11.5)).foregroundStyle(color)
    }
}

struct LimitRow: View {
    var limit: AppLimit
    @State private var tools = ToolsStore.shared

    var body: some View {
        let used = tools.usage(for: limit.target)
        let cap = tools.allowance(for: limit)
        let frac = cap > 0 ? used / cap : 0
        let over = frac >= 1
        let tint: Color = over ? Category.play.color : (frac >= 0.8 ? Category.social.color : Theme.current.accent)
        HStack(spacing: 12) {
            Group {
                switch limit.target {
                case .app(let id): AppIcon(id: id, size: 30)
                case .category(let c): Image(systemName: c.symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(c.color)
                        .frame(width: 30, height: 30).background(Circle().fill(c.color.opacity(0.15)))
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(tools.title(for: limit.target)).font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.c)
                    Text("\(Fmt.duration(used)) of \(Fmt.duration(cap))\(cap > TimeInterval(limit.minutes * 60) ? ", extended" : "")")
                        .font(.system(size: 11.5)).foregroundStyle(Ink.o(0.5)).monospacedDigit()
                    Spacer()
                    Text(!limit.enabled ? "Paused" : (over ? "Over by \(Fmt.duration(used - cap))" : "\(Fmt.duration(cap - used)) left"))
                        .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(over && limit.enabled ? Category.play.color : Ink.o(0.8)).monospacedDigit()
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Ink.o(0.07))
                        Capsule().fill(tint).frame(width: max(4, g.size.width * CGFloat(min(frac, 1))))
                    }
                }
                .frame(height: 5)
            }
            if over && limit.enabled {
                Button("+15 min") { tools.extendLimit(limit.id) }.softButton(compact: true)
            }
            Menu {
                Menu("Daily limit") {
                    ForEach(LimitComposer.presets + [300, 360], id: \.self) { m in
                        Toggle(Fmt.duration(TimeInterval(m * 60)), isOn: Binding(get: { m == limit.minutes }, set: { _ in tools.setMinutes(limit.id, m) }))
                    }
                }
                Toggle("Hide when time's up", isOn: Binding(get: { limit.hides }, set: { tools.setHides(limit.id, $0) }))
                Divider()
                Button(limit.enabled ? "Pause" : "Resume", systemImage: limit.enabled ? "pause" : "play") {
                    if let i = tools.settings.limits.firstIndex(where: { $0.id == limit.id }) { tools.settings.limits[i].enabled.toggle() }
                }
                Button("Remove", systemImage: "trash", role: .destructive) { withAnimation(.smooth) { tools.removeLimit(limit.id) } }
            } label: { Image(systemName: "ellipsis") }
                .menuStyle(.button).softButton(compact: true).menuIndicator(.hidden).fixedSize()
                .help("Change, pause or remove this limit")
                .accessibilityLabel("Options for \(tools.title(for: limit.target))")
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Ink.o(0.035)))
        .opacity(limit.enabled ? 1 : 0.55)
    }
}

// MARK: - Reminders

struct RemindersCard: View {
    @State private var tools = ToolsStore.shared

    var body: some View {
        let t = Theme.current
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                CardHeader(title: "Reminders", symbol: "bell")
                CardGear(label: "Reminder settings") { settings }
            }
            toggle("Take a break", breakStatus, t, Binding(get: { tools.settings.breakEnabled }, set: { tools.settings.breakEnabled = $0; if $0 { tools.requestNotifications() } }))
            toggle("Wind down", bedtimeStatus, t, Binding(get: { tools.settings.bedtimeEnabled }, set: { tools.settings.bedtimeEnabled = $0; if $0 { tools.requestNotifications() } }))
            // Only worth the space when something is wrong; the test button is in the settings.
            if tools.notificationsAllowed != true {
                Divider().overlay(Ink.o(0.08))
                NotificationStatusRow()
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .glassCard()
    }

    private func toggle(_ title: String, _ note: String, _ t: Theme, _ on: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.c)
                Text(note).font(.system(size: 11.5)).foregroundStyle(Ink.o(0.5))
            }
            Spacer()
            Toggle(title, isOn: on).labelsHidden().toggleStyle(.switch).tint(t.accent).controlSize(.small)
        }
    }

    @ViewBuilder private var settings: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Remind me to take a break every").font(.system(size: 11.5, weight: .medium)).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                ForEach([20, 30, 45, 60, 90], id: \.self) { m in
                    Button("\(m)m") { tools.settings.breakInterval = m }
                        .softButton(compact: true, selected: tools.settings.breakInterval == m)
                }
            }
        }
        DatePicker("Wind down at", selection: Binding(get: {
            Calendar.current.date(bySettingHour: tools.settings.bedtimeHour, minute: tools.settings.bedtimeMinute, second: 0, of: Date())!
        }, set: { d in
            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
            tools.settings.bedtimeHour = c.hour ?? 23; tools.settings.bedtimeMinute = c.minute ?? 0
        }), displayedComponents: .hourAndMinute)
        .font(.system(size: 12.5))
        if tools.notificationsAllowed == true {
            Divider().opacity(0.4)
            Button("Send a test notification") { tools.sendTestNotification() }.softButton(compact: true)
        }
    }

    private var breakStatus: String {
        guard tools.settings.breakEnabled else { return "After a long stretch without a pause" }
        if let next = tools.nextBreakIn { return "Every \(tools.settings.breakInterval)m · next in \(Fmt.duration(next))" }
        return "Every \(tools.settings.breakInterval)m · waiting for activity"
    }

    private var bedtimeStatus: String {
        let at = Calendar.current.date(bySettingHour: tools.settings.bedtimeHour, minute: tools.settings.bedtimeMinute, second: 0, of: Date()).map(Fmt.time) ?? ""
        return "If you're still on screen after \(at)"
    }
}

// MARK: - Export

struct ExportCard: View {
    @State private var tools = ToolsStore.shared
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "Reports", symbol: "square.and.arrow.up")
            Text("A summary to paste into a journal or standup, or every hour as a spreadsheet.")
                .font(.system(size: 12.5)).foregroundStyle(Ink.o(0.6))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button {
                    tools.copySummary(); copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { copied = false }
                } label: { Label(copied ? "Copied" : "Copy summary", systemImage: copied ? "checkmark" : "doc.on.doc") }
                    .softButton()
                Menu {
                    Button("This day") { tools.exportCSV(week: false) }
                    Button("Last 7 days") { tools.exportCSV(week: true) }
                } label: { Label("Export CSV", systemImage: "tablecells") }
                    .menuStyle(.button).softButton().fixedSize()
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .glassCard()
    }
}
