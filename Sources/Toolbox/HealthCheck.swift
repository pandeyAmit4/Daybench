import SwiftUI
import AppKit
import ServiceManagement

// MARK: - Model

/// One score out of 100 from a handful of checks, each with a plain explanation and a fix.
struct HealthFinding: Identifiable, Hashable {
    enum Level: Int { case good = 0, fair = 1, poor = 2 }
    enum Fix: Hashable { case tool(ToolID), quit(pid_t), none }

    var id: String
    var title: String
    var symbol: String
    var value: String
    var detail: String
    var level: Level
    var weight: Double
    var points: Double        // 0…1 for this check
    var fix: Fix
    var fixTitle: String?
}

struct HealthReport: Codable {
    var date: Date
    var score: Int
}

@MainActor @Observable
final class HealthModel {
    static let shared = HealthModel()
    private(set) var findings: [HealthFinding] = []
    private(set) var running = false
    private(set) var history: [HealthReport] = (try? JSONDecoder().decode([HealthReport].self,
        from: UserDefaults.standard.data(forKey: "health.history") ?? Data())) ?? []

    var score: Int {
        let w = findings.reduce(0) { $0 + $1.weight }
        guard w > 0 else { return 0 }
        return Int((findings.reduce(0) { $0 + $1.points * $1.weight } / w * 100).rounded())
    }

    func run() async {
        running = true
        let f = await Task.detached(priority: .userInitiated) { await HealthChecks.all() }.value
        withAnimation(.smooth) { findings = f }
        running = false
        record()
    }

    private func record() {
        let cal = Calendar.current
        history.removeAll { cal.isDate($0.date, inSameDayAs: Date()) }
        history.append(HealthReport(date: Date(), score: score))
        history = Array(history.suffix(12))
        UserDefaults.standard.set(try? JSONEncoder().encode(history), forKey: "health.history")
    }

    /// Weekly check-up in the background, with a reminder card when something needs attention.
    func weeklyIfDue() {
        guard let last = history.last?.date else {
            Task { await run() }   // first time: note where things stand, without a card
            return
        }
        guard Date().timeIntervalSince(last) >= 7 * 86_400 else { return }
        Task {
            await run()
            let s = score
            let worst = findings.filter { $0.level == .poor }.map(\.title)
            NudgeCenter.shared.post(Nudge(kind: .info,
                title: "Your Mac's weekly check-up: \(s)/100",
                body: worst.isEmpty ? "Everything looks healthy." : "Worth a look: \(worst.joined(separator: ", ")).",
                actions: [NudgeAction(id: "open.health", title: "Open Health Check", primary: true)]),
                systemID: "health.weekly")
        }
    }

    func apply(_ fix: HealthFinding.Fix) {
        switch fix {
        case .tool(let t): ToolboxStore.shared.show(t)
        case .quit(let pid):
            if let app = NSRunningApplication(processIdentifier: pid) { app.terminate() } else { kill(pid, SIGTERM) }
            Toast.shared.show("Asked it to quit")
            Task { try? await Task.sleep(for: .seconds(2)); await run() }
        case .none: break
        }
    }
}

enum HealthChecks {
    static func all() async -> [HealthFinding] {
        [storage(), memory(), cpu(), startup(await StartupScanner.scan()), uptime(), battery()].compactMap { $0 }
    }

    static func storage() -> HealthFinding? {
        let url = URL(fileURLWithPath: "/")
        guard let v = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]),
              let free = v.volumeAvailableCapacityForImportantUsage, let total = v.volumeTotalCapacity, total > 0 else { return nil }
        let frac = Double(free) / Double(total)
        let level: HealthFinding.Level = frac > 0.2 ? .good : (frac > 0.1 ? .fair : .poor)
        let gb = ByteCountFormatter.string(fromByteCount: free, countStyle: .file)
        return HealthFinding(id: "storage", title: "Storage", symbol: "internaldrive.fill",
                             value: "\(gb) free", detail: level == .good ? "Plenty of room." : "macOS slows down and can't update well with under 10–20% free.",
                             level: level, weight: 3, points: min(1, frac / 0.25), fix: level == .good ? .none : .tool(.storage),
                             fixTitle: level == .good ? nil : "Free Up Space")
    }

    static func memory() -> HealthFinding? {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_level", &level, &size, nil, 0) == 0 else { return nil }
        return memory(available: Int(level), pressure: .now())
    }

    /// Judged by the pressure macOS reports, like the Cleaner. The share available alone says little: macOS fills spare memory on purpose.
    static func memory(available: Int, pressure: MemoryModel.Pressure) -> HealthFinding {
        let l: HealthFinding.Level = switch pressure { case .normal: .good; case .high: .fair; case .critical: .poor }
        let detail = switch pressure {
        case .normal: "No memory pressure."
        case .high: "Memory is getting tight, which can slow things down."
        case .critical: "Apps are competing for memory, which slows everything down."
        }
        let points = switch pressure { case .normal: 1.0; case .high: 0.5; case .critical: 0.1 }
        return HealthFinding(id: "memory", title: "Memory", symbol: "memorychip.fill", value: "\(available)% available", detail: detail,
                             level: l, weight: 2, points: points, fix: l == .good ? .none : .tool(.pulse), fixTitle: l == .good ? nil : "See What's Using It")
    }

    static func cpu() -> HealthFinding? {
        // Processes using a lot of CPU right now, excluding Daybench itself.
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-Ao", "pid=,pcpu=,comm=", "-r"]
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        let me = ProcessInfo.processInfo.processIdentifier
        let hogs: [(pid_t, Double, String)] = out.split(separator: "\n").prefix(8).compactMap { line in
            let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard parts.count == 3, let pid = pid_t(parts[0]), let cpu = Double(parts[1]), pid != me, cpu >= 40 else { return nil }
            let name = NSRunningApplication(processIdentifier: pid)?.localizedName ?? (String(parts[2]) as NSString).lastPathComponent
            return (pid, cpu, name)
        }
        guard let top = hogs.first else {
            return HealthFinding(id: "cpu", title: "Background CPU", symbol: "cpu", value: "Quiet",
                                 detail: "Nothing is hogging the processor.", level: .good, weight: 2, points: 1, fix: .none, fixTitle: nil)
        }
        let l: HealthFinding.Level = top.1 >= 90 ? .poor : .fair
        let names = hogs.prefix(3).map { "\($0.2) \(Int($0.1))%" }.joined(separator: ", ")
        let isApp = NSRunningApplication(processIdentifier: top.0) != nil
        return HealthFinding(id: "cpu", title: "Background CPU", symbol: "cpu", value: "\(hogs.count) busy",
                             detail: "\(names). Busy processes drain the battery and make the fans spin.",
                             level: l, weight: 2, points: l == .poor ? 0.2 : 0.6,
                             fix: isApp ? .quit(top.0) : .tool(.pulse), fixTitle: isApp ? "Quit \(top.2)" : "Open System Pulse")
    }

    static func startup(_ items: [StartupItem]) -> HealthFinding? {
        let n = items.filter { $0.on && $0.automatic && !$0.missing }.count
        let l: HealthFinding.Level = n <= 8 ? .good : (n <= 16 ? .fair : .poor)
        return HealthFinding(id: "startup", title: "Startup items", symbol: "power.circle",
                             value: "\(n) start by themselves",
                             detail: l == .good ? "A normal amount of helpers start with your Mac." : "Many helpers start with your Mac. Each one costs memory and slows login.",
                             level: l, weight: 1.5, points: max(0, min(1, 1 - Double(n - 8) / 16)),
                             fix: .tool(.startup), fixTitle: "Review Startup Items")
    }

    static func uptime() -> HealthFinding? {
        var tv = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &tv, &size, nil, 0) == 0 else { return nil }
        let days = Date().timeIntervalSince(Date(timeIntervalSince1970: TimeInterval(tv.tv_sec))) / 86_400
        let l: HealthFinding.Level = days < 7 ? .good : (days < 21 ? .fair : .poor)
        return HealthFinding(id: "uptime", title: "Last restart", symbol: "arrow.clockwise.circle",
                             value: days < 1 ? "Today" : "\(Int(days)) days ago",
                             detail: l == .good ? "Fresh enough." : "A restart clears memory leaks and finishes pending updates. Choose Restart from the Apple menu when it suits you.",
                             level: l, weight: 1, points: max(0, min(1, 1 - (days - 7) / 21)),
                             fix: .none, fixTitle: nil)
    }

    static func battery() -> HealthFinding? {
        guard let b = BatteryInfo.read(), let h = b.health else { return nil }
        let l: HealthFinding.Level = h >= 0.85 ? .good : (h >= 0.8 ? .fair : .poor)
        return HealthFinding(id: "battery", title: "Battery", symbol: "battery.75percent",
                             value: "\(Int(h * 100))% health\(b.cycles.map { " · \($0) cycles" } ?? "")",
                             detail: l == .good ? "Holding its charge well." : "Below 80% Apple considers a battery worn and recommends service.",
                             level: l, weight: 1.5, points: max(0, min(1, (h - 0.7) / 0.2)),
                             fix: .tool(.battery), fixTitle: "Battery Details")
    }
}

// MARK: - View

struct HealthCheckView: View {
    @State private var model = HealthModel.shared

    var body: some View {
        let t = Theme.current
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 28) {
                ZStack {
                    Circle().stroke(Ink.o(0.08), lineWidth: 12)
                    Circle().trim(from: 0, to: CGFloat(model.score) / 100)
                        .stroke(AngularGradient(colors: [Category.play.color, Category.social.color, Category.connect.color], center: .center,
                                                startAngle: .degrees(0), endAngle: .degrees(360 * Double(model.score) / 100)),
                                style: StrokeStyle(lineWidth: 12, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text(model.findings.isEmpty ? "–" : "\(model.score)")
                            .font(.system(size: 44, weight: .semibold, design: t.numeralDesign)).monospacedDigit()
                            .contentTransition(.numericText(value: Double(model.score)))
                        Text("out of 100").font(.system(size: 11)).foregroundStyle(Ink.o(0.5))
                    }
                }
                .frame(width: 150, height: 150)
                .animation(.smooth(duration: 0.8), value: model.score)

                VStack(alignment: .leading, spacing: 8) {
                    Text(verdict).font(.system(size: 20, weight: .semibold))
                    Text("Daybench checks your Mac once a week and tells you if anything needs attention.")
                        .font(.system(size: 12.5)).foregroundStyle(Ink.o(0.6))
                    if model.history.count > 1 { trend }
                    Button { Task { await model.run() } } label: {
                        Label(model.running ? "Checking…" : "Check Again", systemImage: "arrow.clockwise")
                    }
                    .softButton(compact: true)
                    .disabled(model.running)
                }
                Spacer()
            }
            .glassCard()

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(model.findings) { f in card(f) }
            }
        }
        .task { if model.findings.isEmpty { await model.run() } }
    }

    private var verdict: String {
        switch model.score {
        case 85...: "Your Mac is in great shape"
        case 65..<85: "Mostly healthy, a few things to tidy"
        case 1..<65: "Your Mac could use some care"
        default: "Checking your Mac…"
        }
    }

    private var trend: some View {
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(Array(model.history.suffix(8).enumerated()), id: \.offset) { _, r in
                VStack(spacing: 2) {
                    Capsule().fill(color(for: r.score).gradient).frame(width: 10, height: max(4, CGFloat(r.score) * 0.32))
                    Text(r.date.formatted(.dateTime.day())).font(.system(size: 8)).foregroundStyle(Ink.o(0.4))
                }
            }
        }
        .frame(height: 44, alignment: .bottom)
    }

    private func color(for score: Int) -> Color {
        score >= 85 ? Category.connect.color : (score >= 65 ? Category.social.color : Category.play.color)
    }

    private func card(_ f: HealthFinding) -> some View {
        let tint: Color = f.level == .good ? Category.connect.color : (f.level == .fair ? Category.social.color : Category.play.color)
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: f.symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(tint)
                .frame(width: 36, height: 36).background(Circle().fill(tint.opacity(0.15)))
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(f.title).font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Text(f.value).font(.system(size: 12, weight: .medium)).foregroundStyle(tint).monospacedDigit()
                }
                Text(f.detail).font(.system(size: 11.5)).foregroundStyle(Ink.o(0.55)).fixedSize(horizontal: false, vertical: true)
                if let title = f.fixTitle {
                    Button(title) { model.apply(f.fix) }.softButton(compact: true).padding(.top, 2)
                }
            }
        }
        .glassCard(padding: 16)
    }
}
