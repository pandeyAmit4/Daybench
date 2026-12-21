import SwiftUI

/// Live view of AI token spend: how fast tokens are going right now, which sessions are running,
/// where the Claude 5-hour usage window stands, and a warning when a session looks stuck in a loop.
struct BurnSession: Identifiable, Hashable {
    var h: AIHarness
    var project: String
    var tokensPerMinute: Double
    var requests: Int
    var runningFor: TimeInterval      // continuous activity, gaps under 5 minutes
    var id: String { "\(h.rawValue)|\(project)" }
}

struct BurnState {
    var perMinute: Double = 0                      // last 10 minutes, all tools
    var lastHour: [Int] = Array(repeating: 0, count: 60)   // tokens per minute, oldest first
    var sessions: [BurnSession] = []
    var windowStart: Date?                         // Claude 5-hour usage window
    var windowTokens = 0
    var windowRequests = 0
    var runaway: BurnSession?

    var active: Bool { perMinute > 0 }
    var windowEnd: Date? { windowStart?.addingTimeInterval(5 * 3600) }
}

enum BurnMath {
    static let runawayMinutes: TimeInterval = 45 * 60
    static let runawayRequestsPerMinute = 4.0

    static func compute(_ records: [TokenRecord], now: Date = Date()) -> BurnState {
        var s = BurnState()
        let n = now.timeIntervalSince1970
        let recent = records.filter { $0.t > n - 6 * 3600 && $0.t <= n + 60 }.sorted { $0.t < $1.t }

        // Rate and the last-hour strip.
        var tenMin = 0
        for r in recent where r.t > n - 3600 {
            let m = min(59, max(0, 59 - Int((n - r.t) / 60)))
            s.lastHour[m] += r.total
            if r.t > n - 600 { tenMin += r.total }
        }
        s.perMinute = Double(tenMin) / 10

        // Sessions: one per tool and project with activity in the last 10 minutes.
        var groups: [String: [TokenRecord]] = [:]
        for r in recent { groups["\(r.h.rawValue)|\(r.project ?? "No project folder")", default: []].append(r) }
        for (_, rs) in groups {
            guard let last = rs.last, last.t > n - 600 else { continue }
            var start = last.t
            for r in rs.reversed() {
                if start - r.t > 300 { break }
                start = r.t
            }
            let window = rs.filter { $0.t > n - 600 }
            let tpm = Double(window.reduce(0) { $0 + $1.total }) / 10
            let run = BurnSession(h: last.h, project: last.project ?? "No project folder", tokensPerMinute: tpm,
                                  requests: window.count, runningFor: n - start)
            s.sessions.append(run)
            if run.runningFor >= runawayMinutes, Double(run.requests) / 10 >= runawayRequestsPerMinute,
               run.tokensPerMinute > (s.runaway?.tokensPerMinute ?? 0) {
                s.runaway = run
            }
        }
        s.sessions.sort { $0.tokensPerMinute > $1.tokensPerMinute }

        // Claude's usage window: opens on the hour of the first request after the last one ended, lasts 5 hours.
        // Walk a whole day back so a window that opened before the 6-hour slice is anchored correctly.
        let claude = records.filter { $0.h == .claudeCode && $0.t > n - 24 * 3600 && $0.t <= n + 60 }.sorted { $0.t < $1.t }
        var start: Double?
        for r in claude {
            if start == nil || r.t >= start! + 5 * 3600 { start = floor(r.t / 3600) * 3600 }
        }
        if let st = start, n < st + 5 * 3600 {
            s.windowStart = Date(timeIntervalSince1970: st)
            for r in claude where r.t >= st {
                s.windowTokens += r.total
                s.windowRequests += 1
            }
        }
        return s
    }
}

// MARK: - Alerts

@MainActor
enum BurnAlerts {
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "burn.alerts") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "burn.alerts") }
    }
    private static var warned: [String: Date] = [:]

    static func check(_ s: BurnState) {
        guard enabled, let r = s.runaway else { return }
        // Once per run; a new warning only after an hour.
        if let w = warned[r.id], Date().timeIntervalSince(w) < 3600 { return }
        warned[r.id] = Date()
        NudgeCenter.shared.post(Nudge(kind: .info,
            title: "\(r.h.name) has been running nonstop",
            body: "\(Fmt.duration(r.runningFor)) in \(r.project), about \(Fmt.tokens(Int(r.tokensPerMinute))) tokens a minute. Check it isn't stuck in a loop.",
            actions: [NudgeAction(id: "dismiss", title: "OK", primary: true)]),
            systemID: "burn.\(r.id)")
    }
}

// MARK: - Views

/// Menu bar section and AI & Code card.
struct BurnMeterView: View {
    @State private var tokens = TokenStore.shared
    var compact = true

    var body: some View {
        let s = tokens.burn
        let t = Theme.current
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: s.active ? "flame.fill" : "flame")
                    .foregroundStyle(s.active ? Theme.hex(0xFF8A3D) : .secondary)
                    .symbolEffect(.variableColor.iterative, isActive: s.active && !compact)
                Text("AI burn").font(.system(size: 12, weight: .semibold))
                Spacer()
                Text(s.active ? "\(Fmt.tokens(Int(s.perMinute)))/min" : "Idle")
                    .font(.system(size: compact ? 13 : 16, weight: .semibold, design: t.numeralDesign)).monospacedDigit()
                    .foregroundStyle(s.active ? .primary : .secondary)
            }
            BurnStrip(values: s.lastHour).frame(height: compact ? 22 : 40)
            if let end = s.windowEnd, let start = s.windowStart {
                TimelineView(.periodic(from: .now, by: 30)) { tl in
                    let left = max(0, end.timeIntervalSince(tl.date))
                    let frac = min(1, tl.date.timeIntervalSince(start) / (5 * 3600))
                    HStack(spacing: 10) {
                        ZStack {
                            Circle().stroke(Color.secondary.opacity(0.2), lineWidth: 3)
                            Circle().trim(from: 0, to: frac).stroke(AIHarness.claudeCode.color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                        }
                        .frame(width: 22, height: 22)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Claude window resets in \(Fmt.duration(left))").font(.system(size: 11.5, weight: .medium)).monospacedDigit()
                            Text("\(Fmt.tokens(s.windowTokens)) tokens · \(s.windowRequests) requests since \(start.formatted(date: .omitted, time: .shortened))")
                                .font(.system(size: 10.5)).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if let r = s.runaway {
                Label("\(r.h.name) in \(r.project) has run nonstop for \(Fmt.duration(r.runningFor)). Possibly looping.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11)).foregroundStyle(Category.play.color)
            }
            ForEach(s.sessions.prefix(compact ? 3 : 6)) { r in
                HStack(spacing: 8) {
                    Image(systemName: r.h.symbol).font(.system(size: 10, weight: .semibold)).foregroundStyle(r.h.color)
                        .frame(width: 18)
                    Text(r.project).font(.system(size: 11.5)).lineLimit(1)
                    Text(r.h.name).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
                    Spacer()
                    Text("\(Fmt.duration(r.runningFor)) · \(Fmt.tokens(Int(r.tokensPerMinute)))/min")
                        .font(.system(size: 10.5)).monospacedDigit().foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// Last hour of token spend, one bar per minute.
struct BurnStrip: View {
    var values: [Int]
    var body: some View {
        Canvas { ctx, size in
            let peak = Double(max(values.max() ?? 0, 1))
            let w = size.width / CGFloat(max(values.count, 1))
            for (i, v) in values.enumerated() {
                let h = v == 0 ? 1.5 : max(2, size.height * CGFloat(sqrt(Double(v) / peak)))
                let rect = CGRect(x: CGFloat(i) * w + 0.5, y: size.height - h, width: max(1, w - 1), height: h)
                let color = v == 0 ? Color.secondary.opacity(0.18) : Theme.hex(0xFF8A3D).opacity(0.35 + 0.65 * Double(i) / Double(values.count))
                ctx.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(color))
            }
        }
        .accessibilityLabel("Tokens per minute over the last hour")
    }
}
