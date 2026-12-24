import AppKit
import Darwin
import Observation

/// One AI assistant or developer tool on this Mac.
struct StackApp: Identifiable, Hashable {
    enum Kind: String { case ai, ide }
    var id: String          // bundle id
    var name: String
    var url: URL?
    var kind: Kind
}

struct Workspace: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var symbol: String
    var apps: [String]
}

/// How you move between AI assistants and editors during a day.
struct HandoffStats {
    var precise = false
    var handoffs = 0                    // AI → IDE or IDE → AI switches within a short gap
    var medianIDEStint: TimeInterval?   // time in the editor between two AI visits
    var medianAIStint: TimeInterval?    // time with the assistant per visit
    var topPairs: [(ai: String, ide: String, count: Int)] = []
    var pairedHours = 0                 // hourly fallback: hours with both AI and IDE use
    var aiTime: TimeInterval = 0
    var ideTime: TimeInterval = 0
}

@MainActor
@Observable
final class StackStore {
    static let shared = StackStore()

    private(set) var apps: [StackApp] = []
    private(set) var running: [String: NSRunningApplication] = [:]
    private(set) var memory: [String: UInt64] = [:]     // physical footprint, bytes
    var workspaces: [Workspace] { didSet { saveWorkspaces() } }

    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []

    private init() {
        if let data = UserDefaults.standard.data(forKey: "workspaces"),
           let w = try? JSONDecoder().decode([Workspace].self, from: data) {
            workspaces = w
        } else {
            workspaces = []
        }
        discover()
        refreshRunning()
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.didHideApplicationNotification, NSWorkspace.didUnhideApplicationNotification] {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { StackStore.shared.refreshRunning() }
            })
        }
    }

    // MARK: Discovery

    nonisolated static func classify(id: String, name: String) -> StackApp.Kind? {
        let n = name.lowercased()
        if AppCatalog.heuristic(id) == .ai { return .ai }
        if ["chatgpt", "claude", "copilot", "gemini", "perplexity", "ollama", "lm studio", "msty", "poe", "grok", "deepseek", "mistral", "jan"].contains(where: { n == $0 || n.hasPrefix($0 + " ") || n.hasSuffix(" " + $0) }) { return .ai }
        let devNames = ["xcode", "visual studio code", "cursor", "windsurf", "zed", "antigravity", "intellij", "pycharm", "webstorm", "goland",
                        "clion", "rider", "android studio", "fleet", "nova", "sublime text", "bbedit", "terminal", "iterm", "warp", "ghostty",
                        "t3 code", "github desktop", "tower", "fork", "sourcetree", "docker", "postman", "insomnia", "kiro", "trae", "void"]
        if devNames.contains(where: { n.hasPrefix($0) }) { return .ide }
        if AppCatalog.heuristic(id) == .develop { return .ide }
        return nil
    }

    func discover() {
        var found: [String: StackApp] = [:]
        let fm = FileManager.default
        let roots = ["/Applications", NSHomeDirectory() + "/Applications", "/System/Applications/Utilities", "/Applications/Utilities"]
        for root in roots {
            guard let items = try? fm.contentsOfDirectory(atPath: root) else { continue }
            for item in items where item.hasSuffix(".app") {
                let url = URL(fileURLWithPath: root).appendingPathComponent(item)
                guard let b = Bundle(url: url), let id = b.bundleIdentifier, id != Bundle.main.bundleIdentifier else { continue }
                let name = (b.infoDictionary?["CFBundleDisplayName"] as? String) ?? (b.infoDictionary?["CFBundleName"] as? String) ?? String(item.dropLast(4))
                if let kind = Self.classify(id: id, name: String(item.dropLast(4))) ?? Self.classify(id: id, name: name) {
                    found[id] = StackApp(id: id, name: String(item.dropLast(4)), url: url, kind: kind)
                }
            }
        }
        apps = found.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        // Suggest one only the first time, so a workspace you delete stays deleted.
        if UserDefaults.standard.data(forKey: "workspaces") == nil { seedWorkspace() }
    }

    func apps(_ kind: StackApp.Kind) -> [StackApp] { apps.filter { $0.kind == kind } }

    func kind(of id: String) -> StackApp.Kind? {
        if let a = apps.first(where: { $0.id == id }) { return a.kind }
        switch AppCatalog.shared.category(for: id) {
        case .ai: return .ai
        case .develop: return .ide
        default: return nil
        }
    }

    private func seedWorkspace() {
        let usage = UsageStore.shared.weekApps
        func top(_ k: StackApp.Kind) -> String? {
            usage.first { kind(of: $0.bundleID) == k }?.bundleID ?? apps(k).first?.id
        }
        var set: [String] = []
        if let a = top(.ai) { set.append(a) }
        if let i = top(.ide) { set.append(i) }
        if apps.contains(where: { $0.id == "com.apple.Terminal" }), !set.contains("com.apple.Terminal") { set.append("com.apple.Terminal") }
        if set.count >= 2 { workspaces = [Workspace(name: "Build with AI", symbol: "hammer", apps: set)] }
    }

    private func saveWorkspaces() {
        if let d = try? JSONEncoder().encode(workspaces) { UserDefaults.standard.set(d, forKey: "workspaces") }
    }

    // MARK: Live state

    func refreshRunning() {
        var map: [String: NSRunningApplication] = [:]
        for app in NSWorkspace.shared.runningApplications {
            if let id = app.bundleIdentifier, apps.contains(where: { $0.id == id }) { map[id] = app }
        }
        running = map
    }

    func startMonitoring() {
        discover()   // apps installed since launch
        refreshRunning()
        sampleMemory()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { _ in
            MainActor.assumeIsolated { StackStore.shared.sampleMemory() }
        }
    }

    func stopMonitoring() { timer?.invalidate(); timer = nil }

    /// Sums the memory footprint of every process living inside each app bundle (helpers included).
    func sampleMemory() {
        let bundles: [(String, String)] = apps.compactMap { a in
            guard running[a.id] != nil, let u = a.url else { return nil }
            return (a.id, u.path + "/")
        }
        guard !bundles.isEmpty else { memory = [:]; return }
        Task.detached(priority: .utility) {
            let result = Self.footprints(bundles)
            await MainActor.run { StackStore.shared.memory = result }
        }
    }

    nonisolated static func footprints(_ bundles: [(String, String)]) -> [String: UInt64] {
        var out: [String: UInt64] = [:]
        for p in processes() {
            if let match = bundles.first(where: { p.path.hasPrefix($0.1) }) { out[match.0, default: 0] += p.bytes }
        }
        return out
    }

    /// Every process we may look at, with its program and how much memory it really holds.
    nonisolated static func processes() -> [(path: String, bytes: UInt64)] {
        var pids = [pid_t](repeating: 0, count: 8192)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        guard count > 0 else { return [] }
        var out: [(path: String, bytes: UInt64)] = []
        var pathBuf = [CChar](repeating: 0, count: 4096)
        for pid in pids.prefix(Int(count)) where pid > 0 {
            let len = proc_pidpath(pid, &pathBuf, UInt32(pathBuf.count))
            guard len > 0 else { continue }
            var info = rusage_info_current()
            let ok = withUnsafeMutablePointer(to: &info) { ptr in
                ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_CURRENT, $0) }
            }
            if ok == 0 { out.append((String(cString: pathBuf), info.ri_phys_footprint)) }
        }
        return out
    }

    // MARK: Actions

    func open(_ id: String) {
        if let app = running[id] {
            app.unhide()
            app.activate()
        } else if let url = apps.first(where: { $0.id == id })?.url ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    func hide(_ id: String) { running[id]?.hide() }
    func quit(_ id: String) { running[id]?.terminate() }

    func launch(_ w: Workspace, focus: Bool) {
        for id in w.apps {
            if let url = apps.first(where: { $0.id == id })?.url ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                let cfg = NSWorkspace.OpenConfiguration()
                cfg.activates = id == w.apps.first
                NSWorkspace.shared.openApplication(at: url, configuration: cfg)
            }
        }
        guard focus else { return }
        let keep = Set(w.apps + [Bundle.main.bundleIdentifier ?? "", "com.apple.finder"])
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            if let id = app.bundleIdentifier, !keep.contains(id) { app.hide() }
        }
    }

    // MARK: Analysis

    func handoffs(for day: DayStats) -> HandoffStats {
        var h = HandoffStats()
        for a in day.apps {
            switch kind(of: a.bundleID) {
            case .ai: h.aiTime += a.seconds
            case .ide: h.ideTime += a.seconds
            case nil: break
            }
        }
        guard day.precise else {
            h.pairedHours = (0..<24).filter { hr in
                let ai = day.apps.filter { kind(of: $0.bundleID) == .ai }.reduce(0) { $0 + $1.hourly[hr] }
                let ide = day.apps.filter { kind(of: $0.bundleID) == .ide }.reduce(0) { $0 + $1.hourly[hr] }
                return ai >= 300 && ide >= 300
            }.count
            return h
        }
        h.precise = true
        // Collapse sessions into runs of the same side (AI or IDE), skipping brief detours (< 60s).
        struct Run { var kind: StackApp.Kind; var app: String; var start: Date; var end: Date }
        var runs: [Run] = []
        for s in day.sessions {
            // other apps don't join or break runs; long gaps are excluded by the 2-minute rule below
            guard let k = kind(of: s.bundleID) else { continue }
            if var last = runs.last, last.kind == k, s.start.timeIntervalSince(last.end) <= 120 {
                last.end = s.end; runs[runs.count - 1] = last
            } else {
                runs.append(Run(kind: k, app: s.bundleID, start: s.start, end: s.end))
            }
        }
        var ideStints: [TimeInterval] = [], aiStints: [TimeInterval] = []
        var pairs: [String: Int] = [:]
        for i in 1..<max(runs.count, 1) where runs.count > 1 {
            let a = runs[i - 1], b = runs[i]
            guard a.kind != b.kind, b.start.timeIntervalSince(a.end) <= 120 else { continue }
            h.handoffs += 1
            let aiApp = a.kind == .ai ? a.app : b.app
            let ideApp = a.kind == .ide ? a.app : b.app
            pairs["\(aiApp)|\(ideApp)", default: 0] += 1
        }
        for (i, r) in runs.enumerated() {
            let d = r.end.timeIntervalSince(r.start)
            if r.kind == .ai { aiStints.append(d) }
            // an IDE stint bracketed by AI visits is one "prompt loop"
            if r.kind == .ide, i > 0, i < runs.count - 1, runs[i - 1].kind == .ai, runs[i + 1].kind == .ai { ideStints.append(d) }
        }
        func median(_ xs: [TimeInterval]) -> TimeInterval? {
            guard !xs.isEmpty else { return nil }
            let s = xs.sorted(); return s[s.count / 2]
        }
        h.medianIDEStint = median(ideStints)
        h.medianAIStint = median(aiStints)
        h.topPairs = pairs.sorted { $0.value > $1.value }.prefix(3).map { kv in
            let parts = kv.key.split(separator: "|").map(String.init)
            return (parts.first ?? "", parts.count > 1 ? parts[1] : "", kv.value)
        }
        return h
    }

    /// Days used in the last 7 (from the usage store's per-app history).
    func daysUsed(_ id: String) -> Int {
        (UsageStore.shared.appHistory[id] ?? []).filter { $0 >= 60 }.count
    }

    /// Running stack apps that haven't been used for a while but hold a lot of memory.
    func idleHeavy(day: DayStats) -> [(String, UInt64, TimeInterval)] {
        let now = Date()
        return running.keys.compactMap { id in
            guard let mem = memory[id], mem > 400 * 1024 * 1024 else { return nil }
            if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == id { return nil }
            let lastUse = day.sessions.filter { $0.bundleID == id }.map(\.end).max()
            let idle = lastUse.map { now.timeIntervalSince($0) } ?? 3 * 3600
            return idle >= 45 * 60 ? (id, mem, idle) : nil
        }
        .sorted { $0.1 > $1.1 }
    }

    nonisolated static func bytes(_ b: UInt64) -> String {
        let gb = Double(b) / 1_073_741_824
        return gb >= 1 ? String(format: "%.1f GB", gb) : String(format: "%.0f MB", Double(b) / 1_048_576)
    }
}
