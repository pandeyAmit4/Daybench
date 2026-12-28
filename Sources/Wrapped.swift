import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// "Your week, wrapped": a portrait card you can copy, save or share.
/// Drawn without glass so it renders identically to an image. Shows app names but never project names.
struct WrappedStats {
    var range: String
    var total: TimeInterval
    var dailyAverage: TimeInterval
    var focus: Int
    var deep: TimeInterval
    var longest: TimeInterval
    var longestDay: String
    var topApps: [(String, TimeInterval)]
    var categories: [(Category, TimeInterval)]
    var tokens: Int
    var topAI: String?
    var busiestDay: String
    var personality: (String, String)

    @MainActor static func current() -> WrappedStats {
        let store = UsageStore.shared
        let week = store.week.filter { $0.total > 0 }
        let total = week.reduce(0) { $0 + $1.total }
        let days = max(1, week.count)
        // Weighted by hours, the same way the Week page does it, so both show one number.
        let focus = total > 0 ? Int((week.reduce(0) { $0 + $1.focusScore * $1.total } / total).rounded()) : 0
        let longestDay = week.max { $0.longestFocus < $1.longestFocus }
        let busiest = week.max { $0.total < $1.total }
        var cats: [Category: TimeInterval] = [:]
        for d in week { for (c, s) in d.categories { cats[c, default: 0] += s } }
        let catList = cats.sorted { $0.value > $1.value }.map { ($0.key, $0.value) }
        let tokens = TokenStore.shared.weekTotals(endingOn: store.selectedDay)
        let topAI = AIHarness.allCases.max { TokenStore.shared.weekTotals(endingOn: store.selectedDay, $0).total < TokenStore.shared.weekTotals(endingOn: store.selectedDay, $1).total }
        let first = store.week.first?.day ?? store.selectedDay
        let last = store.week.last?.day ?? store.selectedDay
        let df = Date.FormatStyle().day().month(.abbreviated)
        return WrappedStats(
            range: "\(first.formatted(df)) – \(last.formatted(df))",
            total: total, dailyAverage: total / Double(days), focus: focus,
            deep: week.reduce(0) { $0 + $1.deepTime },
            longest: longestDay?.longestFocus ?? 0,
            longestDay: longestDay?.day.formatted(.dateTime.weekday(.wide)) ?? "",
            topApps: store.weekApps.prefix(3).map { (AppCatalog.shared.name(for: $0.bundleID), $0.seconds) },
            categories: Array(catList.prefix(5)),
            tokens: tokens.total,
            topAI: tokens.total > 0 ? topAI?.name : nil,
            busiestDay: busiest?.day.formatted(.dateTime.weekday(.wide)) ?? "",
            personality: personality(focus: focus, cats: catList, tokens: tokens.total))
    }

    private static func personality(focus: Int, cats: [(Category, TimeInterval)], tokens: Int) -> (String, String) {
        let top = cats.first?.0
        if tokens > 500_000_000 { return ("The AI Whisperer", "Half a billion tokens. Your agents never sleep.") }
        if focus >= 70 { return ("The Deep Diver", "Long, quiet stretches of real work.") }
        if top == .develop || top == .create || top == .ai { return ("The Builder", "Most of your week went into making things.") }
        if top == .connect { return ("The Connector", "Meetings, messages, and keeping everyone in sync.") }
        if top == .browse { return ("The Explorer", "A week of tabs, research and rabbit holes.") }
        if focus < 40 { return ("The Juggler", "A hundred things at once, and you kept them all in the air.") }
        return ("The Steady One", "A balanced week of work and everything else.")
    }
}

struct WrappedCard: View {
    static let size = CGSize(width: 540, height: 760)
    var s: WrappedStats
    var theme: Theme

    /// The card is always dark, so it uses the dark look's colors in the light one.
    static var theme: Theme { Theme.current.isLight ? .dark : Theme.current }

    var body: some View {
        let accent = theme.accent
        ZStack {
            background
            VStack(alignment: .leading, spacing: 22) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("My week, wrapped").font(.system(size: 17, weight: .bold)).foregroundStyle(accent)
                        Text(s.range).font(.system(size: 15, weight: .medium)).foregroundStyle(.white.opacity(0.6))
                    }
                    Spacer()
                    DaybenchMark().frame(width: 44, height: 44)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(s.personality.0).font(.system(size: 40, weight: .bold, design: theme.numeralDesign)).foregroundStyle(.white)
                    Text(s.personality.1).font(.system(size: 16)).foregroundStyle(.white.opacity(0.7))
                }

                HStack(spacing: 14) {
                    tile(Fmt.duration(s.total), "screen time", "\(Fmt.duration(s.dailyAverage)) a day")
                    tile("\(s.focus)", "focus score", "\(Fmt.duration(s.deep)) deep work")
                }
                HStack(spacing: 14) {
                    tile(Fmt.duration(s.longest), "longest streak", s.longestDay.isEmpty ? " " : "on \(s.longestDay)")
                    if s.tokens > 0 {
                        tile(Fmt.tokens(s.tokens), "AI tokens", s.topAI.map { "mostly \($0)" } ?? " ")
                    } else {
                        tile(s.busiestDay, "busiest day", " ")
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Top apps").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white.opacity(0.5))
                    ForEach(Array(s.topApps.enumerated()), id: \.offset) { i, a in
                        HStack(spacing: 12) {
                            Text("\(i + 1)").font(.system(size: 22, weight: .bold, design: theme.numeralDesign)).foregroundStyle(accent).frame(width: 24)
                            Text(a.0).font(.system(size: 18, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                            Spacer()
                            Text(Fmt.duration(a.1)).font(.system(size: 16, weight: .medium)).monospacedDigit().foregroundStyle(.white.opacity(0.7))
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    GeometryReader { g in
                        let total = max(1, s.categories.reduce(0) { $0 + $1.1 })
                        HStack(spacing: 3) {
                            ForEach(s.categories, id: \.0) { c, v in
                                Capsule().fill(theme.color(c)).frame(width: max(6, (g.size.width - 12) * v / total))
                            }
                        }
                    }
                    .frame(height: 12)
                    HStack(spacing: 14) {
                        ForEach(s.categories.prefix(4), id: \.0) { c, _ in
                            HStack(spacing: 5) {
                                Circle().fill(theme.color(c)).frame(width: 8, height: 8)
                                Text(c.title).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.7))
                            }
                        }
                    }
                }

                Spacer(minLength: 0)
                HStack {
                    Text("\(Brand.name) · \(Brand.tagline)").font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.45))
                    Spacer()
                    Text("Free & open source").font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.45))
                }
            }
            .padding(36)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder
    private var background: some View {
        if theme.stars { sky } else { theme.base }
    }

    private var sky: some View {
        ZStack {
            Color(red: 0.03, green: 0.03, blue: 0.07)
            RadialGradient(colors: [theme.glows[0].opacity(0.55), .clear], center: .topTrailing, startRadius: 10, endRadius: 520)
            RadialGradient(colors: [theme.glows[min(1, theme.glows.count - 1)].opacity(0.45), .clear], center: .bottomLeading, startRadius: 10, endRadius: 560)
            Canvas { ctx, size in
                var rng = SampleData.RNG(state: 99)
                for _ in 0..<160 {
                    let p = CGPoint(x: rng.next() * size.width, y: rng.next() * size.height)
                    let r = CGFloat(rng.range(0.4, 1.6))
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x, y: p.y, width: r, height: r)), with: .color(.white.opacity(rng.range(0.2, 0.8))))
                }
            }
        }
    }

    private func tile(_ value: String, _ caption: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.system(size: 30, weight: .bold, design: theme.numeralDesign)).foregroundStyle(.white).monospacedDigit()
                .minimumScaleFactor(0.6).lineLimit(1)
            Text(caption).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.55))
            Text(note).font(.system(size: 12)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.white.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.1)))
    }
}

struct WrappedOverlay: View {
    @Environment(UsageStore.self) private var store
    @State private var stats = WrappedStats.current()
    @State private var image: NSImage?

    var body: some View {
        let card = WrappedCard(s: stats, theme: WrappedCard.theme)
        ZStack {
            Rectangle().fill(.ultraThinMaterial).opacity(0.6).overlay(Color.black.opacity(0.45)).ignoresSafeArea()
                .onTapGesture { close() }
            GeometryReader { geo in
                // Smaller in a small window, so the card and the buttons beside it always fit.
                let full = WrappedCard.size
                let scale = max(0.3, min(1, (geo.size.width - 270 - 28 - 40) / full.width, (geo.size.height - 40) / full.height))
                HStack(alignment: .center, spacing: 28) {
                    card.scaleEffect(scale).frame(width: full.width * scale, height: full.height * scale)
                        .shadow(color: .black.opacity(0.5), radius: 40, y: 20)
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Your week, wrapped").font(.system(size: 24, weight: .semibold))
                        Text("Share it anywhere. App names are included; project names and anything private are not.")
                            .font(.system(size: 12.5)).foregroundStyle(Ink.o(0.6)).fixedSize(horizontal: false, vertical: true)
                        if let img = image {
                            ShareLink(item: Image(nsImage: img), preview: SharePreview("My week on \(Brand.name)", image: Image(nsImage: img))) {
                                Label("Share…", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                            }
                            .accentButton()
                            Button { copy(img) } label: { Label("Copy Image", systemImage: "doc.on.doc").frame(maxWidth: .infinity) }
                                .softButton()
                            Button { save(img) } label: { Label("Save PNG…", systemImage: "arrow.down.circle").frame(maxWidth: .infinity) }
                                .softButton()
                        }
                        Spacer().frame(height: 10)
                        Button("Close") { close() }.softButton().keyboardShortcut(.cancelAction)
                    }
                    .padding(22)
                    .frame(width: 270)
                    .background {
                        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
                        if Surface.glassCards {
                            Color.clear.glassEffect(.regular.tint(Theme.current.base.opacity(0.5)), in: shape)
                                .overlay(Surface.highContrast ? shape.strokeBorder(Theme.current.borderStroke, lineWidth: Theme.current.borderWidth) : nil)
                        } else {
                            shape.fill(Theme.current.solidFill)
                                .overlay(shape.strokeBorder(Theme.current.borderStroke, lineWidth: Theme.current.borderWidth))
                        }
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .background(Color.clear.contentShape(Rectangle()).onTapGesture { close() })
            }
        }
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
        .task { image = render(WrappedCard(s: stats, theme: WrappedCard.theme)) }
    }

    private func close() { withAnimation(.smooth) { store.showWrapped = false } }

    @MainActor private func render(_ v: WrappedCard) -> NSImage? {
        let r = ImageRenderer(content: v)
        r.scale = 2
        return r.nsImage
    }

    private func copy(_ img: NSImage) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([img])
        Toast.shared.show("Copied. Paste it anywhere.")
    }

    private func save(_ img: NSImage) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "My week on \(Brand.name).png"
        guard panel.runModal() == .OK, let url = panel.url,
              let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: url)
        Toast.shared.show("Saved")
    }
}
