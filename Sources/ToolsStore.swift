import AppKit
import Observation
import UserNotifications
import UniformTypeIdentifiers

// MARK: - Settings model

enum LimitTarget: Codable, Hashable {
    case app(String)
    case category(Category)
}

struct AppLimit: Codable, Identifiable, Hashable {
    var id = UUID()
    var target: LimitTarget
    var minutes: Int
    var enabled = true
    /// Optional so settings saved before this existed still decode. Missing means "hide".
    var hideWhenOver: Bool? = nil
    var hides: Bool { hideWhenOver ?? true }

    @MainActor func matches(_ bundleID: String) -> Bool {
        switch target {
        case .app(let id): return id == bundleID
        case .category(let c): return AppCatalog.shared.category(for: bundleID) == c
        }
    }
}

struct SessionRecord: Codable, Identifiable, Hashable {
    var id = UUID()
    var start: Date
    var end: Date
    var planned: TimeInterval
    var onTrack: Double        // 0…1 share of time in deep-work apps
    var distractions: Int
    var shielded: Int
}

struct ToolSettings: Codable {
    var limits: [AppLimit] = []
    var breakEnabled = false
    var breakInterval = 45            // minutes of unbroken screen time
    var bedtimeEnabled = false
    var bedtimeHour = 23
    var bedtimeMinute = 0
    var goalScreenMinutes = 480
    var goalFocusMinutes = 180
    var shieldEnabled = true
    var shieldCategories: Set<Category> = [.play, .social]
    var focusMinutes = 50
    var history: [SessionRecord] = []
    /// Extra minutes granted today, keyed "limitID-yyyy-MM-dd". Optional so older settings still decode.
    var limitExtensions: [String: Int]? = nil
    /// Limit alerts already shown, so a relaunch doesn't repeat them.
    var limitAlerts: [String]? = nil
}

struct FocusSession {
    var start: Date
    var planned: TimeInterval
    var shielded = 0
    var end: Date { start.addingTimeInterval(planned) }
}

struct SessionProgress {
    var elapsed: TimeInterval = 0
    var onTrack: Double = 1
    var distractions = 0
    var currentApp: String?
    var perCategory: [(Category, TimeInterval)] = []
}

// MARK: - Tools engine

@MainActor
@Observable
final class ToolsStore {
    static let shared = ToolsStore()

    var settings: ToolSettings { didSet { save() } }
    private(set) var session: FocusSession?
    private(set) var progress = SessionProgress()
    private(set) var lastCompleted: SessionRecord?
    private(set) var notificationsAllowed: Bool?
    private(set) var continuousUse: TimeInterval = 0
    private(set) var now = Date()

    private var timer: Timer?
    private(set) var lastBreakNudge: Date?

    private init() {
        if let data = UserDefaults.standard.data(forKey: "toolSettings"),
           let s = try? JSONDecoder().decode(ToolSettings.self, from: data) {
            settings = s
        } else {
            settings = ToolSettings()
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(settings) { UserDefaults.standard.set(data, forKey: "toolSettings") }
    }

    var store: UsageStore { UsageStore.shared }

    func start() {
        store.live.onActivate = { [weak self] app in
            self?.shieldIfNeeded(app)
            self?.enforceLimit(on: app)
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        refreshNotificationStatus()
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { ToolsStore.shared.refreshNotificationStatus() }
        }
    }

    private var tickCount = 0
    private func tick() {
        now = Date()
        if let since = store.live.activeSince { continuousUse = now.timeIntervalSince(since) } else { continuousUse = 0 }
        if let s = session {
            if tickCount % 3 == 0 { updateProgress(s) }
            if now >= s.end { finishSession(completed: true) }
        }
        if tickCount % 30 == 0 { evaluateNudges() }
        tickCount += 1
    }

    // MARK: Focus sessions

    func startSession(minutes: Int) {
        settings.focusMinutes = minutes
        session = FocusSession(start: Date(), planned: TimeInterval(minutes * 60))
        progress = SessionProgress()
        lastCompleted = nil
        if settings.shieldEnabled { requestNotifications() }
        // hide anything distracting that is already open in front
        if settings.shieldEnabled, let front = NSWorkspace.shared.frontmostApplication { shieldIfNeeded(front) }
    }

    func extendSession(minutes: Int) {
        session?.planned += TimeInterval(minutes * 60)
    }

    func finishSession(completed: Bool) {
        guard let s = session else { return }
        updateProgress(s)
        let end = min(Date(), s.end)
        let rec = SessionRecord(start: s.start, end: end, planned: s.planned, onTrack: progress.onTrack,
                                distractions: progress.distractions, shielded: s.shielded)
        session = nil
        if end.timeIntervalSince(s.start) >= 60 {
            settings.history.insert(rec, at: 0)
            if settings.history.count > 60 { settings.history.removeLast(settings.history.count - 60) }
            lastCompleted = rec
        }
        if completed {
            notify(id: "session-\(rec.id)", title: "Focus session complete",
                   body: "\(Fmt.duration(rec.end.timeIntervalSince(rec.start))) · \(Int(rec.onTrack * 100))% on track · \(rec.distractions) detours. Stretch before the next one?",
                   kind: .focus, actions: [NudgeAction(id: "stretch.start:desk-reset", title: "Stretch · 2 min", primary: true)])
        }
    }

    private func updateProgress(_ s: FocusSession) {
        let n = Date()
        let batch = store.live.load(DateInterval(start: s.start, end: max(n, s.start.addingTimeInterval(1))))
        var total: TimeInterval = 0, deep: TimeInterval = 0, distractions = 0
        var cats: [Category: TimeInterval] = [:]
        let catalog = AppCatalog.shared
        for slice in batch.apps where !AppCatalog.ignored(slice.bundleID) {
            let a = max(slice.start, s.start), b = min(slice.end, n)
            let d = b.timeIntervalSince(a)
            guard d > 0 else { continue }
            let c = catalog.category(for: slice.bundleID)
            total += d
            cats[c, default: 0] += d
            if c.isDeep { deep += d }
            if (c == .play || c == .social) && d >= 10 { distractions += 1 }
        }
        progress.elapsed = n.timeIntervalSince(s.start)
        progress.onTrack = total > 0 ? deep / total : 1
        progress.distractions = distractions
        progress.currentApp = store.live.current?.bundle
        progress.perCategory = cats.sorted { $0.value > $1.value }
    }

    private func shieldIfNeeded(_ app: NSRunningApplication) {
        guard session != nil, settings.shieldEnabled, let id = app.bundleIdentifier,
              id != Bundle.main.bundleIdentifier else { return }
        let cat = AppCatalog.shared.category(for: id)
        guard settings.shieldCategories.contains(cat), !CallWatch.shared.isQuiet else { return }   // it may be the call
        app.hide()
        session?.shielded += 1
        let name = AppCatalog.shared.name(for: id)
        notify(id: "shield-\(id)", title: "\(name) is shielded", body: "You're in a focus session. It'll be here when you're done.", kind: .shield)
    }

    var todaySessions: [SessionRecord] {
        settings.history.filter { Calendar.current.isDateInToday($0.start) }
    }

    // MARK: Limits

    /// Today's use on this Mac. Takes the larger of the live tracker (up to the second, this Mac only)
    /// and the Screen Time data source (which can lag by minutes), so a limit is never judged on stale numbers.
    func usage(for target: LimitTarget) -> TimeInterval {
        func value(in d: DayStats) -> TimeInterval {
            switch target {
            case .app(let id): return d.app(id)?.seconds ?? 0
            case .category(let c): return d.categories.first { $0.0 == c }?.1 ?? 0
            }
        }
        let local = Host.current().localizedName
        let fromSource = (store.deviceFilter == nil || store.deviceFilter == local) && store.source != .sample ? value(in: store.today) : 0
        return max(value(in: liveToday()), fromSource)
    }

    private var liveCache: (stamp: Date, stats: DayStats)?
    private func liveToday() -> DayStats {
        if let c = liveCache, Date().timeIntervalSince(c.stamp) < 10 { return c.stats }
        let start = Calendar.current.startOfDay(for: Date())
        let batch = store.live.load(DateInterval(start: start, end: start.addingTimeInterval(86_400)))
        let stats = StatsEngine.make(day: start, batch: batch)
        liveCache = (Date(), stats)
        return stats
    }

    func allowance(for l: AppLimit) -> TimeInterval {
        TimeInterval((l.minutes + (settings.limitExtensions?["\(l.id)-\(dayKey)"] ?? 0)) * 60)
    }

    func extendLimit(_ id: UUID, minutes: Int = 15) {
        var ext = settings.limitExtensions ?? [:]
        // Keep only today's grants.
        ext = ext.filter { $0.key.hasSuffix(dayKey) }
        ext["\(id)-\(dayKey)", default: 0] += minutes
        settings.limitExtensions = ext
        liveCache = nil
        Toast.shared.show("\(minutes) more minutes today")
    }

    func setHides(_ id: UUID, _ hides: Bool) {
        if let i = settings.limits.firstIndex(where: { $0.id == id }) { settings.limits[i].hideWhenOver = hides }
    }

    private var lastLimitCard: [String: Date] = [:]

    /// Hides an app that's over its limit when it comes to the front, and says why.
    private func enforceLimit(on app: NSRunningApplication) {
        guard let id = app.bundleIdentifier, id != Bundle.main.bundleIdentifier else { return }
        liveCache = nil
        for l in settings.limits where l.enabled && l.hides && l.matches(id) {
            let used = usage(for: l.target)
            guard used >= allowance(for: l) else { continue }
            // Never hide a window in the middle of a call. If it's still in front afterwards, evaluateNudges hides it.
            guard !CallWatch.shared.isQuiet else { return }
            app.hide()
            if Date().timeIntervalSince(lastLimitCard[id] ?? .distantPast) > 20 {
                lastLimitCard[id] = Date()
                let name = AppCatalog.shared.name(for: id)
                NudgeCenter.shared.post(Nudge(kind: .limit, title: "\(name) is over today's limit",
                                              body: "\(Fmt.duration(used)) of \(Fmt.duration(allowance(for: l))) used. It's hidden for now.",
                                              actions: [NudgeAction(id: "limit.extend:\(l.id)", title: "15 more minutes", primary: false),
                                                        NudgeAction(id: "dismiss", title: "OK", primary: true)]),
                                        systemID: "limit-hide-\(id)")
            }
            return
        }
    }

    func title(for target: LimitTarget) -> String {
        switch target {
        case .app(let id): return AppCatalog.shared.name(for: id)
        case .category(let c): return "All \(c.title)"
        }
    }

    func addLimit(_ target: LimitTarget, minutes: Int) {
        settings.limits.removeAll { $0.target == target }
        settings.limits.append(AppLimit(target: target, minutes: minutes))
        requestNotifications()
    }

    func removeLimit(_ id: UUID) { settings.limits.removeAll { $0.id == id } }

    func setMinutes(_ id: UUID, _ minutes: Int) {
        if let i = settings.limits.firstIndex(where: { $0.id == id }) { settings.limits[i].minutes = minutes }
    }

    // MARK: Nudges

    private var dayKey: String { LiveTracker.dayFormatter.string(from: Date()) }

    private func evaluateNudges() {
        // Nothing is marked as sent during a call, so whatever still applies afterwards comes with current numbers.
        guard !CallWatch.shared.isQuiet else { return }
        // limits
        liveCache = nil
        let frontID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        var alerts = Set((settings.limitAlerts ?? []).filter { $0.contains(dayKey) })
        for l in settings.limits where l.enabled {
            let used = usage(for: l.target)
            let limit = allowance(for: l)
            for (level, frac) in [("warn", 0.8), ("over", 1.0)] where used >= limit * frac {
                let key = "\(l.id)-\(dayKey)-\(level)-\(Int(limit))"
                if alerts.contains(key) { continue }
                alerts.insert(key)
                // Already past it: skip the "almost there" card, and let the one that hides the app speak for itself.
                if level == "warn" && used >= limit { continue }
                if level == "over" && l.hides && frontID.map(l.matches) == true { continue }
                let name = title(for: l.target)
                if level == "warn" {
                    notify(id: key, title: "\(name): \(Fmt.duration(max(0, limit - used))) left", body: "You've used \(Fmt.duration(used)) of your \(Fmt.duration(limit)) daily limit.", kind: .limit)
                } else {
                    notify(id: key, title: "\(name) limit reached", body: "\(Fmt.duration(used)) today. Time for something else?", kind: .limit)
                }
            }
            // Already over and in front: hide it now rather than waiting for the next switch.
            if l.hides, used >= limit, let front = NSWorkspace.shared.frontmostApplication,
               let fid = front.bundleIdentifier, l.matches(fid) { enforceLimit(on: front) }
        }
        if alerts != Set(settings.limitAlerts ?? []) { settings.limitAlerts = Array(alerts) }
        // breaks
        if settings.breakEnabled, continuousUse >= TimeInterval(settings.breakInterval * 60) {
            if WellnessStore.shared.settings.stretchEnabled, WellnessStore.shared.sinceStretch < 600 {
                lastBreakNudge = Date()   // a stretch reminder just said the same thing
            } else if lastBreakNudge == nil || Date().timeIntervalSince(lastBreakNudge!) >= TimeInterval(settings.breakInterval * 60) {
                lastBreakNudge = Date()
                notify(id: "break-\(Date().timeIntervalSince1970)", title: "Time for a short break",
                       body: "\(Fmt.duration(continuousUse)) on screen without a pause. A two-minute stretch resets your body and your focus.",
                       kind: .stretch, actions: [NudgeAction(id: "stretch.start:desk-reset", title: "Stretch with me", primary: true), NudgeAction(id: "snooze.10", title: "Later")])
            }
        }
        // bedtime
        if settings.bedtimeEnabled, !store.live.isPaused {
            if let night = Self.night(at: Date(), hour: settings.bedtimeHour, minute: settings.bedtimeMinute),
               UserDefaults.standard.string(forKey: "bedtime.nudged") != night {
                UserDefaults.standard.set(night, forKey: "bedtime.nudged")
                notify(id: "bed-\(night)", title: "It's past your wind-down time",
                       body: "You've had \(Fmt.duration(store.today.total)) of screen time today. Wrap up and rest.", kind: .bedtime)
            }
        }
    }

    /// The night a moment belongs to, or nil outside the five hours after the wind-down time. A night is named after
    /// the day it began, so midnight doesn't start a second one.
    nonisolated static func night(at now: Date, hour: Int, minute: Int, calendar: Calendar = .current) -> String? {
        let c = calendar.dateComponents([.hour, .minute], from: now)
        let since = ((c.hour ?? 0) * 60 + (c.minute ?? 0) - hour * 60 - minute + 1440) % 1440
        guard since < 5 * 60 else { return nil }
        let d = calendar.dateComponents([.year, .month, .day], from: now.addingTimeInterval(-Double(since) * 60))
        return "\(d.year ?? 0)-\(d.month ?? 0)-\(d.day ?? 0)"
    }

    var nextBreakIn: TimeInterval? {
        guard settings.breakEnabled, continuousUse > 0 else { return nil }
        let interval = TimeInterval(settings.breakInterval * 60)
        if let last = lastBreakNudge, Date().timeIntervalSince(last) < interval, continuousUse >= interval {
            return interval - Date().timeIntervalSince(last)
        }
        return max(0, interval - continuousUse)
    }

    // MARK: Notifications

    func requestNotifications() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            Task { @MainActor in
                ToolsStore.shared.notificationsAllowed = granted
                ToolsStore.shared.refreshNotificationStatus()
            }
        }
    }

    static let notificationSettingsURL = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(Brand.bundleID)")!

    /// The one-click path: ask macOS if we never have, otherwise open Daybench's page in Notification settings.
    /// When notifications are already on, sends a test so you can see one.
    func enableNotifications() {
        UNUserNotificationCenter.current().getNotificationSettings { s in
            let status = s.authorizationStatus
            Task { @MainActor in
                let tools = ToolsStore.shared
                switch status {
                case .notDetermined:
                    UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
                        Task { @MainActor in
                            tools.notificationsAllowed = granted
                            if granted { tools.sendTestNotification() } else { NSWorkspace.shared.open(Self.notificationSettingsURL) }
                        }
                    }
                case .authorized, .provisional, .ephemeral:
                    tools.notificationsAllowed = true
                    tools.sendTestNotification()
                default:
                    tools.notificationsAllowed = false
                    NSWorkspace.shared.open(Self.notificationSettingsURL)
                }
            }
        }
    }

    func sendTestNotification() {
        notify(id: "test-\(Date().timeIntervalSince1970)", title: "Daybench notifications are on",
               body: "You'll hear from Daybench for water, stretches, limits, focus sessions and shielded apps.", answering: true)
    }

    func refreshNotificationStatus() {
        UNUserNotificationCenter.current().getNotificationSettings { s in
            let status = s.authorizationStatus
            Task { @MainActor in
                switch status {
                case .authorized, .provisional: ToolsStore.shared.notificationsAllowed = true
                case .denied: ToolsStore.shared.notificationsAllowed = false
                default: ToolsStore.shared.notificationsAllowed = nil
                }
            }
        }
    }

    private func notify(id: String, title: String, body: String, kind: NudgeKind = .info, actions: [NudgeAction] = [], answering: Bool = false) {
        NudgeCenter.shared.post(Nudge(kind: kind, title: title, body: body, actions: actions), systemID: id, answering: answering)
    }

    // MARK: Export

    func exportCSV(week: Bool) {
        let days = week ? store.week : [store.day]
        var rows = ["date,hour,app,bundle_id,category,minutes"]
        let catalog = AppCatalog.shared
        for d in days {
            let date = LiveTracker.dayFormatter.string(from: d.day)
            for a in d.apps {
                for h in 0..<24 where a.hourly[h] > 0 {
                    let name = catalog.name(for: a.bundleID).replacingOccurrences(of: "\"", with: "'")
                    rows.append("\(date),\(h),\"\(name)\",\(a.bundleID),\(a.category.title),\(String(format: "%.1f", a.hourly[h] / 60))")
                }
            }
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "Daybench \(week ? "week" : "day") \(LiveTracker.dayFormatter.string(from: store.selectedDay)).csv"
        if panel.runModal() == .OK, let url = panel.url {
            try? rows.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        }
    }

    func summaryMarkdown() -> String {
        let d = store.day
        let catalog = AppCatalog.shared
        var lines = ["## Daybench · \(d.day.formatted(.dateTime.weekday(.wide).month(.wide).day()))",
                     "",
                     "- **Screen time:** \(Fmt.duration(d.total))\(store.averageDaily > 0 ? " (7-day avg \(Fmt.duration(store.averageDaily)))" : "")",
                     "- **Focus score:** \(Int(d.focusScore.rounded())) · deep work \(Fmt.duration(d.deepTime)) · longest run \(Fmt.duration(d.longestFocus))"]
        if let s = d.switches { lines.append("- **App switches:** \(s)") }
        lines.append("")
        lines.append("**Top apps**")
        for a in d.apps.prefix(6) { lines.append("1. \(catalog.name(for: a.bundleID)): \(Fmt.duration(a.seconds))") }
        lines.append("")
        lines.append("**Insights**")
        for i in store.insights { lines.append("- \(i.text)") }
        return lines.joined(separator: "\n")
    }

    func copySummary() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(summaryMarkdown(), forType: .string)
    }
}
