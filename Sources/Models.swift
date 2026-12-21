import SwiftUI
import AppKit

// MARK: - Categories

enum Category: String, CaseIterable, Codable, Identifiable, Sendable {
    case develop, work, create, ai, connect, browse, play, social, system, other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .develop: "Build"
        case .work: "Work"
        case .create: "Create"
        case .ai: "AI"
        case .connect: "Connect"
        case .browse: "Browse"
        case .play: "Play"
        case .social: "Social"
        case .system: "System"
        case .other: "Other"
        }
    }

    var symbol: String {
        switch self {
        case .develop: "chevron.left.forwardslash.chevron.right"
        case .work: "doc.text"
        case .create: "paintbrush.pointed"
        case .ai: "sparkles"
        case .connect: "bubble.left.and.bubble.right"
        case .browse: "safari"
        case .play: "play.circle"
        case .social: "person.2"
        case .system: "gearshape"
        case .other: "square.grid.2x2"
        }
    }

    var rgb: (Double, Double, Double) {
        switch self {
        case .develop: (0.31, 0.84, 1.00)
        case .work:    (0.58, 0.50, 1.00)
        case .create:  (1.00, 0.45, 0.86)
        case .ai:      (1.00, 0.74, 0.40)
        case .connect: (0.26, 0.90, 0.64)
        case .browse:  (0.38, 0.56, 1.00)
        case .play:    (1.00, 0.38, 0.50)
        case .social:  (1.00, 0.60, 0.30)
        case .system:  (0.62, 0.66, 0.75)
        case .other:   (0.78, 0.78, 0.88)
        }
    }

    var color: Color { Theme.current.color(self) }

    /// How much an hour in this category counts toward "focus".
    var focusWeight: Double {
        switch self {
        case .develop, .work, .create: 1.0
        case .ai: 0.9
        case .browse: 0.45
        case .connect: 0.4
        case .system, .other: 0.5
        case .social: 0.05
        case .play: 0.0
        }
    }

    var isDeep: Bool { focusWeight >= 0.9 }
}

// MARK: - Raw usage

struct UsageSlice: Hashable, Codable, Sendable {
    var bundleID: String
    var start: Date
    var duration: TimeInterval
    /// True when start/end are exact (a session); false when the slice is an hourly aggregate.
    var precise: Bool
    var device: String?

    var end: Date { start.addingTimeInterval(duration) }
}

struct WebSlice: Hashable, Sendable {
    var domain: String
    var start: Date
    var duration: TimeInterval
    var device: String?
}

struct NotificationCount: Hashable, Sendable {
    var bundleID: String
    var start: Date
    var count: Int
    var device: String?
}

struct UsageBatch: Sendable {
    var apps: [UsageSlice] = []
    var web: [WebSlice] = []
    var notifications: [NotificationCount] = []

    var isEmpty: Bool { apps.isEmpty }

    func filtered(device: String?) -> UsageBatch {
        guard let device else { return self }
        return UsageBatch(
            apps: apps.filter { $0.device == nil || $0.device == device },
            web: web.filter { $0.device == nil || $0.device == device },
            notifications: notifications.filter { $0.device == nil || $0.device == device })
    }
}

enum SourceKind: String, CaseIterable, Identifiable, Sendable {
    case screenTime, knowledge, biome, live, sample
    var id: String { rawValue }
    var title: String {
        switch self {
        case .screenTime: "Screen Time"
        case .knowledge: "Knowledge store"
        case .biome: "Biome focus log"
        case .live: "Live tracking"
        case .sample: "Sample data"
        }
    }
    var symbol: String {
        switch self {
        case .screenTime: "hourglass"
        case .knowledge: "brain"
        case .biome: "waveform.path.ecg"
        case .live: "dot.radiowaves.left.and.right"
        case .sample: "wand.and.stars"
        }
    }
}

enum SourceStatus: Equatable, Sendable {
    case notChecked
    case denied          // blocked by privacy protection (needs Full Disk Access)
    case missing         // the store does not exist on this Mac
    case empty           // readable, but no app usage in it
    case ready(Int)      // rows read
    case failed(String)
    case locked          // protected by macOS beyond Full Disk Access

    var isUsable: Bool { if case .ready = self { return true } else { return false } }
}

// MARK: - Derived statistics

struct AppUsage: Identifiable, Hashable {
    var bundleID: String
    var seconds: TimeInterval
    var hourly: [TimeInterval]          // 24 buckets
    var category: Category
    var sessions: Int
    var notifications: Int
    var id: String { bundleID }
}

struct Insight: Identifiable, Hashable {
    var symbol: String
    var tint: Color
    var text: String
    var id: String { text }
}

struct DayStats {
    var day: Date
    var total: TimeInterval = 0
    var apps: [AppUsage] = []
    /// hourly[h][category] seconds
    var hourly: [[Category: TimeInterval]] = Array(repeating: [:], count: 24)
    var categories: [(Category, TimeInterval)] = []
    var focusScore: Double = 0
    var longestFocus: TimeInterval = 0
    var longestFocusStart: Date?
    var deepTime: TimeInterval = 0
    var switches: Int?
    var firstUse: Date?
    var lastUse: Date?
    var notifications: Int?
    var websites: [(String, TimeInterval)] = []
    var sessions: [UsageSlice] = []      // precise sessions within the day (clipped)
    var precise: Bool = false

    static func empty(_ day: Date) -> DayStats { DayStats(day: day) }

    func hourTotal(_ h: Int) -> TimeInterval { hourly[h].values.reduce(0, +) }

    var peakHour: Int? {
        guard total > 0 else { return nil }
        return (0..<24).max { hourTotal($0) < hourTotal($1) }
    }

    func dominant(hour h: Int) -> Category? {
        hourly[h].max { $0.value < $1.value }?.key
    }

    func app(_ id: String?) -> AppUsage? {
        guard let id else { return nil }
        return apps.first { $0.bundleID == id }
    }
}

// MARK: - Computation

@MainActor
enum StatsEngine {
    static func make(day: Date, batch: UsageBatch, calendar cal: Calendar = .current) -> DayStats {
        let dayStart = cal.startOfDay(for: day)
        let dayEnd = cal.date(byAdding: .day, value: 1, to: dayStart)!
        var stats = DayStats(day: dayStart)

        let catalog = AppCatalog.shared
        var perApp: [String: AppUsage] = [:]
        var clipped: [UsageSlice] = []

        for s in batch.apps where s.end > dayStart && s.start < dayEnd {
            if AppCatalog.ignored(s.bundleID) { continue }
            let a = max(s.start, dayStart), b = min(s.end, dayEnd)
            let dur = b.timeIntervalSince(a)
            guard dur > 0 else { continue }
            var c = s; c.start = a; c.duration = dur
            clipped.append(c)

            let cat = catalog.category(for: s.bundleID)
            var entry = perApp[s.bundleID] ?? AppUsage(bundleID: s.bundleID, seconds: 0, hourly: Array(repeating: 0, count: 24), category: cat, sessions: 0, notifications: 0)
            entry.seconds += dur
            entry.sessions += 1
            // distribute across hour buckets
            var cursor = a
            while cursor < b {
                let h = cal.component(.hour, from: cursor)
                // The interval, not "set hour to h": when clocks go back, 2 AM happens twice and setting the hour
                // would jump to the first one, moving the cursor backwards forever.
                let next = min(b, cal.dateInterval(of: .hour, for: cursor)?.end ?? cursor.addingTimeInterval(3600))
                let part = next.timeIntervalSince(cursor)
                entry.hourly[h] += part
                stats.hourly[h][cat, default: 0] += part
                cursor = next
            }
            perApp[s.bundleID] = entry
        }

        // notifications
        let notes = batch.notifications.filter { $0.start >= dayStart && $0.start < dayEnd }
        if !batch.notifications.isEmpty {
            stats.notifications = notes.reduce(0) { $0 + $1.count }
            for n in notes { perApp[n.bundleID]?.notifications += n.count }
        }

        stats.apps = perApp.values.sorted { $0.seconds > $1.seconds }
        stats.total = stats.apps.reduce(0) { $0 + $1.seconds }

        var catTotals: [Category: TimeInterval] = [:]
        for a in stats.apps { catTotals[a.category, default: 0] += a.seconds }
        stats.categories = catTotals.sorted { $0.value > $1.value }

        // focus score
        let scored = stats.apps.filter { $0.category != .system }
        let denom = scored.reduce(0) { $0 + $1.seconds }
        if denom > 0 {
            let num = scored.reduce(0) { $0 + $1.seconds * $1.category.focusWeight }
            stats.focusScore = (num / denom) * 100
        }
        stats.deepTime = stats.apps.filter { $0.category.isDeep }.reduce(0) { $0 + $1.seconds }

        clipped.sort { $0.start < $1.start }
        stats.firstUse = clipped.first?.start
        stats.lastUse = clipped.map(\.end).max()

        let precise = clipped.filter(\.precise)
        stats.precise = !precise.isEmpty && precise.count * 2 >= clipped.count
        if stats.precise {
            stats.sessions = precise
            // context switches
            var switches = 0
            var last: String?
            for s in precise where s.duration >= 2 {
                if let l = last, l != s.bundleID { switches += 1 }
                last = s.bundleID
            }
            stats.switches = switches
            // fragmentation lightly lowers the score
            let hours = max(stats.total / 3600, 0.5)
            let perHour = Double(switches) / hours
            stats.focusScore *= 1 - min(0.18, max(0, perHour - 20) / 300)

            // longest deep-focus run: deep sessions, tolerating short detours (<90s) and gaps (<2 min)
            var runStart: Date?, runEnd: Date?, runDeep: TimeInterval = 0
            var best: TimeInterval = 0, bestStart: Date?
            func closeRun() {
                if runDeep > best, let rs = runStart { best = runDeep; bestStart = rs }
                runStart = nil; runEnd = nil; runDeep = 0
            }
            for s in precise {
                let deep = catalog.category(for: s.bundleID).isDeep
                if deep {
                    if let re = runEnd, s.start.timeIntervalSince(re) <= 120 {
                        runEnd = s.end; runDeep += s.duration
                    } else {
                        closeRun(); runStart = s.start; runEnd = s.end; runDeep = s.duration
                    }
                } else if s.duration < 90, runEnd != nil {
                    runEnd = s.end
                } else {
                    closeRun()
                }
            }
            closeRun()
            stats.longestFocus = best
            stats.longestFocusStart = bestStart
        } else {
            // hourly fallback: consecutive hours with >= 35 deep minutes
            var best: TimeInterval = 0, bestStart: Int?
            var cur: TimeInterval = 0, curStart: Int?
            for h in 0..<24 {
                let deep = stats.hourly[h].filter { $0.key.isDeep }.values.reduce(0, +)
                if deep >= 35 * 60 {
                    if curStart == nil { curStart = h }
                    cur += deep
                    if cur > best { best = cur; bestStart = curStart }
                } else { cur = 0; curStart = nil }
            }
            stats.longestFocus = best
            if let h = bestStart { stats.longestFocusStart = cal.date(bySettingHour: h, minute: 0, second: 0, of: dayStart) }
        }

        // websites
        var sites: [String: TimeInterval] = [:]
        for w in batch.web where w.start >= dayStart && w.start < dayEnd {
            sites[w.domain, default: 0] += w.duration
        }
        stats.websites = sites.sorted { $0.value > $1.value }

        return stats
    }

    static func insights(day: DayStats, average: TimeInterval, isToday: Bool) -> [Insight] {
        var out: [Insight] = []
        guard day.total > 60 else {
            return [Insight(symbol: "moon.stars", tint: .indigo, text: isToday ? "A quiet sky so far. Usage will appear as you work." : "No screen time recorded for this day.")]
        }
        let catalog = AppCatalog.shared

        if let h = day.peakHour {
            let top = day.apps.max { $0.hourly[h] < $1.hourly[h] }
            let topName = top.map { catalog.name(for: $0.bundleID) } ?? ""
            out.append(Insight(symbol: "flame", tint: Category.social.color,
                               text: "Peak hour was \(Fmt.hour(h)): \(Fmt.duration(day.hourTotal(h))), mostly \(topName)."))
        }
        if day.longestFocus >= 20 * 60, let s = day.longestFocusStart {
            out.append(Insight(symbol: "scope", tint: Category.develop.color,
                               text: "Longest deep-focus run: \(Fmt.duration(day.longestFocus)), starting \(Fmt.time(s))."))
        } else {
            out.append(Insight(symbol: "scope", tint: Category.develop.color,
                               text: "No deep-focus stretch over 20m. Try one notification-free block."))
        }
        if average > 0 {
            let diff = day.total - average
            let word = diff >= 0 ? "over" : "under"
            if abs(diff) >= 10 * 60 {
                out.append(Insight(symbol: diff >= 0 ? "arrow.up.right" : "arrow.down.right", tint: diff >= 0 ? Category.play.color : Category.connect.color,
                                   text: "\(Fmt.duration(abs(diff))) \(word) your daily average of \(Fmt.duration(average))\(isToday ? " so far" : "")."))
            } else {
                out.append(Insight(symbol: "equal", tint: Category.connect.color, text: "Right on your daily average of \(Fmt.duration(average))."))
            }
        }
        if let switches = day.switches, switches > 0 {
            let every = day.total / Double(switches) / 60
            out.append(Insight(symbol: "arrow.triangle.swap", tint: Category.work.color,
                               text: "\(switches) app switches, about one every \(String(format: every < 10 ? "%.1f" : "%.0f", every)) min."))
        } else if let top = day.apps.first {
            let share = Int((top.seconds / day.total * 100).rounded())
            out.append(Insight(symbol: "chart.pie", tint: top.category.color,
                               text: "\(catalog.name(for: top.bundleID)) took \(share)% of your screen time."))
        }
        let late = (23..<24).reduce(0.0) { $0 + day.hourTotal($1) } + (0..<4).reduce(0.0) { $0 + day.hourTotal($1) }
        if late >= 15 * 60 {
            out.append(Insight(symbol: "moon.zzz", tint: Category.work.color, text: "\(Fmt.duration(late)) on screen between 11 PM and 4 AM."))
        }
        return Array(out.prefix(4))
    }
}

// MARK: - Formatting

enum Fmt {
    static func duration(_ t: TimeInterval) -> String {
        let m = Int((t / 60).rounded())
        if t > 0 && m == 0 { return "<1m" }
        let h = m / 60, r = m % 60
        if h == 0 { return "\(r)m" }
        return r == 0 ? "\(h)h" : "\(h)h \(r)m"
    }

    static func durationParts(_ t: TimeInterval) -> (String, String, String?, String?) {
        let m = Int((t / 60).rounded())
        let h = m / 60, r = m % 60
        if h == 0 { return ("\(r)", "m", nil, nil) }
        return ("\(h)", "h", "\(r)", "m")
    }

    static func hour(_ h: Int) -> String {
        let hh = h % 12 == 0 ? 12 : h % 12
        return "\(hh) \(h < 12 ? "AM" : "PM")"
    }

    static func shortHour(_ h: Int) -> String {
        let hh = h % 12 == 0 ? 12 : h % 12
        return "\(hh)\(h < 12 ? "a" : "p")"
    }

    static func time(_ d: Date) -> String {
        d.formatted(date: .omitted, time: .shortened)
    }
}

// MARK: - App catalog (names, icons, categories)

@MainActor
final class AppCatalog {
    static let shared = AppCatalog()

    private var nameCache: [String: String] = [:]
    private var iconCache: [String: NSImage] = [:]
    private var catCache: [String: Category] = [:]

    nonisolated static func ignored(_ id: String) -> Bool {
        let lower = id.lowercased()
        let system: Set<String> = [Brand.bundleID.lowercased(), Brand.legacyBundleID, "com.apple.loginwindow", "com.apple.dock", "com.apple.securityagent",
                                   "com.apple.usernotificationcenter", "com.apple.coreservices.uiagent", "com.apple.systemuiserver",
                                   "com.apple.notificationcenterui", "com.apple.controlcenter", "com.apple.wallpaper.agent",
                                   "com.apple.windowmanager", "com.apple.coreauthui", "com.apple.localauthentication.uiagent",
                                   "com.apple.universalcontrol", "com.apple.spotlight", "com.apple.accessibility.universalaccessauthwarn",
                                   "com.apple.preferences.extensions.pane", "com.apple.backgroundtaskmanagementagent"]
        return system.contains(lower) || lower.hasPrefix("com.apple.screensaver") || lower.hasSuffix(".uiagent") || (lower.hasPrefix("com.apple.") && lower.hasSuffix("agent"))
    }

    func url(for id: String) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
    }

    func name(for id: String) -> String {
        if let n = nameCache[id] { return n }
        var name: String
        if let url = url(for: id) {
            name = FileManager.default.displayName(atPath: url.path)
            if name.hasSuffix(".app") { name = String(name.dropLast(4)) }
        } else if let known = Self.knownNames[id.lowercased()] {
            name = known
        } else {
            let last = id.split(separator: ".").last.map(String.init) ?? id
            name = last.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
            name = name.prefix(1).uppercased() + name.dropFirst()
        }
        nameCache[id] = name
        return name
    }

    func icon(for id: String) -> NSImage? {
        if let i = iconCache[id] { return i }
        guard let url = url(for: id) else { return nil }
        let img = NSWorkspace.shared.icon(forFile: url.path)
        img.size = NSSize(width: 128, height: 128)
        iconCache[id] = img
        return img
    }

    func category(for id: String) -> Category {
        if let c = catCache[id] { return c }
        let c = Self.heuristic(id) ?? lsCategory(id) ?? .other
        catCache[id] = c
        return c
    }

    private func lsCategory(_ id: String) -> Category? {
        guard let url = url(for: id), let info = Bundle(url: url)?.infoDictionary,
              let type = info["LSApplicationCategoryType"] as? String else { return nil }
        let t = type.lowercased()
        if t.contains("developer-tools") { return .develop }
        if t.contains("graphics-design") || t.contains("photography") || t.contains("video") { return .create }
        if t.contains("social-networking") { return .social }
        if t.contains("games") || t.contains("entertainment") || t.contains("sports") { return .play }
        if t.contains("music") { return .play }
        if t.contains("productivity") || t.contains("business") || t.contains("finance") || t.contains("education") || t.contains("reference") { return .work }
        if t.contains("utilities") { return .system }
        return nil
    }

    nonisolated static func heuristic(_ id: String) -> Category? {
        let s = id.lowercased()
        func has(_ keys: [String]) -> Bool { keys.contains { s.contains($0) } }
        if has(["claude", "openai.chat", "chatgpt", "copilot", "perplexity", "gemini"]) { return .ai }
        if has(["xcode", "vscode", "visualstudio", "jetbrains", "terminal", "iterm", "warp", "sublime", "nova", "cursor", "zed", "antigravity", "tower", "github", "sourcetree", "postman", "dash", "simulator", "browserstack", "t3", "docker", "intellij", "pycharm", "android"]) { return .develop }
        if has(["safari", "chrome", "firefox", "edgemac", "microsoft.edge", "arc", "brave", "opera", "vivaldi", "orion"]) { return .browse }
        if has(["teams", "slack", "whatsapp", "telegram", "discord", "messages", "ichat", "mail", "outlook", "zoom", "webex", "facetime", "signal", "skype", "spark"]) { return .connect }
        if has(["twitter", "tweetbot", "ivory", "mastodon", "instagram", "facebook", "reddit", "threads", "linkedin"]) { return .social }
        if has(["music", "spotify", "vlc", "iina", "tv", "netflix", "podcasts", "youtube", "plex", "steam", "game", "infuse"]) { return .play }
        if has(["figma", "sketch", "blender", "photoshop", "illustrator", "lightroom", "finalcut", "logic", "davinci", "affinity", "pixelmator", "procreate", "aftereffects", "premiere", "garageband", "imovie", "motion", "canva"]) { return .create }
        if has(["word", "excel", "powerpoint", "onenote", "pages", "numbers", "keynote", "notes", "notion", "obsidian", "bear", "acrobat", "preview", "reminders", "calendar", "ical", "things", "todoist", "omnifocus", "craft", "linear", "office", "onedrive", "drive", "dropbox"]) { return .work }
        if has(["finder", "systempreferences", "systemsettings", "activitymonitor", "appstore", "console", "diskutility", "installer", "loginwindow", "controlcenter", "spotlight", "archiveutility"]) { return .system }
        return nil
    }

    static let knownNames: [String: String] = [
        "com.apple.mobilesafari": "Safari", "com.apple.mobileslideshow": "Photos", "com.apple.mobilemail": "Mail",
        "com.apple.mobilesms": "Messages", "com.apple.mobilephone": "Phone", "com.burbn.instagram": "Instagram",
        "com.zhiliaoapp.musically": "TikTok", "com.google.ios.youtube": "YouTube", "net.whatsapp.whatsapp": "WhatsApp",
        "com.atebits.tweetie2": "X", "com.spotify.client": "Spotify", "com.reddit.reddit": "Reddit",
        "com.microsoft.teams2": "Microsoft Teams", "com.anthropic.claudefordesktop": "Claude",
    ]
}
