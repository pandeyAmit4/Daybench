import SwiftUI

// MARK: - Shared chrome

struct CardHeader: View {
    var title: String
    var symbol: String
    var trailing: String? = nil
    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
            Text(title).font(.system(size: 13, weight: .semibold))
            Spacer()
            if let trailing {
                Text(trailing).font(.system(size: 11, weight: .medium, design: Theme.current.numeralDesign)).foregroundStyle(Ink.o(0.45))
            }
        }
        .foregroundStyle(Ink.o(0.55))
    }
}

// MARK: - Focus

struct FocusRing: View {
    var score: Double
    var size: CGFloat = 96
    @State private var shown: Double = 0

    var body: some View {
        ZStack {
            Circle().stroke(Ink.o(0.08), lineWidth: 10)
            Circle()
                .trim(from: 0, to: shown / 100)
                .stroke(Theme.current.accent, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: -2) {
                Text("\(Int(shown.rounded()))")
                    .font(.system(size: size * 0.36, weight: .regular, design: Theme.current.numeralDesign))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text("score").font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.o(0.45))
            }
            .foregroundStyle(Ink.c)
        }
        .frame(width: size, height: size)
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
    var title = "Where the time went"

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: title, symbol: "chart.bar.fill")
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
                        Text(app.category.title).font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.o(0.55))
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

// MARK: - Insights

struct InsightsCard: View {
    var insights: [Insight]
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Worth knowing", symbol: "lightbulb")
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
