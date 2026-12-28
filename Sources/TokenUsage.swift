import SwiftUI
import Foundation
import SQLite3
import CryptoKit

// MARK: - Model

/// AI coding tools that keep per-request token counts on disk. Read-only, local files only.
enum AIHarness: String, Codable, CaseIterable, Sendable {
    case claudeCode, codex, antigravity, copilot

    var name: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        case .antigravity: "Antigravity"
        case .copilot: "Copilot CLI"
        }
    }

    var color: Color {
        let light = Theme.current.isLight
        return switch self {
        case .claudeCode: Theme.hex(light ? 0xC8643A : 0xE8875F)
        case .codex: Theme.hex(light ? 0x1F8F68 : 0x5BC9A0)
        case .antigravity: Theme.hex(light ? 0x2F6FD0 : 0x6E9BFF)
        case .copilot: Theme.hex(light ? 0x7A5BB0 : 0xA98FD6)
        }
    }

    var symbol: String {
        switch self {
        case .claudeCode: "asterisk"
        case .codex: "chevron.left.forwardslash.chevron.right"
        case .antigravity: "arrow.up.forward.circle"
        case .copilot: "terminal"
        }
    }

    /// Where its logs live, for the "where does this come from" note.
    var source: String {
        switch self {
        case .claudeCode: "~/.claude/projects"
        case .codex: "~/.codex/sessions"
        case .antigravity: "~/.gemini/antigravity"
        case .copilot: "~/.copilot/session-state"
        }
    }
}

/// One model request. `input` is new (uncached) prompt tokens; cache reads and writes are kept apart
/// because tools count them differently and they cost very different amounts.
/// A month can hold a hundred thousand of these, in several lists at once, so they're shared rather than copied.
final class TokenRecord: Codable, Sendable {
    /// The tool and its request ID, boiled down to 16 bytes. Only ever compared.
    let key: Key
    let h: AIHarness
    let t: Double
    let model: String
    let project: String?
    let input: Int
    let cacheRead: Int
    let cacheWrite: Int
    let output: Int
    /// The part of `cacheWrite` kept for an hour, which costs more.
    let cacheWriteLong: Int?
    /// Claude's fast mode, at twice the price.
    let fast: Bool?
    var total: Int { input + cacheRead + cacheWrite + output }

    struct Key: Hashable, Sendable {
        let a: UInt64, b: UInt64
        init(_ h: AIHarness, _ id: String) {
            (a, b) = Insecure.MD5.hash(data: Data("\(h.rawValue):\(id)".utf8)).withUnsafeBytes { ($0.loadUnaligned(as: UInt64.self), $0.loadUnaligned(fromByteOffset: 8, as: UInt64.self)) }
        }
        init(a: UInt64, b: UInt64) { self.a = a; self.b = b }
    }

    init(id: String, h: AIHarness, t: Double, model: String, project: String?, input: Int, cacheRead: Int, cacheWrite: Int, output: Int,
         cacheWriteLong: Int? = nil, fast: Bool? = nil) {
        key = Key(h, id)
        self.h = h; self.t = t; self.input = input; self.cacheRead = cacheRead; self.cacheWrite = cacheWrite; self.output = output
        self.model = Names.shared(model); self.project = project.map(Names.shared)
        self.cacheWriteLong = cacheWriteLong; self.fast = fast
    }

    private enum CodingKeys: String, CodingKey { case id, a, b, h, t, model, project, input, cacheRead, cacheWrite, output, cacheWriteLong, fast }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        h = try c.decode(AIHarness.self, forKey: .h)
        // Caches written before 1.2 hold the whole ID.
        if let id = try c.decodeIfPresent(String.self, forKey: .id) { key = Key(h, id) }
        else { key = Key(a: try c.decode(UInt64.self, forKey: .a), b: try c.decode(UInt64.self, forKey: .b)) }
        t = try c.decode(Double.self, forKey: .t)
        model = Names.shared(try c.decode(String.self, forKey: .model))
        project = try c.decodeIfPresent(String.self, forKey: .project).map(Names.shared)
        input = try c.decode(Int.self, forKey: .input); output = try c.decode(Int.self, forKey: .output)
        cacheRead = try c.decode(Int.self, forKey: .cacheRead); cacheWrite = try c.decode(Int.self, forKey: .cacheWrite)
        cacheWriteLong = try c.decodeIfPresent(Int.self, forKey: .cacheWriteLong); fast = try c.decodeIfPresent(Bool.self, forKey: .fast)
    }

    func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: CodingKeys.self)
        try c.encode(key.a, forKey: .a); try c.encode(key.b, forKey: .b)
        try c.encode(h, forKey: .h); try c.encode(t, forKey: .t); try c.encode(model, forKey: .model); try c.encodeIfPresent(project, forKey: .project)
        try c.encode(input, forKey: .input); try c.encode(cacheRead, forKey: .cacheRead); try c.encode(cacheWrite, forKey: .cacheWrite); try c.encode(output, forKey: .output)
        try c.encodeIfPresent(cacheWriteLong, forKey: .cacheWriteLong); try c.encodeIfPresent(fast, forKey: .fast)
    }

    /// The same few models and projects come back in every record: keep each name once.
    private enum Names {
        nonisolated(unsafe) private static var known: Set<String> = []
        private static let lock = NSLock()
        static func shared(_ s: String) -> String {
            guard s.utf8.count > 15 else { return s }     // short ones live inside the record itself
            return lock.withLock { known.insert(s).memberAfterInsert }
        }
    }
}

struct TokenTotals: Sendable {
    var input = 0, cacheRead = 0, cacheWrite = 0, output = 0, requests = 0
    var total: Int { input + cacheRead + cacheWrite + output }
    /// Estimated at public API prices. Tokens from models without a known price are in `unpriced` and not in here.
    var cost = 0.0
    var unpriced = 0
    /// Share of the prompt served from cache.
    var cacheHit: Double {
        let prompt = input + cacheRead + cacheWrite
        return prompt > 0 ? Double(cacheRead) / Double(prompt) : 0
    }
    mutating func add(_ r: TokenRecord) {
        input += r.input; cacheRead += r.cacheRead; cacheWrite += r.cacheWrite; output += r.output; requests += 1
        if let p = TokenPrice.of(r.model) { cost += p.cost(r) } else { unpriced += r.total }
    }
    static func + (a: TokenTotals, b: TokenTotals) -> TokenTotals {
        TokenTotals(input: a.input + b.input, cacheRead: a.cacheRead + b.cacheRead, cacheWrite: a.cacheWrite + b.cacheWrite,
                    output: a.output + b.output, requests: a.requests + b.requests,
                    cost: a.cost + b.cost, unpriced: a.unpriced + b.unpriced)
    }
}

/// The Claude desktop app's own record of plan usage (5-hour and weekly windows), when recent.
struct ClaudePlan: Sendable {
    var fiveHour: Double
    var week: Double
    var at: Date
}

// MARK: - Store

@MainActor @Observable
final class TokenStore {
    static let shared = TokenStore()

    private(set) var records: [TokenRecord] = []
    private(set) var byDay: [Date: [AIHarness: TokenTotals]] = [:]
    private(set) var scanning = false
    private(set) var lastScan: Date?
    private(set) var plan: ClaudePlan?
    private(set) var burn = BurnState()
    private var timer: Timer?
    /// Tokens a minute for the menu bar, while an AI tool is busy.
    private(set) var menuRate: Double?

    /// What the last scan found. Publishing it lays out and draws the whole AI & Code page again, even in a minimized
    /// window, so it waits here until someone can see it. The menu bar and the alerts don't wait.
    private struct Latest {
        var records: [TokenRecord] = [], byDay: [Date: [AIHarness: TokenTotals]] = [:], plan: ClaudePlan?, burn = BurnState()
        var demo: Bool?          // nil before the first scan
        var at: Date?
        var newRecords = false   // not shown yet
    }
    @ObservationIgnored private var latest = Latest()
    @ObservationIgnored private var busy = false

    /// Called after a scan, and when the window comes into view.
    func showLatest() {
        guard Motion.shared.visible, latest.at != lastScan else { return }
        if latest.newRecords { records = latest.records; byDay = latest.byDay; latest.newRecords = false }
        plan = latest.plan
        burn = latest.burn
        lastScan = latest.at
    }

    var harnesses: [AIHarness] { AIHarness.allCases.filter { h in byDay.values.contains { $0[h] != nil } } }

    func start() {
        // Give launch a head start, then refresh every five minutes.
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { self.refresh() }
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
            MainActor.assumeIsolated {
                let s = TokenStore.shared
                // Every minute while an AI tool is busy, every five minutes otherwise.
                let due = s.latest.burn.active || s.latest.at.map { Date().timeIntervalSince($0) >= 290 } ?? true
                if due { s.refresh() }
            }
        }
        timer?.tolerance = 5
    }

    func refresh() {
        guard !busy else { return }
        busy = true
        if Motion.shared.visible { scanning = true }
        let demo = UsageStore.shared.demo
        let have = latest.demo == demo ? latest.records : nil
        Task.detached(priority: .utility) {
            // Sample mode shows made-up projects, so screenshots and demos never reveal real work.
            let new = demo ? TokenDemo.make() : TokenScanner.run(always: have == nil)
            let byDay = new.map(Self.bucket)
            let burn = BurnMath.compute(new ?? have ?? [])
            let plan = demo ? nil : TokenScanner.claudePlan()
            await MainActor.run {
                let store = TokenStore.shared
                if UsageStore.shared.demo != demo {
                    // Sample data was switched while this scan ran: don't show real projects in it, or the reverse.
                    store.busy = false
                    store.refresh()
                    return
                }
                // Nothing new: leave them be, so nothing on screen is worked out again.
                if let new, let byDay { store.latest.records = new; store.latest.byDay = byDay; store.latest.newRecords = true }
                store.latest.demo = demo
                store.latest.plan = plan
                store.latest.burn = burn
                store.latest.at = Date()
                store.menuRate = burn.active ? burn.perMinute : nil
                if !demo {
                    BurnAlerts.check(burn)
                    BudgetStore.shared.check((store.latest.byDay[Calendar.current.startOfDay(for: Date())] ?? [:]).values.reduce(TokenTotals(), +))
                }
                store.showLatest()
                store.busy = false
                if store.scanning { store.scanning = false }
            }
        }
    }

    nonisolated static func bucket(_ records: [TokenRecord]) -> [Date: [AIHarness: TokenTotals]] {
        let cal = Calendar.current
        var out: [Date: [AIHarness: TokenTotals]] = [:]
        // They come in order, so the day is only looked up when it changes.
        var day = Date.distantPast, from = 0.0, to = 0.0
        for r in records {
            if r.t < from || r.t >= to {
                day = cal.startOfDay(for: Date(timeIntervalSince1970: r.t))
                from = day.timeIntervalSince1970
                to = cal.date(byAdding: .day, value: 1, to: day)!.timeIntervalSince1970
            }
            out[day, default: [:]][r.h, default: TokenTotals()].add(r)
        }
        return out
    }

    func totals(on day: Date) -> TokenTotals {
        (byDay[Calendar.current.startOfDay(for: day)] ?? [:]).values.reduce(TokenTotals(), +)
    }

    func totals(on day: Date, _ h: AIHarness) -> TokenTotals {
        byDay[Calendar.current.startOfDay(for: day)]?[h] ?? TokenTotals()
    }

    /// Seven days ending on `end`, oldest first.
    func week(endingOn end: Date) -> [(day: Date, per: [AIHarness: TokenTotals])] {
        let cal = Calendar.current
        let last = cal.startOfDay(for: end)
        return (0..<7).reversed().map { off in
            let d = cal.date(byAdding: .day, value: -off, to: last)!
            return (d, byDay[d] ?? [:])
        }
    }

    func weekTotals(endingOn end: Date, _ h: AIHarness? = nil) -> TokenTotals {
        week(endingOn: end).reduce(TokenTotals()) { acc, d in
            acc + (h.map { d.per[$0] ?? TokenTotals() } ?? d.per.values.reduce(TokenTotals(), +))
        }
    }

    private func inWeek(endingOn end: Date) -> [TokenRecord] {
        let cal = Calendar.current
        let stop = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: end))!.timeIntervalSince1970
        let start = cal.date(byAdding: .day, value: -6, to: cal.startOfDay(for: end))!.timeIntervalSince1970
        return records.filter { $0.t >= start && $0.t < stop }
    }

    func projects(endingOn end: Date, limit: Int = 6) -> [(name: String, totals: TokenTotals, top: AIHarness)] {
        var map: [String: (TokenTotals, [AIHarness: Int])] = [:]
        for r in inWeek(endingOn: end) {
            let key = r.project ?? "No project folder"
            var e = map[key] ?? (TokenTotals(), [:])
            e.0.add(r); e.1[r.h, default: 0] += r.total
            map[key] = e
        }
        var rows: [(name: String, totals: TokenTotals, top: AIHarness)] = []
        for (name, e) in map {
            let top = e.1.max { a, b in a.value < b.value }?.key ?? .claudeCode
            rows.append((name: name, totals: e.0, top: top))
        }
        rows.sort { a, b in a.totals.total > b.totals.total }
        return Array(rows.prefix(limit))
    }

    func models(endingOn end: Date, limit: Int = 5) -> [(name: String, totals: TokenTotals, h: AIHarness)] {
        var map: [String: (TokenTotals, AIHarness)] = [:]
        for r in inWeek(endingOn: end) {
            var e = map[r.model] ?? (TokenTotals(), r.h)
            e.0.add(r)
            map[r.model] = e
        }
        var rows: [(name: String, totals: TokenTotals, h: AIHarness)] = map.map { (name: $0.key, totals: $0.value.0, h: $0.value.1) }
        rows.sort { a, b in a.totals.total > b.totals.total }
        return Array(rows.prefix(limit))
    }

    /// Busiest hour of the selected day, for "you burn most tokens at…".
    func peakHour(on day: Date, calendar cal: Calendar = .current) -> (hour: Int, tokens: Int)? {
        Self.peakHour(in: records, on: day, calendar: cal)
    }

    nonisolated static func peakHour(in records: [TokenRecord], on day: Date, calendar cal: Calendar = .current) -> (hour: Int, tokens: Int)? {
        let startDate = cal.startOfDay(for: day)
        guard let endDate = cal.date(byAdding: .day, value: 1, to: startDate) else { return nil }
        let start = startDate.timeIntervalSince1970, end = endDate.timeIntervalSince1970
        var hours = Array(repeating: 0, count: 24)
        for r in records where r.t >= start && r.t < end {
            let h = cal.component(.hour, from: Date(timeIntervalSince1970: r.t))
            if hours.indices.contains(h) { hours[h] += r.output }
        }
        guard let m = hours.max(), m > 0, let i = hours.firstIndex(of: m) else { return nil }
        return (i, m)
    }
}

// MARK: - Scanner

/// Reads each tool's local logs. Files are cached by size and modification time, and a log that grew is read on
/// from where the last scan stopped: a long session's file can reach hundreds of megabytes. Looks back 30 days.
enum TokenScanner {
    static let windowDays = 30

    private struct Cache: Codable {
        var version = 5
        var files: [String: Entry] = [:]
        struct Entry: Codable { var size: Int64; var mtime: Double; var records: [TokenRecord]; var resume: Resume? }
    }

    /// Where a scan of a log stopped, so the next one can go on from there.
    struct Resume: Codable, Equatable {
        /// Bytes read, up to the end of the last whole line.
        var read = 0
        /// The bytes just before that point. If they changed, the file was rewritten and is read from the start.
        var tail = Data()
        // Codex names these once and then relies on them.
        var model: String?
        var cwd: String?
    }

    struct Parsed {
        var records: [TokenRecord] = []
        var resume: Resume?
        /// Read from the start, so records from earlier scans no longer count.
        var fresh = true
    }

    private static var cacheURL: URL { Brand.supportDir.appendingPathComponent("token-cache.json") }
    private static let home = FileManager.default.homeDirectoryForCurrentUser

    /// Kept between refreshes so the on-disk cache is only decoded once per launch.
    private static let stateLock = NSLock()
    nonisolated(unsafe) private static var memory: Cache?
    nonisolated(unsafe) private static var savedAt = Date.distantPast
    nonisolated(unsafe) private static var unsaved = false
    nonisolated(unsafe) private static var lookedAt = Date.distantPast

    /// Writes any unsaved scan progress on app exit so the next launch doesn't re-parse recent logs.
    static func flush() {
        let toWrite: Cache? = stateLock.withLock {
            guard unsaved, let m = memory else { return nil }
            unsaved = false
            savedAt = Date()
            return m
        }
        if let toWrite, let data = try? JSONEncoder().encode(toWrite) {
            try? data.write(to: cacheURL, options: .atomic)
        }
    }

    /// Every record of the last 30 days, or nil if nothing changed since the last call. `always` returns them anyway.
    static func run(always: Bool = false) -> [TokenRecord]? {
        LogChanges.shared.watch(places.map(\.dir.path))
        let changes = LogChanges.shared.take()
        let (hasMemory, lastLook) = stateLock.withLock { (memory != nil, lookedAt) }
        // Now and then look at everything all the same: old records leave the window, and a missed change would stay missed.
        if hasMemory, let changes, Date().timeIntervalSince(lastLook) < 1800 {
            let dbs = recentDatabases()
            if changes.isEmpty, !always, dbs.isEmpty { return nil }
            return scan(only: changes.union(dbs), always: always)
        }
        stateLock.withLock { lookedAt = Date() }
        return scan(only: nil, always: true)
    }

    /// A tool can keep its database open while it writes, and macOS may only report that once it's closed. There are few of these.
    private static func recentDatabases() -> [String] {
        let since = Date().addingTimeInterval(-86_400).timeIntervalSince1970
        let files = stateLock.withLock { memory?.files ?? [:] }
        return files.filter { $0.key.hasSuffix(".db") && $0.value.mtime > since }.map(\.key)
    }

    private static func scan(only: Set<String>?, always: Bool) -> [TokenRecord]? {
        defer { malloc_zone_pressure_relief(nil, 0) }   // hand the scan's scratch memory back to macOS
        let fm = FileManager.default
        var cache = stateLock.withLock { memory } ?? (try? JSONDecoder().decode(Cache.self, from: Data(contentsOf: cacheURL))) ?? Cache()
        if cache.version != Cache().version { cache = Cache() }
        var changed = false
        let cutoff = Date().addingTimeInterval(-Double(windowDays) * 86_400)
        var next = only == nil ? Cache() : cache

        lazy var copilotCwd = copilotProjects()
        lazy var agyProjects = antigravityProjects()

        for (url, harness) in only.map({ $0.compactMap { p in harness(of: p).map { (URL(fileURLWithPath: p), $0) } } }) ?? candidates() {
            let path = url.path
            if only != nil, !fm.fileExists(atPath: path) {
                if next.files.removeValue(forKey: path) != nil { changed = true }
                continue
            }
            guard let attrs = try? fm.attributesOfItem(atPath: path),
                  let modified = attrs[.modificationDate] as? Date else { continue }
            var size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
            var mtime = modified.timeIntervalSince1970
            if harness == .antigravity, let wal = try? fm.attributesOfItem(atPath: path + "-wal") {
                // SQLite writes land in the -wal file first.
                size += (wal[.size] as? NSNumber)?.int64Value ?? 0
                mtime = max(mtime, (wal[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)
            }
            guard mtime >= cutoff.timeIntervalSince1970 else { continue }
            if let e = cache.files[path], e.size == size, e.mtime == mtime {
                next.files[path] = e
                continue
            }
            // Each file's parse runs in its own pool so its temporary objects are freed before the next one.
            let old = cache.files[path]
            let p: Parsed = autoreleasepool {
                switch harness {
                case .claudeCode: parseClaude(url, cutoff: cutoff, from: old?.resume)
                case .codex: parseCodex(url, cutoff: cutoff, from: old?.resume)
                case .copilot: parseCopilot(url, cutoff: cutoff, projects: copilotCwd, from: old?.resume)
                case .antigravity: Parsed(records: parseAntigravity(url, cutoff: cutoff, projects: agyProjects))
                }
            }
            let records = p.fresh ? p.records : merge((old?.records ?? []).filter { $0.t >= cutoff.timeIntervalSince1970 }, p.records)
            next.files[path] = Cache.Entry(size: size, mtime: mtime, records: records, resume: p.resume)
            changed = true
        }

        // Saving is only a head start for the next launch, so a busy session doesn't rewrite the whole cache every minute.
        let shouldWrite: Bool = stateLock.withLock {
            memory = next
            if changed || next.files.count != cache.files.count { unsaved = true }
            if unsaved, Date().timeIntervalSince(savedAt) > 600 {
                savedAt = Date(); unsaved = false
                return true
            }
            return false
        }
        if shouldWrite, let data = try? JSONEncoder().encode(next) { try? data.write(to: cacheURL, options: .atomic) }
        guard changed || always else { return nil }

        // One request can be logged many times (Claude Code writes a line per content block, and resumed
        // sessions copy history into a new file). Keep one copy per request, the one with the most output.
        var best: [TokenRecord.Key: TokenRecord] = [:]
        // In a fixed order, so that of two equal copies it's always the same one that counts.
        for (_, e) in next.files.sorted(by: { $0.key < $1.key }) {
            for r in e.records where r.t >= cutoff.timeIntervalSince1970 {
                if let have = best[r.key], have.output >= r.output { continue }
                best[r.key] = r
            }
        }
        return best.values.sorted { $0.t < $1.t }
    }

    /// Where each tool keeps its logs, and how to tell one.
    private static let places: [(dir: URL, h: AIHarness, isLog: @Sendable (String) -> Bool)] = [
        (home.appendingPathComponent(".claude/projects"), .claudeCode, { $0.hasSuffix(".jsonl") }),
        (home.appendingPathComponent(".codex/sessions"), .codex, { $0.hasSuffix(".jsonl") || $0.hasSuffix(".jsonl.zst") }),
        (home.appendingPathComponent(".codex/archived_sessions"), .codex, { $0.hasSuffix(".jsonl") || $0.hasSuffix(".jsonl.zst") }),
        (home.appendingPathComponent(".copilot/session-state"), .copilot, { $0 == "events.jsonl" }),
        (home.appendingPathComponent(".gemini/antigravity/conversations"), .antigravity, { $0.hasSuffix(".db") }),
        (home.appendingPathComponent(".gemini/antigravity-cli/conversations"), .antigravity, { $0.hasSuffix(".db") }),
    ]

    private static func candidates() -> [(URL, AIHarness)] {
        places.flatMap { p -> [(URL, AIHarness)] in
            // Followed if it's a link, but every file keeps the path it has from here: changes are reported by that too.
            let real = URL(fileURLWithPath: LogChanges.resolved(p.dir.path))
            guard let e = FileManager.default.enumerator(at: real, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return [] }
            var out: [(URL, AIHarness)] = []
            while let u = e.nextObject() as? URL {
                guard p.isLog(u.lastPathComponent) else { continue }
                out.append((URL(fileURLWithPath: p.dir.path + "/" + u.pathComponents.suffix(e.level).joined(separator: "/")), p.h))
            }
            return out
        }
    }

    /// The tool a file is a log of, or nil if it isn't one.
    static func harness(of path: String) -> AIHarness? {
        let name = (path as NSString).lastPathComponent
        guard let p = places.first(where: { path.hasPrefix($0.dir.path + "/") }), p.isLog(name) else { return nil }
        // The full walk skips hidden files and folders, so this does too.
        return path.dropFirst(p.dir.path.count).contains("/.") ? nil : p.h
    }

    // MARK: JSON lines

    /// Opens a log and says where to start: after what `r` covered, or at 0 if there's nothing to go on from.
    private static func open(_ url: URL, _ r: Resume?) -> (data: Data, start: Int)? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        guard let r, r.read > 0, r.read <= data.count, r.tail.count <= r.read, data[(r.read - r.tail.count)..<r.read] == r.tail else { return (data, 0) }
        return (data, r.read)
    }

    private static func resume(_ data: Data, _ read: Int) -> Resume { Resume(read: read, tail: Data(data[max(0, read - 64)..<read])) }

    /// Calls `body` for each line that mentions one of the needles. Other lines aren't decoded, which skips the bulk
    /// of a long session (tool output, file contents). Returns the end of the last whole line: one that's still
    /// being written is read again next time.
    private static func lines(_ data: Data, from start: Int = 0, containing needles: [String], _ body: ([String: Any]) -> Void) -> Int {
        let needles = needles.map { Array($0.utf8) }
        return data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return start }
            var at = start
            while at < raw.count {
                let newline = memchr(base + at, 0x0A, raw.count - at).map { UnsafeRawPointer($0) - base }
                let length = (newline ?? raw.count) - at
                if needles.contains(where: { memmem(base + at, length, $0, $0.count) != nil }) {
                    autoreleasepool {
                        if let obj = try? JSONSerialization.jsonObject(with: Data(bytes: base + at, count: length)) as? [String: Any] { body(obj) }
                    }
                }
                guard let newline else { break }
                at = newline + 1
            }
            return at
        }
    }

    /// One record per request, the one with the most output.
    private static func merge(_ a: [TokenRecord], _ b: [TokenRecord]) -> [TokenRecord] {
        var out: [TokenRecord.Key: TokenRecord] = [:]
        for r in a + b where (out[r.key]?.output ?? -1) < r.output { out[r.key] = r }
        return Array(out.values)
    }

    private static func date(_ s: Any?) -> Double? {
        guard let s = s as? String else { return nil }
        return ISO8601.parse(s)?.timeIntervalSince1970
    }
    private static func int(_ v: Any?) -> Int { (v as? NSNumber)?.intValue ?? 0 }
    private static func project(_ cwd: String?) -> String? {
        guard let cwd, !cwd.isEmpty else { return nil }
        let name = (cwd as NSString).lastPathComponent
        return name.isEmpty || cwd == NSHomeDirectory() ? nil : name
    }

    // MARK: Claude Code

    static func parseClaude(_ url: URL, cutoff: Date, from r: Resume? = nil) -> Parsed {
        guard let (data, start) = open(url, r) else { return Parsed() }
        var out: [String: TokenRecord] = [:]
        let end = lines(data, from: start, containing: ["\"usage\""]) { o in
            guard o["type"] as? String == "assistant", let msg = o["message"] as? [String: Any],
                  let u = msg["usage"] as? [String: Any], let model = msg["model"] as? String, model != "<synthetic>",
                  let t = date(o["timestamp"]), t >= cutoff.timeIntervalSince1970 else { return }
            let id = "\(msg["id"] as? String ?? UUID().uuidString)|\(o["requestId"] as? String ?? "")"
            let r = TokenRecord(id: id, h: .claudeCode, t: t, model: model, project: project(o["cwd"] as? String),
                                input: int(u["input_tokens"]), cacheRead: int(u["cache_read_input_tokens"]),
                                cacheWrite: int(u["cache_creation_input_tokens"]), output: int(u["output_tokens"]),
                                cacheWriteLong: (u["cache_creation"] as? [String: Any]).map { int($0["ephemeral_1h_input_tokens"]) },
                                fast: u["speed"] as? String == "fast" ? true : nil)
            if let have = out[id], have.output >= r.output { return }
            out[id] = r
        }
        return Parsed(records: Array(out.values), resume: resume(data, end), fresh: start == 0)
    }

    // MARK: Codex

    private static let zstd: String? = ["/opt/homebrew/bin/zstd", "/usr/local/bin/zstd", "/opt/local/bin/zstd", "/opt/anaconda3/bin/zstd", "/usr/bin/zstd"]
        .first { FileManager.default.isExecutableFile(atPath: $0) }

    static func parseCodex(_ url: URL, cutoff: Date, from r: Resume? = nil) -> Parsed {
        let data: Data, start: Int
        if url.pathExtension == "zst" {
            // Codex compresses older sessions with zstd, which macOS can't read natively.
            guard let zstd else { return Parsed() }
            let p = Process(); p.executableURL = URL(fileURLWithPath: zstd); p.arguments = ["-dcq", url.path]
            let pipe = Pipe(); p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
            do { try p.run() } catch { return Parsed() }
            data = pipe.fileHandleForReading.readDataToEndOfFile(); start = 0
            p.waitUntilExit()
        } else {
            guard let log = open(url, r) else { return Parsed() }
            (data, start) = log
        }
        var model = "Codex", cwd: String?
        if start > 0 { model = r?.model ?? model; cwd = r?.cwd }
        var out: [TokenRecord] = []
        let end = lines(data, from: start, containing: ["session_meta", "turn_context", "token_usage_record"]) { o in
            guard let type = o["type"] as? String, let p = o["payload"] as? [String: Any] else { return }
            switch type {
            case "session_meta", "turn_context":
                if let m = p["model"] as? String { model = m }
                if let c = p["cwd"] as? String { cwd = c }
            case "token_usage_record":
                guard let u = p["usage"] as? [String: Any], let t = date(o["timestamp"]), t >= cutoff.timeIntervalSince1970 else { return }
                // OpenAI counts cached tokens inside input_tokens; split them out to match the others.
                let input = int(u["input_tokens"]), cached = int(u["cached_input_tokens"]), written = int(u["cache_write_input_tokens"])
                let id = (p["response_id"] as? String) ?? "\(p["turn_id"] as? String ?? "")-\(t)"
                out.append(TokenRecord(id: id, h: .codex, t: t, model: model, project: project(cwd),
                                       input: max(0, input - cached - written), cacheRead: cached, cacheWrite: written,
                                       output: int(u["output_tokens"])))
            default: return
            }
        }
        var next = resume(data, end); next.model = model; next.cwd = cwd
        return Parsed(records: out, resume: next, fresh: start == 0)
    }

    // MARK: Copilot CLI

    static func copilotProjects() -> [String: String] {
        var map: [String: String] = [:]
        SQLite.rows(home.appendingPathComponent(".copilot/session-store.db").path, "SELECT id, cwd FROM sessions") { s in
            if let id = SQLite.text(s, 0), let cwd = SQLite.text(s, 1), let p = project(cwd) { map[id] = p }
        }
        return map
    }

    static func parseCopilot(_ url: URL, cutoff: Date, projects: [String: String], from r: Resume? = nil) -> Parsed {
        guard let (data, start) = open(url, r) else { return Parsed() }
        let session = url.deletingLastPathComponent().lastPathComponent
        var out: [TokenRecord] = []
        let end = lines(data, from: start, containing: ["session.usage_record"]) { o in
            guard o["type"] as? String == "session.usage_record", let d = o["data"] as? [String: Any],
                  let u = d["usage"] as? [String: Any], let t = date(o["timestamp"]), t >= cutoff.timeIntervalSince1970 else { return }
            let acct = u["accounting"] as? [String: Any]
            let id = (acct?["usageId"] as? String) ?? "\(session)-\(t)"
            // Copilot's inputTokens includes cache reads and writes.
            let input = int(u["inputTokens"]), cr = int(u["cacheReadTokens"]), cw = int(u["cacheWriteTokens"])
            out.append(TokenRecord(id: id, h: .copilot, t: t, model: u["model"] as? String ?? "Copilot", project: projects[session],
                                   input: max(0, input - cr - cw), cacheRead: cr, cacheWrite: cw, output: int(u["outputTokens"])))
        }
        return Parsed(records: out, resume: resume(data, end), fresh: start == 0)
    }

    // MARK: Antigravity

    private static func antigravityProjects() -> [String: String] {
        var map: [String: String] = [:]
        SQLite.rows(home.appendingPathComponent(".gemini/antigravity/conversation_summaries.db").path,
                    "SELECT conversation_id, workspace_uris FROM conversation_summaries") { s in
            guard let id = SQLite.text(s, 0), let json = SQLite.text(s, 1),
                  let arr = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String],
                  let first = arr.first, let u = URL(string: first) else { return }
            map[id] = u.lastPathComponent
        }
        return map
    }

    /// Antigravity keeps each step's metadata as protobuf: field 1 is the timestamp, field 9 the model usage
    /// (2 input, 3 output, 4 cache write, 5 cache read, 7 response id).
    static func parseAntigravity(_ url: URL, cutoff: Date, projects: [String: String]) -> [TokenRecord] {
        let conversation = url.deletingPathExtension().lastPathComponent
        var out: [TokenRecord] = []
        SQLite.rows(url.path, "SELECT metadata FROM steps WHERE metadata IS NOT NULL") { s in
            guard let blob = SQLite.blob(s, 0) else { return }
            let top = Proto.fields(blob)
            // The same field number can also appear as a plain number, so look for the nested message.
            guard let usageBytes = top.first(where: { $0.number == 9 && $0.bytes != nil })?.bytes else { return }
            let ts = top.first(where: { $0.number == 1 && $0.bytes != nil })?.bytes.flatMap { Proto.fields($0).first(where: { $0.number == 1 })?.varint }
            guard let seconds = ts, Double(seconds) >= cutoff.timeIntervalSince1970 else { return }
            let u = Proto.fields(usageBytes)
            func v(_ n: Int) -> Int { Int(u.first(where: { $0.number == n })?.varint ?? 0) }
            let rid = u.first(where: { $0.number == 7 })?.bytes.map { String(decoding: $0, as: UTF8.self) } ?? "\(conversation)-\(seconds)-\(v(3))"
            out.append(TokenRecord(id: rid, h: .antigravity, t: Double(seconds), model: "Gemini", project: projects[conversation],
                                   input: v(2), cacheRead: v(5), cacheWrite: v(4), output: v(3)))
        }
        return out
    }

    // MARK: Claude plan

    static func claudePlan() -> ClaudePlan? {
        let url = home.appendingPathComponent("Library/Application Support/Claude/plan-usage-history.json")
        guard let obj = try? JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any],
              let samples = obj["samples"] as? [[String: Any]], let last = samples.last,
              let t = last["t"] as? Double, let u = last["u"] as? [String: Any] else { return nil }
        let at = Date(timeIntervalSince1970: t / 1000)
        // Only worth showing while it still describes the current 5-hour window.
        guard Date().timeIntervalSince(at) < 5 * 3600 else { return nil }
        return ClaudePlan(fiveHour: Double(int(u["fh"])) / 100, week: Double(int(u["sd"])) / 100, at: at)
    }
}

// MARK: - Tiny readers

/// Thread-safe ISO 8601 timestamp parser (Date.ISO8601FormatStyle is a Sendable value type).
enum ISO8601 {
    private static let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    private static let plain = Date.ISO8601FormatStyle(includingFractionalSeconds: false)

    static func parse(_ s: String) -> Date? {
        (try? fractional.parse(s)) ?? (try? plain.parse(s))
    }
}

enum SQLite {
    /// Builds a SQLite file URI with characters that carry URI meaning percent-encoded.
    static func uri(path: String, query: String) -> String {
        let encoded = path
            .replacingOccurrences(of: "%", with: "%25")
            .replacingOccurrences(of: "?", with: "%3F")
            .replacingOccurrences(of: "#", with: "%23")
        return "file:\(encoded)?\(query)"
    }

    /// Runs a read-only query. Opens the database without taking locks the owning app would notice.
    static func rows(_ path: String, _ sql: String, _ body: (OpaquePointer) -> Void) {
        guard FileManager.default.fileExists(atPath: path) else { return }
        // A WAL-mode database whose -shm file is gone can't be opened read-only the normal way
        // (SQLite would need to create the -shm). Then read it as an immutable snapshot instead.
        for query in ["mode=ro", "mode=ro&immutable=1"] {
            var db: OpaquePointer?
            guard sqlite3_open_v2(uri(path: path, query: query), &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK else { sqlite3_close(db); continue }
            defer { sqlite3_close(db) }
            sqlite3_busy_timeout(db, 200)
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { sqlite3_finalize(stmt); continue }
            defer { sqlite3_finalize(stmt) }
            while sqlite3_step(stmt) == SQLITE_ROW { body(stmt) }
            return
        }
    }
    static func text(_ s: OpaquePointer, _ i: Int32) -> String? {
        sqlite3_column_text(s, i).map { String(cString: $0) }
    }
    static func blob(_ s: OpaquePointer, _ i: Int32) -> Data? {
        let n = Int(sqlite3_column_bytes(s, i))
        guard n > 0, let p = sqlite3_column_blob(s, i) else { return nil }
        return Data(bytes: p, count: n)
    }
}

/// Just enough protobuf wire-format reading for usage numbers.
enum Proto {
    struct Field { var number: Int; var varint: UInt64?; var bytes: Data? }

    static func fields(_ data: Data) -> [Field] {
        var out: [Field] = []
        let b = [UInt8](data)
        var i = 0
        func varint() -> UInt64? {
            var r: UInt64 = 0, shift: UInt64 = 0
            while i < b.count, shift < 64 {
                let c = b[i]; i += 1
                r |= UInt64(c & 0x7F) << shift
                if c < 0x80 { return r }
                shift += 7
            }
            return nil
        }
        while i < b.count {
            guard let key = varint() else { break }
            let number = Int(key >> 3)
            switch key & 7 {
            case 0: guard let v = varint() else { return out }; out.append(Field(number: number, varint: v))
            case 1: i += 8
            case 2:
                guard let len = varint(), i + Int(len) <= b.count else { return out }
                out.append(Field(number: number, bytes: Data(b[i..<i + Int(len)]))); i += Int(len)
            case 5: i += 4
            default: return out
            }
        }
        return out
    }
}

// MARK: - Formatting

extension Fmt {
    /// 1.2K, 34M, 1.1B
    static func tokens(_ n: Int) -> String {
        let d = Double(n)
        switch d {
        case 1_000_000_000...: return String(format: d >= 10_000_000_000 ? "%.0fB" : "%.1fB", d / 1_000_000_000)
        case 1_000_000...: return String(format: d >= 10_000_000 ? "%.0fM" : "%.1fM", d / 1_000_000)
        case 1_000...: return String(format: d >= 10_000 ? "%.0fK" : "%.1fK", d / 1_000)
        default: return "\(n)"
        }
    }
}

// MARK: - Sample data

/// A believable month of AI usage across four tools and a handful of made-up projects, with a session running now.
enum TokenDemo {
    static func make(now: Date = Date()) -> [TokenRecord] {
        var rng = SampleData.RNG(state: 2026)
        let projects = ["atlas-web", "ios-companion", "data-pipeline", "design-system", "docs-site"]
        let models: [AIHarness: [String]] = [.claudeCode: ["claude-opus-5-5", "claude-sonnet-5-5"], .codex: ["gpt-5.5-codex"],
                                             .antigravity: ["Gemini"], .copilot: ["claude-sonnet-5-5", "gpt-5.5"]]
        let weights: [(AIHarness, Double)] = [(.claudeCode, 0.6), (.antigravity, 0.2), (.codex, 0.12), (.copilot, 0.08)]
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        var out: [TokenRecord] = []
        var n = 0
        for back in 0..<30 {
            let day = cal.date(byAdding: .day, value: -back, to: today)!
            let weekend = cal.isDateInWeekend(day)
            let sessions = weekend ? Int(rng.range(0, 2)) : Int(rng.range(2, 5))
            for _ in 0..<sessions {
                let startHour = rng.range(9, 20)
                let length = rng.range(0.3, 2.2) * 3600
                var t = day.timeIntervalSince1970 + startHour * 3600
                let end = t + length
                let project = projects[Int(rng.range(0, Double(projects.count) - 0.01))]
                var pick = rng.next(), h = AIHarness.claudeCode
                for (k, w) in weights { if pick < w { h = k; break }; pick -= w }
                let model = models[h]![Int(rng.range(0, Double(models[h]!.count) - 0.01))]
                while t < end && t < now.timeIntervalSince1970 {
                    let context = rng.range(30_000, 140_000)
                    out.append(TokenRecord(id: "demo-\(n)", h: h, t: t, model: model, project: project,
                                           input: Int(rng.range(200, 4_000)), cacheRead: Int(context * 0.92),
                                           cacheWrite: Int(context * 0.06), output: Int(rng.range(150, 2_500))))
                    n += 1
                    t += rng.range(12, 75)
                }
            }
        }
        // A session going right now, so the burn meter has something to show.
        var t = now.timeIntervalSince1970 - 40 * 60
        while t < now.timeIntervalSince1970 {
            let context = rng.range(60_000, 150_000)
            out.append(TokenRecord(id: "demo-\(n)", h: .claudeCode, t: t, model: "claude-opus-5-5", project: "atlas-web",
                                   input: Int(rng.range(300, 3_000)), cacheRead: Int(context * 0.93),
                                   cacheWrite: Int(context * 0.05), output: Int(rng.range(300, 2_000))))
            n += 1
            t += rng.range(15, 50)
        }
        return out
    }
}
