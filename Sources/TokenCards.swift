import SwiftUI

// MARK: - Hero: tokens for the selected day

/// The day's token use across every AI tool, what it was made of, and the last seven days by tool.
struct TokenHeroCard: View {
    @Environment(UsageStore.self) private var store
    @Environment(\.narrowLayout) private var narrow
    @State private var tokens = TokenStore.shared
    @State private var hoverDay: Int?

    var body: some View {
        let t = Theme.current
        let day = tokens.totals(on: store.selectedDay)
        let week = tokens.week(endingOn: store.selectedDay)
        let weekTotal = tokens.weekTotals(endingOn: store.selectedDay)
        VStack(alignment: .leading, spacing: 16) {
            CardHeader(title: "Tokens", symbol: "number",
                       trailing: tokens.scanning && tokens.lastScan == nil ? "reading logs…" : (store.isToday ? "today" : store.dateTitle.lowercased()))
            if tokens.lastScan != nil && tokens.harnesses.isEmpty {
                empty
            } else {
                let layout = narrow ? AnyLayout(VStackLayout(alignment: .leading, spacing: 22)) : AnyLayout(HStackLayout(alignment: .top, spacing: 30))
                layout {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(Fmt.tokens(day.total))
                                .font(.system(size: 54, weight: .light, design: t.numeralDesign)).foregroundStyle(Ink.c)
                                .contentTransition(.numericText())
                            Text("tokens").font(.system(size: 14, weight: .medium)).foregroundStyle(Ink.o(0.55))
                            if day.cost > 0 { CostTag(totals: day) }
                        }
                        Text("\(day.requests) requests · \(Fmt.tokens(day.output)) written by the models · \(Int((day.cacheHit * 100).rounded()))% of prompts served from cache")
                            .font(.system(size: 11.5)).foregroundStyle(Ink.o(0.6))
                            .fixedSize(horizontal: false, vertical: true)
                        composition(day)
                        FlowRow(spacing: 8) {
                            // Only the tools used that day. They wrap when there's no room.
                            ForEach(tokens.harnesses.filter { tokens.totals(on: store.selectedDay, $0).total > 0 }, id: \.self) { h in
                                let v = tokens.totals(on: store.selectedDay, h)
                                HStack(spacing: 6) {
                                    Circle().fill(h.color).frame(width: 7, height: 7)
                                    Text(h.name).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Ink.o(0.8))
                                    Text(Fmt.tokens(v.total)).font(.system(size: 11.5, weight: .semibold, design: t.numeralDesign)).monospacedDigit()
                                        .foregroundStyle(Ink.c)
                                }
                                .lineLimit(1).fixedSize()
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(Capsule().fill(h.color.opacity(0.12)))
                            }
                        }
                        if store.isToday { BudgetBar(today: day) }
                        if let plan = tokens.plan { PlanGauge(plan: plan) }
                    }
                    .frame(maxWidth: 440, alignment: .leading)
                    weekChart(week, total: weekTotal)
                }
            }
        }
        .glassCard(padding: 22)
        .animation(.smooth, value: day.total)
    }

    /// One bar split into new input, cache reads, cache writes and output.
    private func composition(_ d: TokenTotals) -> some View {
        let parts: [(String, Int, Color)] = [
            ("New input", d.input, Category.develop.color),
            ("Cache reads", d.cacheRead, Category.work.color.opacity(0.55)),
            ("Cache writes", d.cacheWrite, Category.create.color),
            ("Output", d.output, Category.ai.color)]
        let total = max(d.total, 1)
        return VStack(alignment: .leading, spacing: 7) {
            GeometryReader { g in
                HStack(spacing: 2) {
                    ForEach(parts, id: \.0) { p in
                        if p.1 > 0 {
                            Capsule().fill(p.2).frame(width: max(3, (g.size.width - 6) * CGFloat(p.1) / CGFloat(total)))
                        }
                    }
                }
            }
            .frame(height: 8)
            FlowRow(spacing: 12) {
                ForEach(parts, id: \.0) { p in
                    HStack(spacing: 4) {
                        Circle().fill(p.2).frame(width: 6, height: 6)
                        Text("\(p.0) \(Fmt.tokens(p.1))").font(.system(size: 10.5)).foregroundStyle(Ink.o(0.6)).monospacedDigit()
                    }
                    .lineLimit(1).fixedSize()
                }
            }
        }
        .help("Cache reads are prompt text the model has seen before. They're re-sent with every turn, so they dominate the total but cost a fraction of new input.")
    }

    private func weekChart(_ week: [(day: Date, per: [AIHarness: TokenTotals])], total: TokenTotals) -> some View {
        let maxV = max(week.map { $0.per.values.reduce(0) { $0 + $1.total } }.max() ?? 1, 1)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Last 7 days").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Ink.o(0.45))
                Spacer()
                Text(hoverDay.map { i in "\(week[i].day.formatted(.dateTime.weekday(.wide))): \(Fmt.tokens(week[i].per.values.reduce(0) { $0 + $1.total }))" }
                     ?? "\(Fmt.tokens(total.total))\(total.cost > 0 ? " · about \(Fmt.usd(total.cost))" : "") · \(total.requests) requests")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.o(0.6)).monospacedDigit()
            }
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(Array(week.enumerated()), id: \.offset) { i, d in
                    let sum = d.per.values.reduce(0) { $0 + $1.total }
                    let selected = Calendar.current.isDate(d.day, inSameDayAs: store.selectedDay)
                    VStack(spacing: 6) {
                        GeometryReader { g in
                            VStack(spacing: 1.5) {
                                Spacer(minLength: 0)
                                ForEach(AIHarness.allCases.reversed(), id: \.self) { h in
                                    if let v = d.per[h], v.total > 0 {
                                        Rectangle().fill(h.color)
                                            .frame(height: max(2, g.size.height * CGFloat(v.total) / CGFloat(maxV) - 1.5))
                                    }
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                            .opacity(hoverDay == nil || hoverDay == i ? 1 : 0.55)
                        }
                        Text(d.day.formatted(.dateTime.weekday(.narrow)))
                            .font(.system(size: 10.5, weight: selected ? .bold : .medium))
                            .foregroundStyle(selected ? Ink.c : Ink.o(0.45))
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                    .onHover { hoverDay = $0 ? i : (hoverDay == i ? nil : hoverDay) }
                    .onTapGesture { withAnimation(.smooth) { store.selectedDay = d.day } }
                    .help(sum > 0 ? "Show \(d.day.formatted(.dateTime.weekday(.wide)))" : "No AI use logged")
                }
            }
            .frame(height: 150)
        }
        .frame(maxWidth: .infinity)
    }

    private var empty: some View {
        HStack(spacing: 14) {
            Image(systemName: "number.circle").font(.system(size: 28)).foregroundStyle(Theme.current.accent)
            VStack(alignment: .leading, spacing: 4) {
                Text("No AI coding tools with local token logs yet").font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.c)
                Text("Daybench reads the logs that Claude Code, Codex, Antigravity and Copilot CLI keep on this Mac. Use one and its tokens appear here within a few minutes.")
                    .font(.system(size: 11.5)).foregroundStyle(Ink.o(0.6)).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 10)
    }
}

/// "≈ $18" with what it means on hover.
struct CostTag: View {
    var totals: TokenTotals
    var body: some View {
        Text("≈ \(Fmt.usd(totals.cost))").font(.system(size: 15, weight: .semibold, design: Theme.current.numeralDesign)).monospacedDigit()
            .foregroundStyle(Theme.current.accent)
            .help(Self.note(totals))
            .accessibilityLabel("About \(Fmt.usd(totals.cost)) at API prices")
    }
    static func note(_ t: TokenTotals) -> String {
        "What this would cost at public API prices (\(TokenPrice.checked)). It isn't your bill, and a subscription doesn't charge per token."
            + (t.unpriced > 0 ? " \(Fmt.tokens(t.unpriced)) tokens from models without a known price aren't included." : "")
    }
}

/// How much of the Claude plan's 5-hour and weekly allowance is used, from the Claude app's own record.
struct PlanGauge: View {
    var plan: ClaudePlan
    var body: some View {
        HStack(spacing: 14) {
            gauge("5-hour window", plan.fiveHour)
            gauge("This week", plan.week)
            Text("Claude plan, as of \(plan.at.formatted(date: .omitted, time: .shortened))")
                .font(.system(size: 10)).foregroundStyle(Ink.o(0.4))
        }
    }
    private func gauge(_ title: String, _ v: Double) -> some View {
        let c: Color = v >= 0.9 ? Category.play.color : (v >= 0.7 ? Category.social.color : AIHarness.claudeCode.color)
        return HStack(spacing: 6) {
            ZStack {
                Circle().stroke(Ink.o(0.1), lineWidth: 3)
                Circle().trim(from: 0, to: min(v, 1)).stroke(c, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
            }
            .frame(width: 18, height: 18)
            Text("\(title) \(Int((v * 100).rounded()))%").font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.o(0.75))
        }
    }
}

// MARK: - Where the tokens went

/// Projects and models over the last seven days, so heavy sessions are easy to spot.
struct TokenBreakdownCard: View {
    @Environment(UsageStore.self) private var store
    @State private var tokens = TokenStore.shared
    @State private var byModel = false

    var body: some View {
        let t = Theme.current
        let rows: [(String, TokenTotals, AIHarness)] = byModel
            ? tokens.models(endingOn: store.selectedDay).map { ($0.name, $0.totals, $0.h) }
            : tokens.projects(endingOn: store.selectedDay).map { ($0.name, $0.totals, $0.top) }
        let top = max(rows.first?.1.total ?? 1, 1)
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                CardHeader(title: byModel ? "Tokens by model" : "Tokens by project", symbol: byModel ? "cpu" : "folder", trailing: "7 days")
                Picker("", selection: $byModel) {
                    Text("Projects").tag(false)
                    Text("Models").tag(true)
                }
                .pickerStyle(.segmented).tint(Theme.current.accentFill).labelsHidden().fixedSize()
            }
            if rows.isEmpty {
                Text("Nothing logged in the last 7 days.").font(.system(size: 12)).foregroundStyle(Ink.o(0.5)).padding(.vertical, 20)
            }
            VStack(spacing: 10) {
                ForEach(rows, id: \.0) { name, v, h in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 8) {
                            Image(systemName: h.symbol).font(.system(size: 10, weight: .bold)).foregroundStyle(h.color).frame(width: 16)
                            Text(name).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Ink.c).lineLimit(1)
                            Spacer()
                            Text(v.cost > 0 ? Fmt.usd(v.cost) : "\(v.requests) req").font(.system(size: 11)).foregroundStyle(Ink.o(0.5)).monospacedDigit()
                                .help("\(v.requests) requests. \(CostTag.note(v))")
                            Text(Fmt.tokens(v.total)).font(.system(size: 12.5, weight: .semibold, design: t.numeralDesign))
                                .foregroundStyle(Ink.c).monospacedDigit().frame(minWidth: 48, alignment: .trailing)
                        }
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Ink.o(0.06))
                                Capsule().fill(h.color.opacity(0.85)).frame(width: max(4, g.size.width * CGFloat(v.total) / CGFloat(top)))
                            }
                        }
                        .frame(height: 4)
                    }
                }
            }
        }
        .glassCard(padding: 20)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// Per tool: time in the app (from Screen Time) next to the tokens it used, and its busiest hour.
struct TokenToolsCard: View {
    @Environment(UsageStore.self) private var store
    @State private var tokens = TokenStore.shared

    var body: some View {
        let t = Theme.current
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "By tool", symbol: "square.stack.3d.up", trailing: "7 days")
            ForEach(tokens.harnesses, id: \.self) { h in
                let w = tokens.weekTotals(endingOn: store.selectedDay, h)
                HStack(spacing: 12) {
                    Image(systemName: h.symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(h.color)
                        .frame(width: 32, height: 32)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(h.color.opacity(0.15)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(h.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.c)
                        Text("\(w.cost > 0 ? "about \(Fmt.usd(w.cost)) · " : "")\(w.requests) requests · \(Fmt.tokens(w.output)) output · \(Int((w.cacheHit * 100).rounded()))% cached")
                            .font(.system(size: 11)).foregroundStyle(Ink.o(0.55))
                    }
                    Spacer()
                    Text(Fmt.tokens(w.total)).font(.system(size: 17, weight: .medium, design: t.numeralDesign)).foregroundStyle(Ink.c).monospacedDigit()
                }
                .help("From \(h.source)")
            }
            if let peak = tokens.peakHour(on: store.selectedDay) {
                Label("Most output \(store.isToday ? "today" : "that day") came around \(Fmt.hour(peak.hour)): \(Fmt.tokens(peak.tokens)) tokens written.",
                      systemImage: "flame")
                    .font(.system(size: 11.5)).foregroundStyle(Ink.o(0.6))
                    .padding(.top, 2)
            }
            Text("Read from each tool's own logs on this Mac. Nothing is sent anywhere.")
                .font(.system(size: 10.5)).foregroundStyle(Ink.o(0.4))
        }
        .glassCard(padding: 20)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}
