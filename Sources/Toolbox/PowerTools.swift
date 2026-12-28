import SwiftUI
import Combine
import AppKit
import IOKit
import IOKit.ps
import IOKit.pwr_mgt

// MARK: - Keep Awake

@MainActor @Observable
final class KeepAwake {
    static let shared = KeepAwake()

    private(set) var isOn = false
    private(set) var until: Date?
    private(set) var now = Date()
    private(set) var span: TimeInterval?
    var allowDisplaySleep = UserDefaults.standard.bool(forKey: "awake.allowDisplaySleep") {
        didSet {
            UserDefaults.standard.set(allowDisplaySleep, forKey: "awake.allowDisplaySleep")
            if isOn { let left = remaining; start(seconds: left) }
        }
    }
    private var assertion: IOPMAssertionID = 0
    private var timer: Timer?

    var remaining: TimeInterval? { until.map { max(0, $0.timeIntervalSince(now)) } }

    /// `seconds == nil` keeps the Mac awake until it's turned off.
    func start(seconds: TimeInterval?) {
        release()
        let type = allowDisplaySleep ? kIOPMAssertionTypePreventUserIdleSystemSleep : kIOPMAssertionTypePreventUserIdleDisplaySleep
        var id: IOPMAssertionID = 0
        guard IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "Daybench: Keep Awake" as CFString, &id) == kIOReturnSuccess else { return }
        assertion = id
        isOn = true
        now = Date()
        until = seconds.map { Date().addingTimeInterval($0) }
        if seconds == nil || span == nil || (seconds ?? 0) > (span ?? 0) { span = seconds }
        // The countdown follows the shared timer; this one only makes it end on time.
        if let seconds {
            timer = Timer.scheduledTimer(withTimeInterval: max(0.1, seconds + 0.05), repeats: false) { _ in
                MainActor.assumeIsolated { KeepAwake.shared.tick() }
            }
        }
    }

    func stop() { release(); isOn = false; until = nil; span = nil }
    func stopForRestart() { span = nil }
    func toggle() { isOn ? stop() : start(seconds: nil) }

    static let durations: [(String, TimeInterval)] = [
        ("15 minutes", 900), ("30 minutes", 1800), ("1 hour", 3600),
        ("2 hours", 7200), ("4 hours", 14_400), ("8 hours", 28_800)]

    static var untilMidnight: TimeInterval { untilMidnight(from: Date()) }

    nonisolated static func untilMidnight(from now: Date, calendar cal: Calendar = .current) -> TimeInterval {
        let next = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) ?? cal.startOfDay(for: now).addingTimeInterval(86_400)
        return max(60, next.timeIntervalSince(now))
    }

    private func release() {
        timer?.invalidate(); timer = nil
        if assertion != 0 { IOPMAssertionRelease(assertion); assertion = 0 }
    }

    func tick() {
        now = Date()
        if let u = until, now >= u {
            stop()
            NudgeCenter.shared.post(Nudge(kind: .info, title: "Keep Awake ended", body: "Your Mac can sleep normally again."), systemID: "keepawake.end")
        }
    }
}

struct KeepAwakeView: View {
    @State private var awake = KeepAwake.shared
    private let options: [(String, TimeInterval?)] = [("15 min", 900), ("30 min", 1800), ("1 hour", 3600), ("2 hours", 7200), ("4 hours", 14400), ("Until I turn it off", nil)]

    var body: some View {
        let t = Theme.current
        VStack(spacing: 18) {
            HStack(alignment: .center, spacing: 34) {
                ZStack {
                    Circle().stroke(Ink.o(0.08), lineWidth: 12)
                    if awake.isOn {
                        Circle()
                            .trim(from: 0, to: awake.span.map { CGFloat((awake.remaining ?? 0) / max($0, 1)) } ?? 1)
                            .stroke(ToolID.keepAwake.tint, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    VStack(spacing: 4) {
                        Image(systemName: awake.isOn ? "cup.and.heat.waves.fill" : "moon.zzz.fill")
                            .font(.system(size: 30, weight: .medium))
                            .foregroundStyle(awake.isOn ? ToolID.keepAwake.tint : Ink.o(0.45))
                        Text(awake.isOn ? (awake.remaining.map(Fmt.clock) ?? "∞") : "Off")
                            .font(.system(size: 26, weight: .regular, design: t.numeralDesign)).monospacedDigit()
                            .foregroundStyle(Ink.c).contentTransition(.numericText())
                    }
                }
                .frame(width: 190, height: 190)

                VStack(alignment: .leading, spacing: 14) {
                    Text(awake.isOn ? "Your Mac is staying awake" : "Your Mac sleeps normally")
                        .font(.system(size: 20, weight: .semibold)).foregroundStyle(Ink.c)
                    Text(awake.isOn
                         ? (awake.allowDisplaySleep ? "The screen can still turn off, but the Mac keeps running." : "The screen stays on and the Mac won't go to sleep.")
                         : "Pick how long to keep it awake. It switches back by itself.")
                        .font(.system(size: 13)).foregroundStyle(Ink.o(0.6))
                    FlowRow(spacing: 8) {
                        ForEach(options, id: \.0) { o in
                            Button(o.0) { awake.stopForRestart(); awake.start(seconds: o.1) }
                                .softButton(compact: true)
                        }
                    }
                    if awake.isOn {
                        Button("Let it sleep") { awake.stop() }.accentButton(compact: true)
                    }
                }
                Spacer(minLength: 0)
            }
            .glassCard(padding: 26)

            HStack(alignment: .top, spacing: 18) {
                ToolCard("Options", symbol: "slider.horizontal.3") {
                    SwitchRow(title: "Let the screen turn off", detail: "Good for downloads and builds: the Mac keeps working with the display dark.", isOn: $awake.allowDisplaySleep)
                    InfoRow(label: "Shortcut", value: "⇧⌘A")
                }
                ToolCard("Good to know", symbol: "info.circle") {
                    Text("Closing the lid still puts a MacBook to sleep, unless an external display, keyboard and power are connected. Keeping a Mac awake with the lid closed traps heat, so Daybench doesn't do it.")
                        .font(.system(size: 12)).foregroundStyle(Ink.o(0.6)).fixedSize(horizontal: false, vertical: true)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Wraps children onto new lines when they run out of room.
struct FlowRow: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, widest: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x > 0 && x + sz.width > maxW { y += rowH + spacing; x = 0; rowH = 0 }
            x += sz.width + spacing; rowH = max(rowH, sz.height); widest = max(widest, x - spacing)
        }
        return CGSize(width: min(widest, maxW), height: y + rowH)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x > bounds.minX && x + sz.width > bounds.maxX { y += rowH + spacing; x = bounds.minX; rowH = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            x += sz.width + spacing; rowH = max(rowH, sz.height)
        }
    }
}

// MARK: - Battery

struct BatteryInfo {
    var percent: Int
    var charging: Bool
    var pluggedIn: Bool
    var cycles: Int?
    var designCapacity: Int?
    var maxCapacity: Int?
    var temperatureC: Double?
    var minutesRemaining: Int?
    var adapterWatts: Int?
    var voltage: Double?

    var health: Double? {
        guard let d = designCapacity, let m = maxCapacity, d > 0 else { return nil }
        return min(1.0, Double(m) / Double(d))
    }

    static func read() -> BatteryInfo? {
        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard svc != 0 else { return nil }
        defer { IOObjectRelease(svc) }
        var props: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(svc, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let d = props?.takeRetainedValue() as? [String: Any] else { return nil }
        // Newer macOS versions keep the capacity figures inside "BatteryData".
        let nested = d["BatteryData"] as? [String: Any] ?? [:]
        func int(_ k: String) -> Int? { (d[k] as? NSNumber)?.intValue ?? (nested[k] as? NSNumber)?.intValue }
        let cur = int("CurrentCapacity") ?? 0
        let maxPct = int("MaxCapacity") ?? 100
        let percent = maxPct > 0 && maxPct <= 100 ? Int((Double(cur) / Double(maxPct) * 100).rounded()) : cur
        let time = int("TimeRemaining") ?? int("AvgTimeToEmpty")
        let adapter = d["AdapterDetails"] as? [String: Any]
        return BatteryInfo(
            percent: percent,
            charging: (d["IsCharging"] as? Bool) ?? false,
            pluggedIn: (d["ExternalConnected"] as? Bool) ?? false,
            cycles: int("CycleCount"),
            designCapacity: int("DesignCapacity"),
            maxCapacity: int("NominalChargeCapacity") ?? int("AppleRawMaxCapacity"),
            temperatureC: int("Temperature").map { Double($0) / 100 },
            minutesRemaining: time.flatMap { $0 > 0 && $0 < 6000 ? $0 : nil },
            adapterWatts: (adapter?["Watts"] as? NSNumber)?.intValue,
            voltage: int("Voltage").map { Double($0) / 1000 })
    }
}

struct SleepBlocker: Identifiable, Hashable {
    var pid: Int32
    var process: String
    var kind: String
    var reason: String
    var id: String { "\(pid)-\(kind)-\(reason)" }

    var plainKind: String {
        switch kind {
        case "PreventUserIdleDisplaySleep", "NoDisplaySleepAssertion": "Keeps the screen on"
        case "PreventUserIdleSystemSleep", "NoIdleSleepAssertion": "Keeps the Mac awake"
        case "PreventSystemSleep": "Blocks all sleep"
        case "PreventDiskIdle": "Keeps disks spinning"
        default: kind
        }
    }

    static func load() async -> [SleepBlocker] {
        let out = await Shell.run("/usr/bin/pmset", ["-g", "assertions"]).out
        var list: [SleepBlocker] = []
        let pattern = #/pid (\d+)\(([^)]+)\): \[[^\]]*\] [\d:]+ (\w+) named: "(.*)"/#
        var inOwners = false
        for line in out.split(separator: "\n") {
            if line.contains("Listed by owning process") { inOwners = true; continue }
            if line.contains("Kernel Assertions") { inOwners = false }
            guard inOwners, let m = line.firstMatch(of: pattern) else { continue }
            let kind = String(m.3)
            // powerd always holds this one while the screen is on; it isn't a problem.
            if m.2 == "powerd" && m.4.contains("display is on") { continue }
            guard ["PreventUserIdleDisplaySleep", "PreventUserIdleSystemSleep", "PreventSystemSleep", "NoIdleSleepAssertion", "NoDisplaySleepAssertion"].contains(kind) else { continue }
            list.append(SleepBlocker(pid: Int32(m.1) ?? 0, process: String(m.2), kind: kind, reason: String(m.4)))
        }
        return list
    }
}

struct BatteryView: View {
    @Environment(\.narrowLayout) private var narrow
    @State private var info = BatteryInfo.read()
    @State private var blockers: [SleepBlocker] = []
    @State private var loaded = false
    private let timer = Timer.publish(every: 5, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 18) {
            if let b = info {
                AdaptiveColumns {
                    VStack(alignment: .leading, spacing: 18) {
                        FlowRow(spacing: 20) {
                            BatteryGauge(percent: b.percent, charging: b.charging)
                                .frame(width: narrow ? 120 : 150, height: narrow ? 60 : 74)
                            BigStat(value: "\(b.percent)%", caption: b.charging ? "Charging" : (b.pluggedIn ? "Plugged in, not charging" : "On battery"))
                            if let m = b.minutesRemaining {
                                BigStat(value: Fmt.duration(TimeInterval(m * 60)), caption: b.charging ? "until full" : "left")
                            }
                        }
                        if let h = b.health {
                            let pct = Int((h * 100).rounded())
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("Battery health").font(.system(size: 13, weight: .semibold))
                                    Spacer()
                                    Text("\(pct)%").font(.system(size: 13, weight: .semibold)).monospacedDigit()
                                        .foregroundStyle(pct >= 80 ? Category.connect.color : Category.social.color)
                                }
                                GeometryReader { g in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(Ink.o(0.08))
                                        Capsule().fill(pct >= 80 ? Category.connect.color : Category.social.color).frame(width: g.size.width * h)
                                        Rectangle().fill(Ink.o(0.5)).frame(width: 1.5).offset(x: g.size.width * 0.8)
                                    }
                                }
                                .frame(height: 10)
                                Text(pct >= 80 ? "Normal. Apple considers a battery worn out below 80% of its original capacity."
                                               : "Below 80% of its original capacity. Apple may recommend a battery service.")
                                    .font(.system(size: 11.5)).foregroundStyle(Ink.o(0.55))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassCard(padding: 24)

                    ToolCard("Details", symbol: "list.bullet") {
                        if let c = b.cycles { InfoRow(label: "Charge cycles", value: "\(c)") }
                        if let m = b.maxCapacity, let d = b.designCapacity { InfoRow(label: "Capacity", value: "\(m) of \(d) mAh") }
                        if let t = b.temperatureC { InfoRow(label: "Temperature", value: String(format: "%.1f °C", t)) }
                        if let v = b.voltage { InfoRow(label: "Voltage", value: String(format: "%.2f V", v)) }
                        if let w = b.adapterWatts, b.pluggedIn { InfoRow(label: "Charger", value: "\(w) W") }
                        Button("Charge limit & battery settings…") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension")!)
                        }
                        .softButton(compact: true)
                        .padding(.top, 4)
                    }
                    .frame(width: narrow ? nil : 340)
                }
            } else {
                ToolCard("Battery", symbol: "powerplug") {
                    Text("This Mac has no battery. The sleep check below still works.").font(.system(size: 13)).foregroundStyle(Ink.o(0.6))
                }
            }

            ToolCard("What's keeping your Mac awake", symbol: "moon.zzz", accessory: {
                Button { Task { blockers = await SleepBlocker.load() } } label: { Image(systemName: "arrow.clockwise") }
                    .softButton(compact: true)
            }) {
                if blockers.isEmpty {
                    Text(loaded ? "Nothing is stopping your Mac from sleeping right now." : "Checking…")
                        .font(.system(size: 12.5)).foregroundStyle(Ink.o(0.6))
                } else {
                    Text("If your battery drains overnight or the screen never turns off, one of these is usually why.")
                        .font(.system(size: 12)).foregroundStyle(Ink.o(0.55))
                    VStack(spacing: 6) {
                        ForEach(blockers) { b in BlockerRow(blocker: b) }
                    }
                }
            }
        }
        .task { blockers = await SleepBlocker.load(); loaded = true }
        .onReceive(timer) { _ in info = BatteryInfo.read() }
    }
}

struct BlockerRow: View {
    var blocker: SleepBlocker
    var body: some View {
        let app = NSRunningApplication(processIdentifier: blocker.pid)
        HStack(spacing: 12) {
            if let icon = app?.icon { Image(nsImage: icon).resizable().frame(width: 26, height: 26) }
            else { Image(systemName: "gearshape.2").frame(width: 26, height: 26).foregroundStyle(Ink.o(0.5)) }
            VStack(alignment: .leading, spacing: 1) {
                Text(app?.localizedName ?? blocker.process).font(.system(size: 13, weight: .semibold))
                Text("\(blocker.plainKind) · \(blocker.reason)").font(.system(size: 11)).foregroundStyle(Ink.o(0.55)).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if blocker.process == "Daybench" {
                Button("Turn off") { KeepAwake.shared.stop() }.softButton(compact: true)
            } else if let app, app.activationPolicy == .regular {
                Button("Quit") { app.terminate() }.softButton(compact: true)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Ink.o(0.04)))
    }
}

struct BatteryGauge: View {
    var percent: Int
    var charging: Bool
    var body: some View {
        let color: Color = percent <= 20 ? Category.play.color : (charging ? Category.connect.color : Theme.current.accent)
        HStack(spacing: 4) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Ink.o(0.4), lineWidth: 3)
                GeometryReader { g in
                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(color)
                        .frame(width: max(8, (g.size.width - 12) * CGFloat(percent) / 100))
                        .padding(6)
                }
                if charging {
                    Image(systemName: "bolt.fill").font(.system(size: 26, weight: .bold)).foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.4), radius: 2)
                        .frame(maxWidth: .infinity)
                }
            }
            RoundedRectangle(cornerRadius: 3).fill(Ink.o(0.4)).frame(width: 6, height: 24)
        }
    }
}

/// The menu bar icon with a small mug cut into its corner. One image, because the menu bar shows only one.
@MainActor
enum AwakeBadge {
    private static var made: [String: NSImage] = [:]

    static func image(_ symbol: String) -> NSImage? {
        if let done = made[symbol] { return done }
        func draw(_ name: String, _ size: CGFloat, _ weight: NSFont.Weight) -> NSImage? {
            NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: size, weight: weight))
        }
        guard let base = draw(symbol, 14, .regular), let mug = draw("mug.fill", 8, .bold) else { return nil }
        let size = NSSize(width: base.size.width + 5, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            base.draw(at: NSPoint(x: 0, y: (size.height - base.size.height) / 2 + 1), from: .zero, operation: .sourceOver, fraction: 1)
            let corner = NSRect(x: size.width - mug.size.width, y: 0, width: mug.size.width, height: mug.size.height)
            NSGraphicsContext.current?.compositingOperation = .clear
            NSBezierPath(roundedRect: corner.insetBy(dx: -1.5, dy: -1.2), xRadius: 3, yRadius: 3).fill()
            mug.draw(in: corner, from: .zero, operation: .sourceOver, fraction: 1)
            return true
        }
        image.isTemplate = true   // macOS colors it for a light or dark menu bar
        made[symbol] = image
        return image
    }
}
