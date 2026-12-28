import AppKit
import CoreGraphics

/// Records which app is frontmost, pausing for sleep, screen lock and idle time.
/// Sessions are stored as one small JSON file per day in Application Support/Daybench/Live.
@MainActor
final class LiveTracker {
    struct Session: Codable { var b: String; var s: Double; var e: Double }

    private(set) var current: (bundle: String, start: Date)?
    /// Everything currently holding tracking: idle, lock, screen, sleep, session. They overlap (a locked Mac also
    /// sleeps), so tracking resumes only when the last one clears.
    private var pauses: Set<String> = []
    /// When the current unbroken stretch of activity began (reset by sleep, lock or idle).
    private(set) var activeSince: Date?
    var isPaused: Bool { !pauses.isEmpty }
    var onActivate: ((NSRunningApplication) -> Void)?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var timer: Timer?
    /// Serial queue for disk writes so app switches and 15s checkpoints never block the UI thread.
    private let io = DispatchQueue(label: "app.daybench.live-io", qos: .utility)
    let dir: URL
    var onChange: (() -> Void)?

    /// `folder` is for tests; the app always uses its own.
    init(folder: URL? = nil) {
        if folder == nil { _ = Brand.ready }
        dir = folder ?? Brand.supportDir.appendingPathComponent("Live", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    var firstRecordedDay: Date? {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        return files.compactMap { Self.dayFormatter.date(from: ($0 as NSString).deletingPathExtension) }.min()
    }

    func start() {
        let ws = NSWorkspace.shared.notificationCenter
        func observe(_ center: NotificationCenter, _ name: Notification.Name, _ handler: @escaping @MainActor (Notification) -> Void) {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { note in
                MainActor.assumeIsolated { handler(note) }
            }
            observers.append((center, token))
        }
        observe(ws, NSWorkspace.didActivateApplicationNotification) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self?.activated(app?.bundleIdentifier)
            if let app { self?.onActivate?(app) }
        }
        for (stop, go, why) in [(NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification, "screen"),
                                (NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification, "sleep"),
                                (NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification, "session")] {
            observe(ws, stop) { [weak self] _ in self?.pause(why) }
            observe(ws, go) { [weak self] _ in self?.resume(why) }
        }
        let dnc = DistributedNotificationCenter.default()
        observe(dnc, Notification.Name("com.apple.screenIsLocked")) { [weak self] _ in self?.pause("lock") }
        observe(dnc, Notification.Name("com.apple.screenIsUnlocked")) { [weak self] _ in self?.resume("lock") }

        recover()
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer?.tolerance = 3
        resume("start")
    }

    func stop() {
        close(at: Date())
        for (c, t) in observers { c.removeObserver(t) }
        observers.removeAll()
        timer?.invalidate()
        io.sync {}   // make sure every queued write finishes before exit
    }

    private func activated(_ id: String?) {
        guard !isPaused, let id else { return }
        if current?.bundle == id { return }
        let now = Date()
        close(at: now)
        current = (id, now)
        onChange?()
    }

    private func pause(_ reason: String, at date: Date = Date()) {
        close(at: date)
        pauses.insert(reason)
        activeSince = nil
        onChange?()
    }

    private func resume(_ reason: String) {
        pauses.remove(reason)
        pauses.remove("idle")   // waking or unlocking is activity
        guard pauses.isEmpty else { return }
        if activeSince == nil { activeSince = Date() }
        if current == nil, let id = NSWorkspace.shared.frontmostApplication?.bundleIdentifier {
            current = (id, Date())
        }
        onChange?()
    }

    private func tick() {
        guard let anyInput = CGEventType(rawValue: ~0) else { return }
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
        // Watching something? allow long idle in media apps.
        let threshold: Double = current.map { AppCatalog.shared.category(for: $0.bundle) == .play } == true ? 3 * 3600 : 300
        if !isPaused, current != nil, idle > threshold, !CallWatch.shared.isOnCall {
            // Back to the last sign of life, which may be the end of a call rather than the last key press.
            pause("idle", at: max(Date().addingTimeInterval(-idle), CallWatch.shared.lastBusy))
        } else if isPaused, idle < 15 {
            // Also recovers from a missed wake notification, as long as the screen is really on.
            if pauses.isSubset(of: ["idle", "screen", "sleep"]), CGDisplayIsAsleep(CGMainDisplayID()) == 0 {
                pauses.removeAll()
                resume("idle")
            }
        }
        checkpoint()
    }

    // MARK: Crash safety

    /// The session in progress lives only in memory until you switch apps. Saving it every tick means a crash,
    /// a forced quit or a power cut costs seconds, not hours.
    private var pendingURL: URL { dir.appendingPathComponent("pending.json") }

    private func checkpoint() {
        guard let c = current else { return }
        let s = Session(b: c.bundle, s: c.start.timeIntervalSinceReferenceDate, e: Date().timeIntervalSinceReferenceDate)
        let url = pendingURL
        io.async {
            if let data = try? JSONEncoder().encode(s) { try? data.write(to: url, options: .atomic) }
        }
    }

    func recover() {
        io.sync {}
        guard let data = try? Data(contentsOf: pendingURL) else { return }
        try? FileManager.default.removeItem(at: pendingURL)
        guard let s = try? JSONDecoder().decode(Session.self, from: data) else { return }
        record(s.b, from: Date(timeIntervalSinceReferenceDate: s.s), to: Date(timeIntervalSinceReferenceDate: s.e))
    }

    private func close(at end: Date) {
        guard let c = current else { return }
        current = nil
        record(c.bundle, from: c.start, to: end)
        let url = pendingURL
        io.async { try? FileManager.default.removeItem(at: url) }
    }

    private func record(_ bundle: String, from begin: Date, to end: Date) {
        guard end.timeIntervalSince(begin) >= 1 else { return }
        // split at midnight so each file holds its own day
        var start = begin
        let cal = Calendar.current
        while start < end {
            let nextMidnight = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: start))!
            let segEnd = min(end, nextMidnight)
            append(Session(b: bundle, s: start.timeIntervalSinceReferenceDate, e: segEnd.timeIntervalSinceReferenceDate), day: start)
            start = segEnd
        }
    }

    private func file(for day: Date) -> URL {
        dir.appendingPathComponent(Self.dayFormatter.string(from: day) + ".json")
    }

    private func append(_ s: Session, day: Date) {
        let dayStart = Calendar.current.startOfDay(for: day)
        let url = file(for: day)
        var list = past[dayStart] ?? (try? JSONDecoder().decode([Session].self, from: Data(contentsOf: url))) ?? []
        list.append(s)
        past[dayStart] = list
        // Keep the in-memory day cache bounded across weeks of uptime.
        if past.count > 45, let oldest = past.keys.min(), oldest != dayStart { past.removeValue(forKey: oldest) }
        let snapshot = list
        io.async {
            if let data = try? JSONEncoder().encode(snapshot) { try? data.write(to: url, options: .atomic) }
        }
    }

    /// Days loaded into memory. Appends update this directly so the main thread never re-reads JSON on every switch.
    private var past: [Date: [Session]] = [:]
    private func sessions(on day: Date) -> [Session]? {
        if let known = past[day] { return known }
        guard let data = try? Data(contentsOf: file(for: day)), let list = try? JSONDecoder().decode([Session].self, from: data) else { return nil }
        past[day] = list
        if past.count > 45, let oldest = past.keys.min(), oldest != day { past.removeValue(forKey: oldest) }
        return list
    }

    func load(_ range: DateInterval) -> UsageBatch {
        var batch = UsageBatch()
        let cal = Calendar.current
        var day = cal.startOfDay(for: range.start)
        while day < range.end {
            if let list = sessions(on: day) {
                for s in list where s.e > s.s {
                    batch.apps.append(UsageSlice(bundleID: s.b, start: Date(timeIntervalSinceReferenceDate: s.s), duration: s.e - s.s, precise: true, device: nil))
                }
            }
            day = cal.date(byAdding: .day, value: 1, to: day)!
        }
        if let c = current {
            let d = Date().timeIntervalSince(c.start)
            if d > 0 { batch.apps.append(UsageSlice(bundleID: c.bundle, start: c.start, duration: d, precise: true, device: nil)) }
        }
        return batch
    }

    static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
}

// MARK: - Sample data (preview only, clearly labelled in the UI)

enum SampleData {
    struct RNG {
        var state: UInt64
        mutating func next() -> Double {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            z = z ^ (z >> 31)
            return Double(z % 1_000_000) / 1_000_000
        }
        mutating func range(_ a: Double, _ b: Double) -> Double { a + (b - a) * next() }
        mutating func pick<T>(_ xs: [T]) -> T { xs[min(xs.count - 1, Int(next() * Double(xs.count)))] }
    }

    /// Always a well-filled day, also when you look early in the morning.
    static var now: Date { max(Date(), Calendar.current.startOfDay(for: Date()).addingTimeInterval(17 * 3600)) }

    static func make(_ range: DateInterval) -> UsageBatch {
        let cal = Calendar.current
        var batch = UsageBatch()
        var day = cal.startOfDay(for: range.start)
        let now = now
        let deep = ["com.apple.dt.Xcode", "com.microsoft.VSCode", "com.microsoft.VSCode", "com.apple.dt.Xcode", "com.google.antigravity"]
        let detour = ["com.google.Chrome", "com.anthropic.claudefordesktop", "com.apple.Safari", "com.apple.Terminal", "com.apple.finder"]
        let comms = ["com.microsoft.Outlook", "com.microsoft.teams2", "net.whatsapp.WhatsApp", "com.microsoft.teams2"]
        let docs = ["com.microsoft.Word", "com.microsoft.Excel", "com.microsoft.Powerpoint", "com.apple.iWork.Keynote"]
        let play = ["org.videolan.vlc", "com.apple.Safari", "net.whatsapp.WhatsApp", "com.google.Chrome"]
        let sites = ["github.com", "developer.apple.com", "stackoverflow.com", "youtube.com", "news.ycombinator.com", "docs.swift.org"]

        while day < range.end {
            let dayIndex = Int(day.timeIntervalSinceReferenceDate / 86400)
            var rng = RNG(state: UInt64(bitPattern: Int64(dayIndex)) &* 2654435761)
            let weekend = cal.isDateInWeekend(day)
            var t = day.addingTimeInterval(rng.range(7.6, 9.2) * 3600)

            func add(_ id: String, _ minutes: Double) {
                let d = minutes * 60
                if t < now { batch.apps.append(UsageSlice(bundleID: id, start: t, duration: min(d, now.timeIntervalSince(t)), precise: true, device: nil)) }
                t = t.addingTimeInterval(d)
            }
            func block(_ main: [String], _ side: [String], minutes: Double, sideChance: Double) {
                let end = t.addingTimeInterval(minutes * 60)
                while t < end {
                    if rng.next() < sideChance { add(rng.pick(side), rng.range(0.3, 4)) }
                    else { add(rng.pick(main), rng.range(4, main == deep ? 28 : 9)) }
                }
            }
            func gap(_ minutes: Double) { t = t.addingTimeInterval(minutes * 60) }

            if weekend {
                block(comms, play, minutes: rng.range(20, 50), sideChance: 0.4)
                gap(rng.range(90, 180))
                block(play, comms, minutes: rng.range(60, 140), sideChance: 0.3)
                gap(rng.range(60, 150))
                block(deep, detour, minutes: rng.range(30, 90), sideChance: 0.3)
                gap(rng.range(60, 120))
                block(play, comms, minutes: rng.range(60, 120), sideChance: 0.2)
            } else {
                block(comms, docs, minutes: rng.range(25, 45), sideChance: 0.25)
                block(deep, detour, minutes: rng.range(100, 170), sideChance: 0.18)
                gap(rng.range(10, 25))
                block(comms + docs, detour, minutes: rng.range(30, 60), sideChance: 0.3)
                gap(rng.range(40, 70))
                block(deep, detour + comms, minutes: rng.range(80, 140), sideChance: 0.28)
                block(docs, comms, minutes: rng.range(20, 50), sideChance: 0.3)
                gap(rng.range(60, 110))
                block(play, comms, minutes: rng.range(50, 110), sideChance: 0.25)
                if rng.next() < 0.4 { block(deep, detour, minutes: rng.range(20, 60), sideChance: 0.2) }
            }
            for _ in 0..<8 {
                let start = day.addingTimeInterval(rng.range(9, 22) * 3600)
                if start < now { batch.web.append(WebSlice(domain: rng.pick(sites), start: start, duration: rng.range(3, 35) * 60, device: nil)) }
            }
            for id in comms {
                for _ in 0..<Int(rng.range(2, 9)) {
                    let start = cal.date(bySettingHour: Int(rng.range(8, 22)), minute: 0, second: 0, of: day)!
                    if start < now { batch.notifications.append(NotificationCount(bundleID: id, start: start, count: Int(rng.range(1, 6)), device: nil)) }
                }
            }
            day = cal.date(byAdding: .day, value: 1, to: day)!
        }
        return batch
    }
}
