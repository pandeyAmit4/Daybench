import SwiftUI

struct StackScreen: View {
    @State private var stack = StackStore.shared

    var body: some View {
        VStack(spacing: 18) {
            TokenHeroCard()
            if !AgentWatch.shared.current.isEmpty { AgentsCard() }
            if TokenStore.shared.burn.active || TokenStore.shared.burn.windowStart != nil {
                BurnMeterView(compact: false).glassCard()
            }
            HStack(alignment: .top, spacing: 18) {
                TokenToolsCard()
                TokenBreakdownCard()
            }
            .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: 18) {
                LoopCard()
                WorkspacesCard().frame(width: 420)
            }
            .frame(height: 262)
            HStack(alignment: .top, spacing: 18) {
                StackListCard(kind: .ai)
                StackListCard(kind: .ide)
            }
            .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: 18) {
                SubscriptionCard()
                MemoryCard()
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .onAppear { stack.discover(); stack.startMonitoring(); TokenStore.shared.refresh() }
        .onDisappear { stack.stopMonitoring() }
    }
}

// MARK: - AI ↔ IDE loop

struct LoopCard: View {
    @Environment(UsageStore.self) private var store
    @State private var stack = StackStore.shared

    var body: some View {
        let h = stack.handoffs(for: store.day)
        let t = Theme.current
        let total = max(h.aiTime + h.ideTime, 1)
        let catalog = AppCatalog.shared
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "AI ↔ Code loop", symbol: "arrow.triangle.2.circlepath", trailing: store.isToday ? "today" : store.dateTitle.lowercased())
            HStack(alignment: .top, spacing: 26) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(h.precise ? "\(h.handoffs)" : "\(h.pairedHours)")
                            .font(.system(size: 54, weight: .light, design: t.numeralDesign)).foregroundStyle(Ink.c)
                            .contentTransition(.numericText())
                        Text(h.precise ? "handoffs" : "paired hours").font(.system(size: 14, weight: .medium)).foregroundStyle(Ink.o(0.55))
                    }
                    Text(h.precise ? "Times you jumped between an AI assistant and your editor within two minutes."
                                   : "Hours where you used both an AI assistant and an editor. Exact handoffs need session-level data (live tracking).")
                        .font(.system(size: 11.5)).foregroundStyle(Ink.o(0.55))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 260, alignment: .leading)
                    GeometryReader { g in
                        HStack(spacing: 3) {
                            Capsule().fill(Category.ai.color).frame(width: max(4, (g.size.width - 3) * CGFloat(h.aiTime / total)))
                            Capsule().fill(Category.develop.color)
                        }
                    }
                    .frame(width: 260, height: 8)
                    HStack(spacing: 14) {
                        legend(Category.ai.color, "AI", h.aiTime)
                        legend(Category.develop.color, "Editors & tools", h.ideTime)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        StatTile(symbol: "chevron.left.forwardslash.chevron.right", title: "Coding between prompts",
                                 value: h.medianIDEStint.map(Fmt.duration) ?? "–", tint: Category.develop.color)
                        StatTile(symbol: "sparkles", title: "Per AI visit", value: h.medianAIStint.map(Fmt.duration) ?? "–", tint: Category.ai.color)
                    }
                    if !h.topPairs.isEmpty {
                        Text("MOST-USED PAIRS").font(.system(size: 9.5, weight: .bold)).tracking(1.3).foregroundStyle(Ink.o(0.45))
                        ForEach(Array(h.topPairs.enumerated()), id: \.offset) { _, p in
                            HStack(spacing: 6) {
                                AppIcon(id: p.ai, size: 18)
                                Text(catalog.name(for: p.ai)).font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.c)
                                Image(systemName: "arrow.left.arrow.right").font(.system(size: 9, weight: .bold)).foregroundStyle(Ink.o(0.4))
                                AppIcon(id: p.ide, size: 18)
                                Text(catalog.name(for: p.ide)).font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.c)
                                Spacer()
                                Text("×\(p.count)").font(.system(size: 12, weight: .semibold, design: t.numeralDesign)).foregroundStyle(Ink.o(0.7))
                            }
                        }
                    }
                    if let tip = tip(h) {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "lightbulb").foregroundStyle(t.accent)
                            Text(tip).font(.system(size: 11.5)).foregroundStyle(Ink.o(0.75)).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .glassCard(padding: 20)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func legend(_ c: Color, _ label: String, _ v: TimeInterval) -> some View {
        HStack(spacing: 5) {
            Circle().fill(c).frame(width: 7, height: 7)
            Text(label).font(.system(size: 11)).foregroundStyle(Ink.o(0.6))
            Text(Fmt.duration(v)).font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.c)
        }
    }

    private func tip(_ h: HandoffStats) -> String? {
        guard h.aiTime + h.ideTime > 10 * 60 else { return nil }
        if let s = h.medianIDEStint {
            if s < 150 { return "Tight loop: you go back to AI about every \(Fmt.duration(s)). Try batching questions or writing a longer spec per prompt." }
            if s > 20 * 60 { return "Long editor stretches between prompts: you use AI as a sounding board, not a crutch." }
        }
        if h.aiTime > h.ideTime * 1.5 { return "More time with assistants than in the editor today. Check whether the chats are turning into shipped code." }
        if h.handoffs > 120 { return "Over \(h.handoffs) handoffs. An AI panel inside your editor could save the window juggling." }
        return nil
    }
}

// MARK: - Workspaces

struct WorkspacesCard: View {
    @State private var stack = StackStore.shared
    @State private var editing = false
    @State private var name = ""
    @State private var picked: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                CardHeader(title: "Workspaces", symbol: "rectangle.3.group")
                Button { withAnimation(.smooth) { editing.toggle(); name = ""; picked = [] } } label: {
                    Label(editing ? "Cancel" : "New", systemImage: editing ? "xmark" : "plus")
                }
                .softButton(compact: true, selected: !editing)
            }
            if editing {
                editor
            } else if stack.workspaces.isEmpty {
                Text("Group the apps you use together, then open them in one click. Focus mode also hides everything else.")
                    .font(.system(size: 12)).foregroundStyle(Ink.o(0.6))
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 8) {
                        ForEach(stack.workspaces) { w in row(w) }
                    }
                }
            }
        }
        .glassCard(padding: 20)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func row(_ w: Workspace) -> some View {
        HStack(spacing: 12) {
            Image(systemName: w.symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.current.accent)
                .frame(width: 32, height: 32).background(Circle().fill(Theme.current.accent.opacity(0.14)))
            VStack(alignment: .leading, spacing: 4) {
                Text(w.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.c)
                HStack(spacing: -4) {
                    ForEach(w.apps, id: \.self) { AppIcon(id: $0, size: 20) }
                }
            }
            Spacer()
            Button("Open") { stack.launch(w, focus: false) }.softButton(compact: true)
            Button { stack.launch(w, focus: true) } label: { Label("Focus", systemImage: "scope") }
                .accentButton(compact: true)
                .help("Open these apps and hide everything else")
            Button { withAnimation { stack.workspaces.removeAll { $0.id == w.id } } } label: { Image(systemName: "trash") }
                .buttonStyle(.plain).foregroundStyle(Ink.o(0.35))
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Ink.o(0.035)))
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Workspace name, e.g. Ship the iOS app", text: $name)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .padding(9)
                .background(RoundedRectangle(cornerRadius: 10).fill(Ink.o(0.06)))
            ScrollView(showsIndicators: false) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                    ForEach(stack.apps) { a in
                        let on = picked.contains(a.id)
                        Button {
                            if on { picked.removeAll { $0 == a.id } } else { picked.append(a.id) }
                        } label: {
                            HStack(spacing: 6) { AppIcon(id: a.id, size: 16); Text(a.name).lineLimit(1) }
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .softButton(compact: true, selected: on)
                    }
                }
            }
            .frame(maxHeight: 110)
            HStack {
                Text("\(picked.count) apps").font(.system(size: 11)).foregroundStyle(Ink.o(0.5))
                Spacer()
                Button("Save workspace") {
                    let n = name.trimmingCharacters(in: .whitespaces)
                    stack.workspaces.append(Workspace(name: n.isEmpty ? "Workspace" : n, symbol: "square.stack.3d.up", apps: picked))
                    withAnimation(.smooth) { editing = false }
                }
                .accentButton(compact: true)
                .disabled(picked.isEmpty)
                .opacity(picked.isEmpty ? 0.5 : 1)
            }
        }
    }
}

// MARK: - App lists

struct StackListCard: View {
    @Environment(UsageStore.self) private var store
    @State private var stack = StackStore.shared
    var kind: StackApp.Kind

    var body: some View {
        let list = sorted
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: kind == .ai ? "AI assistants" : "Editors & dev tools",
                       symbol: kind == .ai ? "sparkles" : "chevron.left.forwardslash.chevron.right",
                       trailing: "\(list.filter { stack.running[$0] != nil }.count) running")
            VStack(spacing: 6) {
                ForEach(list, id: \.self) { id in StackRow(id: id) }
                if list.isEmpty {
                    Text(kind == .ai ? "No AI apps found in Applications." : "No editors found in Applications.")
                        .font(.system(size: 12)).foregroundStyle(Ink.o(0.5)).padding(.vertical, 20)
                }
            }
        }
        .glassCard()
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// Installed apps of this kind plus anything of this kind seen in this week's usage.
    private var sorted: [String] {
        var ids = Set(stack.apps(kind).map(\.id))
        for a in store.weekApps where stack.kind(of: a.bundleID) == kind { ids.insert(a.bundleID) }
        let week = Dictionary(uniqueKeysWithValues: store.weekApps.map { ($0.bundleID, $0.seconds) })
        return ids.sorted { a, b in
            let (wa, wb) = (week[a] ?? 0, week[b] ?? 0)
            if wa != wb { return wa > wb }
            let (ra, rb) = (stack.running[a] != nil, stack.running[b] != nil)
            if ra != rb { return ra }
            return AppCatalog.shared.name(for: a) < AppCatalog.shared.name(for: b)
        }
    }
}

struct StackRow: View {
    @Environment(UsageStore.self) private var store
    @State private var stack = StackStore.shared
    @State private var hovering = false
    var id: String

    var body: some View {
        let t = Theme.current
        let app = stack.running[id]
        let isRunning = app != nil
        let today = store.day.app(id)?.seconds ?? 0
        HStack(spacing: 11) {
            ZStack(alignment: .bottomTrailing) {
                AppIcon(id: id, size: 32).opacity(isRunning ? 1 : 0.55)
                if isRunning {
                    Circle().fill(Category.connect.color).frame(width: 9, height: 9)
                        .overlay(Circle().stroke(t.base, lineWidth: 2))
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(AppCatalog.shared.name(for: id)).font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.c).lineLimit(1)
                Text(status(app)).font(.system(size: 10.5)).foregroundStyle(Ink.o(0.5)).lineLimit(1)
            }
            Spacer(minLength: 6)
            if let h = store.appHistory[id] {
                MiniBars(values: h, tint: (stack.kind(of: id) == .ai ? Category.ai : Category.develop).color, endDay: store.selectedDay)
                    .frame(width: 84, height: 34)
            }
            Text(today > 0 ? Fmt.duration(today) : "–")
                .font(.system(size: 13, weight: .medium, design: t.numeralDesign)).monospacedDigit()
                .foregroundStyle(Ink.o(today > 0 ? 0.95 : 0.35))
                .frame(width: 54, alignment: .trailing)
            HStack(spacing: 4) {
                iconButton(isRunning ? "arrow.up.forward.app" : "play.fill", isRunning ? "Bring to front" : "Launch") { stack.open(id) }
                if isRunning {
                    iconButton("eye.slash", "Hide") { stack.hide(id) }
                    iconButton("xmark.circle", "Quit") { stack.quit(id) }
                }
            }
            .opacity(hovering ? 1 : 0.55)
            .frame(width: 80, alignment: .trailing)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(hovering ? Ink.o(0.05) : .clear))
        .onHover { hovering = $0 }
    }

    private func status(_ app: NSRunningApplication?) -> String {
        guard let app else {
            let days = stack.daysUsed(id)
            return days > 0 ? "Used \(days) of the last 7 days" : "Not running"
        }
        var parts = [app.isHidden ? "Hidden" : (app.isActive ? "In front" : "Running")]
        if let m = stack.memory[id] { parts.append(StackStore.bytes(m)) }
        return parts.joined(separator: " · ")
    }

    private func iconButton(_ symbol: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
                .frame(width: 24, height: 24)
                .background(Circle().fill(Ink.o(0.07)))
                .foregroundStyle(Ink.o(0.85))
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

// MARK: - Subscriptions

struct SubscriptionCard: View {
    @Environment(UsageStore.self) private var store
    @State private var stack = StackStore.shared

    var body: some View {
        let ids = aiIDs
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "AI subscription check", symbol: "creditcard", trailing: "last 7 days")
            if ids.isEmpty {
                Text("No AI assistants found yet.").font(.system(size: 12)).foregroundStyle(Ink.o(0.5))
            }
            ForEach(ids.prefix(5), id: \.self) { id in
                let week = store.weekApps.first { $0.bundleID == id }?.seconds ?? 0
                let days = stack.daysUsed(id)
                let (label, color) = verdict(days: days, week: week)
                HStack(spacing: 10) {
                    AppIcon(id: id, size: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(AppCatalog.shared.name(for: id)).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Ink.c).lineLimit(1)
                        Text("\(Fmt.duration(week)) · \(days)/7 days").font(.system(size: 10.5)).foregroundStyle(Ink.o(0.5))
                    }
                    Spacer()
                    Text(label).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(color)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(color.opacity(0.14)))
                }
            }
            if ids.contains(where: { stack.daysUsed($0) <= 1 }) && ids.count > 1 {
                Text("Paying for an assistant you barely open? Worth a look before the next renewal.")
                    .font(.system(size: 11)).foregroundStyle(Ink.o(0.55)).fixedSize(horizontal: false, vertical: true)
            }
        }
        .glassCard()
    }

    private var aiIDs: [String] {
        var ids = Set(stack.apps(.ai).map(\.id))
        for a in store.weekApps where stack.kind(of: a.bundleID) == .ai { ids.insert(a.bundleID) }
        let week = Dictionary(uniqueKeysWithValues: store.weekApps.map { ($0.bundleID, $0.seconds) })
        return ids.sorted { (week[$0] ?? 0) > (week[$1] ?? 0) }
    }

    private func verdict(days: Int, week: TimeInterval) -> (String, Color) {
        if days >= 5 { return ("Daily driver", Category.connect.color) }
        if days >= 2 { return ("Regular", Theme.current.accent) }
        if days == 1 { return ("Rarely used", Category.social.color) }
        return ("Unused", Category.play.color)
    }
}

// MARK: - Memory

struct MemoryCard: View {
    @Environment(UsageStore.self) private var store
    @State private var stack = StackStore.shared

    var body: some View {
        let total = stack.memory.values.reduce(0, +)
        let idle = stack.idleHeavy(day: store.today)
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Memory", symbol: "memorychip", trailing: total > 0 ? "\(StackStore.bytes(total)) in use" : nil)
            if idle.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle").foregroundStyle(Category.connect.color)
                    Text(total > 0 ? "No heavy app is sitting idle." : "Measuring…").font(.system(size: 12)).foregroundStyle(Ink.o(0.65))
                }
            } else {
                Text("Open but idle, and holding memory:").font(.system(size: 11.5)).foregroundStyle(Ink.o(0.6))
                ForEach(idle.prefix(3), id: \.0) { id, mem, idleFor in
                    HStack(spacing: 10) {
                        AppIcon(id: id, size: 22)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(AppCatalog.shared.name(for: id)).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Ink.c)
                            Text("\(StackStore.bytes(mem)) · idle \(Fmt.duration(idleFor))").font(.system(size: 10.5)).foregroundStyle(Ink.o(0.5))
                        }
                        Spacer()
                        Button("Quit") { stack.quit(id) }.softButton(compact: true)
                    }
                }
            }
        }
        .glassCard()
        .frame(maxHeight: .infinity, alignment: .top)
    }
}
