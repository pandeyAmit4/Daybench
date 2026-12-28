import SwiftUI
import AppKit
import Observation

@MainActor
@Observable
final class UsageStore {
    static let shared = UsageStore()

    enum Mode: String, CaseIterable {
        /// Today and Week show the whole sky; everywhere else it's dimmed behind lists and figures.
        var quietBackground: Bool { self != .day && self != .week }
        case day = "Today", week = "Week", stack = "AI & Code", tools = "Focus", wellness = "Wellness", toolbox = "Toolbox"
        var symbol: String {
            switch self {
            case .day: "circle.circle"
            case .week: "chart.bar.xaxis"
            case .stack: "sparkles.rectangle.stack"
            case .tools: "scope"
            case .wellness: "figure.cooldown"
            case .toolbox: "square.grid.2x2"
            }
        }
    }

    /// What was picked in Settings: a theme, or "auto" to follow the Mac.
    var themeID: String = Theme.choice(UserDefaults.standard.string(forKey: "theme")) ?? Theme.automatic {
        didSet {
            UserDefaults.standard.set(themeID, forKey: "theme")
            applyTheme()
        }
    }
    /// The theme on screen. Views are rebuilt when it changes.
    private(set) var lookID: String = Theme.current.id
    @ObservationIgnored private var appearance: NSKeyValueObservation?

    /// Called when a theme is picked, and when the Mac switches between light and dark.
    func applyTheme() {
        let t = Theme.resolve(themeID, systemDark: Theme.systemIsDark)
        guard t != Theme.current || lookID != t.id else { return }
        Theme.current = t
        Theme.matchSystemAccent()
        lookID = t.id
    }

    var glassSurfaces: Bool = Surface.glass {
        didSet { Surface.glass = glassSurfaces; UserDefaults.standard.set(glassSurfaces, forKey: "surface.glass") }
    }

    var mode: Mode = UsageStore.initialMode(
        setupDone: UserDefaults.standard.bool(forKey: "setup.done"),
        hasFullDiskAccess: AccessProbe.hasFullDiskAccess,
        savedSource: UsageStore.loadSavedSource(),
        demo: CommandLine.arguments.contains("--demo")
    ) { didSet { recompute() } }

    /// New users (and anyone who hasn't connected Screen Time yet) start in the Toolbox, where tools work immediately.
    nonisolated static func initialMode(setupDone: Bool, hasFullDiskAccess: Bool, savedSource: SourceKind?, demo: Bool) -> Mode {
        if demo { return .day }
        if !setupDone { return .toolbox }
        if hasFullDiskAccess || savedSource == .live { return .day }
        return .toolbox
    }
    var selectedDay: Date = Calendar.current.startOfDay(for: Date()) {
        didSet { if !loadedRangeCovers(selectedDay) { Task { await reload() } } else { recompute() } }
    }
    var selectedApp: String?
    var showSettings = false
    var showWrapped = false
    var settingsPage: SettingsPage = .general
    var deviceFilter: String? { didSet { recompute() } }
    /// The source being viewed right now. The Data source menu on Today and Week changes this for the session;
    /// `savedSource` is the default it opens with, changed only by "Save as default" or Settings.
    var preferredSource: SourceKind? = UsageStore.loadSavedSource() { didSet { recompute() } }
    private(set) var savedSource: SourceKind? = UsageStore.loadSavedSource()

    func saveSourceAsDefault() {
        savedSource = preferredSource
        UserDefaults.standard.set(preferredSource?.rawValue ?? "auto", forKey: "source.default")
    }

    /// Sets the source and makes it the default in one go (Settings).
    func setDefaultSource(_ k: SourceKind?) {
        preferredSource = k
        saveSourceAsDefault()
    }

    private static func loadSavedSource() -> SourceKind? {
        guard let raw = UserDefaults.standard.string(forKey: "source.default"), raw != "auto" else { return nil }
        return SourceKind(rawValue: raw)
    }
    var demo: Bool = CommandLine.arguments.contains("--demo") {
        didSet { Task { await reload() }; TokenStore.shared.refresh(); Task { await MeetingStore.shared.refreshUpcoming() } }
    }

    private(set) var devices: [String] = []
    private(set) var source: SourceKind = .live
    private(set) var status: [SourceKind: SourceStatus] = [:]
    private(set) var hasFullDiskAccess = AccessProbe.hasFullDiskAccess
    private(set) var day: DayStats = .empty(Date())
    private(set) var today: DayStats = .empty(Date())
    private(set) var week: [DayStats] = []
    private(set) var weekApps: [AppUsage] = []
    private(set) var appHistory: [String: [TimeInterval]] = [:]   // last 7 days per app ending at selected day
    private(set) var insights: [Insight] = []
    /// The selected day in stretches of one kind of work.
    private(set) var blocks: [DayBlock] = []
    /// The same for each day of the week, and the seven days before. Only filled while Week is open.
    private(set) var weekBlocks: [[DayBlock]] = []
    private(set) var weekBefore: [DayStats] = []
    /// Your usual time in each hour, from the days before the selected one.
    private(set) var usualHours: [TimeInterval] = []
    /// What you'd usually have by now, or by the end of a past day.
    private(set) var usualTotal: TimeInterval = 0
    private(set) var isLoading = false
    private(set) var lastRefresh = Date()
    private(set) var revision = 0

    let live = LiveTracker()
    private var batches: [SourceKind: UsageBatch] = [:]
    private var loadedRange: DateInterval?
    private var refreshTimer: Timer?
    private let cal = Calendar.current

    var isToday: Bool { cal.isDateInToday(selectedDay) }

    /// The time these pages go by. The sample day is always filled until 5 PM, so with sample data it's at least that.
    var clock: Date { demo ? SampleData.now : Date() }

    var availableSources: [SourceKind] {
        SourceKind.allCases.filter { k in
            if k == .sample { return demo }
            return !(batches[k]?.isEmpty ?? true)
        }
    }

    /// Screen Time history is blocked because the app lacks Full Disk Access.
    var needsAccess: Bool { !demo && !hasFullDiskAccess }

    /// Access is granted but the Screen Time store itself has nothing for us.
    var screenTimeHint: String? {
        guard hasFullDiskAccess else { return nil }
        switch status[.screenTime] ?? .notChecked {
        case .missing: return "Screen Time's database wasn't found. Turn on Screen Time in System Settings so macOS starts recording."
        case .empty: return "Screen Time is readable but has no app usage yet for these dates."
        case .failed(let m): return "Screen Time couldn't be read: \(m)"
        case .locked: return "macOS locks Screen Time's own database to Apple's system processes, and its activity log wasn't found. Daybench uses the knowledge store instead, which records the same app usage."
        default: return nil
        }
    }

    func recheckAccess() {
        let now = AccessProbe.hasFullDiskAccess
        if now != hasFullDiskAccess { hasFullDiskAccess = now; Task { await reload() } }
    }

    func start() {
        applyTheme()
        appearance = NSApplication.shared.observe(\.effectiveAppearance) { _, _ in
            DispatchQueue.main.async { UsageStore.shared.applyTheme() }
        }
        live.onChange = { [weak self] in
            guard let self, self.source == .live else { return }
            self.refreshLive()
        }
        live.start()
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                UsageStore.shared.recheckAccess()
                UsageStore.shared.reloadIfStale()
            }
        }
        // Daybench runs for days: if you were looking at today, keep looking at today after midnight.
        NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                UsageStore.shared.dayChanged()
                HealthModel.shared.weeklyIfDue()
            }
        }
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                // Reading weeks of logs isn't free, so with no window to show it in, every five minutes is enough.
                guard let self, Motion.shared.visible || Date().timeIntervalSince(self.lastRefresh) > 290 else { return }
                Task { await self.reload(routine: true) }
            }
        }
        refreshTimer?.tolerance = 5
        Task { await reload() }
    }

    private var knownToday = Calendar.current.startOfDay(for: Date())

    private func dayChanged() {
        let now = cal.startOfDay(for: Date())
        let followedToday = selectedDay == knownToday
        knownToday = now
        if followedToday { selectedDay = now } else { recompute() }
    }

    /// Catches up when a window or the menu bar panel opens after a quiet spell.
    func reloadIfStale() {
        if Date().timeIntervalSince(lastRefresh) > 55 { Task { await reload() } }
    }

    private var reloadID = 0

    private func loadedRangeCovers(_ d: Date) -> Bool {
        guard let r = loadedRange else { return false }
        // Two weeks: the one shown, and the one before it to compare with.
        let start = cal.date(byAdding: .day, value: -13, to: d)!
        return r.start <= start && r.end > d
    }

    func reload(routine: Bool = false) async {
        reloadID += 1
        let id = reloadID
        if !routine { isLoading = true }
        hasFullDiskAccess = AccessProbe.hasFullDiskAccess
        let todayStart = cal.startOfDay(for: Date())
        let earliest = min(cal.date(byAdding: .day, value: -27, to: todayStart)!, cal.date(byAdding: .day, value: -13, to: selectedDay)!)
        let range = DateInterval(start: earliest, end: cal.date(byAdding: .day, value: 1, to: max(todayStart, selectedDay))!)
        let demo = self.demo

        // Every source is checked so switching sources never shows stale numbers and falling back to Live recovers automatically.
        // Unchanged SQLite and Biome stores hit their mtime/size caches without copying or re-reading.
        let results: [(SourceKind, UsageBatch, SourceStatus)] = await Task.detached(priority: .userInitiated) {
            var out: [(SourceKind, UsageBatch, SourceStatus)] = []
            let sources: [UsageSource] = [ScreenTimeSource(), KnowledgeSource(), BiomeSource()]
            for s in sources {
                let (b, st) = s.load(range)
                out.append((s.kind, b, st))
            }
            if demo { out.append((.sample, SampleData.make(range), .ready(1))) }
            return out
        }.value
        // A newer reload (another day, sample data switched) has started; its result is the one to show.
        guard id == reloadID else { return }

        var newBatches: [SourceKind: UsageBatch] = [:]
        var newStatus: [SourceKind: SourceStatus] = [:]
        for (k, b, st) in results { newBatches[k] = b; newStatus[k] = st }
        let liveBatch = live.load(range)
        newBatches[.live] = liveBatch
        newStatus[.live] = liveBatch.isEmpty ? .empty : .ready(liveBatch.apps.count)

        batches = newBatches
        status = newStatus
        loadedRange = range
        lastRefresh = Date()
        isLoading = false
        recompute()
    }

    /// A report for bug reports. It reads far more than the app needs, so it's only written when you ask for it.
    func writeDiagnostics() async {
        let statuses: [(SourceKind, SourceStatus, Int)] = SourceKind.allCases.compactMap { k in
            status[k].map { (k, $0, batches[k]?.apps.count ?? 0) }
        }
        let snap = batches.map { ($0.key, $0.value) }
        await Task.detached(priority: .utility) {
            Diagnostics.write(statuses: statuses, batches: snap)
        }.value
    }

    private func refreshLive() {
        guard let r = loadedRange else { return }
        batches[.live] = live.load(r)
        recompute()
    }

    private func chooseSource() -> SourceKind {
        if demo { return .sample }
        if let p = preferredSource, availableSources.contains(p) { return p }
        for k in [SourceKind.screenTime, .knowledge, .biome] where !(batches[k]?.isEmpty ?? true) { return k }
        return .live
    }

    func recompute() {
        source = chooseSource()
        let raw = batches[source] ?? UsageBatch()

        let devs = Set(raw.apps.compactMap(\.device)).sorted()
        devices = devs
        if devs.count > 1, deviceFilter == nil, !userPickedDevice {
            let local = Host.current().localizedName ?? ""
            if let match = devs.first(where: { $0 == local }) { deviceFilter = match; return }
        }
        if let f = deviceFilter, !devs.contains(f) { deviceFilter = nil; return }
        let batch = raw.filtered(device: deviceFilter)

        day = StatsEngine.make(day: selectedDay, batch: batch)
        let todayStart = cal.startOfDay(for: Date())
        today = cal.isDate(selectedDay, inSameDayAs: todayStart) ? day : StatsEngine.make(day: todayStart, batch: batch)

        // week ending on the selected day
        week = (0..<7).reversed().map { off in
            let d = cal.date(byAdding: .day, value: -off, to: selectedDay)!
            return off == 0 ? day : StatsEngine.make(day: d, batch: batch)
        }
        var agg: [String: AppUsage] = [:]
        var hist: [String: [TimeInterval]] = [:]
        for (i, d) in week.enumerated() {
            for a in d.apps {
                var e = agg[a.bundleID] ?? AppUsage(bundleID: a.bundleID, seconds: 0, hourly: Array(repeating: 0, count: 24), category: a.category, sessions: 0, notifications: 0)
                e.seconds += a.seconds
                e.sessions += a.sessions
                e.notifications += a.notifications
                for h in 0..<24 { e.hourly[h] += a.hourly[h] }
                agg[a.bundleID] = e
                hist[a.bundleID, default: Array(repeating: 0, count: 7)][i] = a.seconds
            }
        }
        weekApps = agg.values.sorted { $0.seconds > $1.seconds }
        appHistory = hist

        usualHours = DayStory.usualHours(Array(week.dropLast()))
        usualTotal = isToday ? DayStory.soFar(usualHours, at: clock) : usualHours.reduce(0, +)
        blocks = DayStory.blocks(day)
        insights = StatsEngine.insights(day: day, blocks: blocks, isToday: isToday)
        if mode == .week {
            weekBlocks = week.map { DayStory.blocks($0, slot: 1800) }
            let firstDay = cal.date(byAdding: .day, value: -13, to: selectedDay)!
            // macOS keeps about four weeks. Half a week of records would make this one look busier than it was.
            let covered = (batch.apps.map(\.start).min() ?? .distantFuture) < cal.date(byAdding: .day, value: 1, to: firstDay)!
            weekBefore = !covered ? [] : (7..<14).reversed().map { off in
                let d = StatsEngine.make(day: cal.date(byAdding: .day, value: -off, to: selectedDay)!, batch: batch)
                return off == 7 && isToday ? DayStory.clipped(d, at: clock) : d
            }
        }
        revision += 1
    }

    var userPickedDevice = false

    // MARK: navigation

    func step(_ delta: Int) {
        let unit: Calendar.Component = .day
        let amount = mode == .week ? delta * 7 : delta
        guard let d = cal.date(byAdding: unit, value: amount, to: selectedDay) else { return }
        selectedDay = min(d, cal.startOfDay(for: Date()))
    }

    func goToday() { selectedDay = cal.startOfDay(for: Date()) }

    var canStepForward: Bool { !isToday }

    var dateTitle: String {
        if mode == .week {
            let start = cal.date(byAdding: .day, value: -6, to: selectedDay)!
            return "\(start.formatted(.dateTime.month(.abbreviated).day())) – \(selectedDay.formatted(.dateTime.month(.abbreviated).day()))"
        }
        if isToday { return "Today" }
        if cal.isDateInYesterday(selectedDay) { return "Yesterday" }
        return selectedDay.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }

    var dateSubtitle: String {
        mode == .week ? "Last 7 days" : selectedDay.formatted(.dateTime.weekday(.wide).month(.wide).day().year())
    }

    // MARK: words

    /// The page title on Today and Week: what stands out, instead of the page's name.
    var headline: String {
        guard mode == .week else { return DayStory.headline(day, unfinished: isToday) }
        let total = week.reduce(0) { $0 + $1.total }
        return total > 60 ? "\(Fmt.duration(total)) \(isToday ? "this week" : "that week")" : "Week"
    }

    var headlineDetail: String {
        let name = { AppCatalog.shared.name(for: $0) }
        var parts: [String] = []
        if mode == .week {
            let total = week.reduce(0) { $0 + $1.total }
            guard total > 60 else { return "Your last seven days will appear here." }
            if !weekBefore.isEmpty {
                let before = weekBefore.reduce(0) { $0 + $1.total }
                parts.append(DayStory.change(total, from: before) == nil ? "About the same as the week before"
                             : "\(Fmt.duration(abs(total - before))) \(total > before ? "more" : "less") than the week before")
            }
            if let top = week.max(by: { $0.total < $1.total }) {
                parts.append("\(top.day.formatted(.dateTime.weekday(.wide))) was the longest day, with \(Fmt.duration(top.total))")
            }
            if let m = DayStory.mostly(weekApps, total: total, name: name) { parts.append(m) }
        } else {
            guard day.total > 60 else { return isToday ? "Your day will appear here as you work." : "Nothing was recorded." }
            if let c = DayStory.comparison(day.total, usual: usualTotal, unfinished: isToday) { parts.append(c) }
            if let m = DayStory.mostly(day.apps, total: day.total, name: name) { parts.append(m) }
        }
        return parts.joined(separator: ". ") + (parts.isEmpty ? "" : ".")
    }

    var menuBarTitle: String {
        today.total > 0 ? Fmt.duration(today.total) : "Daybench"
    }

    var liveSince: Date? { live.firstRecordedDay }
}
