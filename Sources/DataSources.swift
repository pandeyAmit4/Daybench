import Foundation
import SQLite3

// MARK: - Access probing

enum AccessProbe {
    enum Result { case ok, denied, missing }

    /// Opens a path to learn whether privacy protection blocks it (EPERM) or it is absent (ENOENT).
    static func probe(_ path: String) -> Result {
        let fd = open(path, O_RDONLY)
        if fd >= 0 { close(fd); return .ok }
        switch errno {
        case EPERM, EACCES: return .denied
        default:
            // A protected parent directory can also surface as ENOENT; check the parent.
            let parent = (path as NSString).deletingLastPathComponent
            let pfd = open(parent, O_RDONLY)
            if pfd >= 0 { close(pfd); return .missing }
            return (errno == EPERM || errno == EACCES) ? .denied : .missing
        }
    }

    static var darwinUserDir: String {
        var buf = [CChar](repeating: 0, count: Int(PATH_MAX))
        let n = confstr(_CS_DARWIN_USER_DIR, &buf, buf.count)
        guard n > 0 else { return NSTemporaryDirectory() }
        return String(cString: buf)
    }

    /// True when this process can read protected stores (i.e. it has Full Disk Access).
    static var hasFullDiskAccess: Bool {
        let p = NSHomeDirectory() + "/Library/Application Support/Knowledge/knowledgeC.db"
        let fd = open(p, O_RDONLY)
        if fd >= 0 { close(fd); return true }
        let tcc = NSHomeDirectory() + "/Library/Application Support/com.apple.TCC/TCC.db"
        let fd2 = open(tcc, O_RDONLY)
        if fd2 >= 0 { close(fd2); return true }
        return false
    }
}

// MARK: - Minimal SQLite reader

struct SQLiteError: Error, CustomStringConvertible { var description: String }

final class SQLiteDB {
    private var db: OpaquePointer?
    private let tempDir: URL?

    /// Copies the database (and its WAL/SHM side files) to a private temp folder and opens the copy,
    /// so the live store is never locked or modified.
    init(copying path: String) throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("daybench-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        tempDir = dir
        let name = (path as NSString).lastPathComponent
        let dest = dir.appendingPathComponent(name)
        try fm.copyItem(atPath: path, toPath: dest.path)
        for suffix in ["-wal", "-shm"] where fm.fileExists(atPath: path + suffix) {
            try? fm.copyItem(atPath: path + suffix, toPath: dest.path + suffix)
        }
        if sqlite3_open_v2(dest.path, &db, SQLITE_OPEN_READWRITE, nil) != SQLITE_OK {
            let msg = String(cString: sqlite3_errmsg(db))
            sqlite3_close(db)
            db = nil
            throw SQLiteError(description: msg)
        }
    }

    deinit {
        sqlite3_close(db)
        if let tempDir { try? FileManager.default.removeItem(at: tempDir) }
    }

    struct Row {
        let stmt: OpaquePointer
        func double(_ i: Int32) -> Double { sqlite3_column_double(stmt, i) }
        func int(_ i: Int32) -> Int { Int(sqlite3_column_int64(stmt, i)) }
        func isNull(_ i: Int32) -> Bool { sqlite3_column_type(stmt, i) == SQLITE_NULL }
        func string(_ i: Int32) -> String? {
            guard let c = sqlite3_column_text(stmt, i) else { return nil }
            return String(cString: c)
        }
    }

    func query<T>(_ sql: String, _ binds: [Double] = [], _ map: (Row) -> T?) throws -> [T] {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw SQLiteError(description: String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        for (i, v) in binds.enumerated() { sqlite3_bind_double(stmt, Int32(i + 1), v) }
        var out: [T] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let v = map(Row(stmt: stmt)) { out.append(v) }
        }
        return out
    }

    func tables() -> Set<String> {
        Set((try? query("SELECT name FROM sqlite_master WHERE type='table'") { $0.string(0) }) ?? [])
    }

    func columns(_ table: String) -> Set<String> {
        Set((try? query("PRAGMA table_info(\(table))") { $0.string(1) }) ?? [])
    }
}

/// Caches SQLite query results by file + WAL size/mtime so unchanged databases aren't copied to /tmp every minute.
final class SQLiteCache: @unchecked Sendable {
    static let shared = SQLiteCache()

    struct Stamp: Equatable {
        var size: Int64
        var modified: Date
        var walSize: Int64
        var walModified: Date?
    }

    private struct Entry {
        var stamp: Stamp
        var range: DateInterval
        var batch: UsageBatch
        var status: SourceStatus
    }

    private let lock = NSLock()
    private var entries: [String: Entry] = [:]

    static func stamp(for path: String) -> Stamp? {
        let fm = FileManager.default
        guard let a = try? fm.attributesOfItem(atPath: path),
              let mod = a[.modificationDate] as? Date else { return nil }
        let size = (a[.size] as? NSNumber)?.int64Value ?? 0
        let wal = try? fm.attributesOfItem(atPath: path + "-wal")
        let walSize = (wal?[.size] as? NSNumber)?.int64Value ?? 0
        let walMod = wal?[.modificationDate] as? Date
        return Stamp(size: size, modified: mod, walSize: walSize, walModified: walMod)
    }

    func get(_ path: String, stamp: Stamp, covering range: DateInterval) -> (UsageBatch, SourceStatus)? {
        lock.withLock {
            guard let e = entries[path], e.stamp == stamp,
                  e.range.start <= range.start, e.range.end >= range.end else { return nil }
            return (e.batch, e.status)
        }
    }

    func set(_ path: String, stamp: Stamp, range: DateInterval, batch: UsageBatch, status: SourceStatus) {
        lock.withLock {
            entries[path] = Entry(stamp: stamp, range: range, batch: batch, status: status)
        }
    }
}

protocol UsageSource: Sendable {
    var kind: SourceKind { get }
    func load(_ range: DateInterval) -> (UsageBatch, SourceStatus)
}

// MARK: - Screen Time (RMAdminStore)

/// Reads the Screen Time agent's own database: per-hour, per-app usage, website time and notification counts.
struct ScreenTimeSource: UsageSource {
    let kind = SourceKind.screenTime

    /// Where macOS keeps these doesn't change while Daybench runs.
    static let candidatePaths: [String] = {
        let base = AccessProbe.darwinUserDir + "com.apple.ScreenTimeAgent/Store/"
        var paths = [base + "RMAdminStore-Local.sqlite", base + "RMAdminStore-Cloud.sqlite"]
        // Look around for other layouts macOS versions have used.
        let roots = [AccessProbe.darwinUserDir + "com.apple.ScreenTimeAgent",
                     NSHomeDirectory() + "/Library/Application Support/com.apple.ScreenTimeAgent",
                     NSHomeDirectory() + "/Library/Containers/com.apple.ScreenTimeAgent/Data/Library",
                     NSHomeDirectory() + "/Library/Application Support/com.apple.remotemanagementd"]
        for root in roots {
            guard let e = FileManager.default.enumerator(atPath: root) else { continue }
            var n = 0
            while let rel = e.nextObject() as? String, n < 400 {
                n += 1
                if rel.hasSuffix(".sqlite"), rel.contains("RMAdminStore") || rel.contains("ScreenTime") {
                    let full = root + "/" + rel
                    if !paths.contains(full) { paths.append(full) }
                }
            }
        }
        return paths
    }()

    func load(_ range: DateInterval) -> (UsageBatch, SourceStatus) {
        var sawDenied = false
        for path in Self.candidatePaths {
            switch AccessProbe.probe(path) {
            case .denied: sawDenied = true; continue
            case .missing: continue
            case .ok: break
            }
            let stamp = SQLiteCache.stamp(for: path)
            if let stamp, let cached = SQLiteCache.shared.get(path, stamp: stamp, covering: range) {
                if !cached.0.apps.isEmpty { return cached }
                continue
            }
            do {
                let batch = try read(path, range)
                let status: SourceStatus = batch.apps.isEmpty ? .empty : .ready(batch.apps.count)
                if let stamp { SQLiteCache.shared.set(path, stamp: stamp, range: range, batch: batch, status: status) }
                if !batch.apps.isEmpty { return (batch, status) }
            } catch {
                return (UsageBatch(), .failed("\(error)"))
            }
        }
        // The agent's own database sits in a macOS data vault that even Full Disk Access can't open.
        // Screen Time also logs every app start/stop to Biome, which Full Disk Access does unlock.
        let (batch, status) = BiomeReader.load(stream: "ScreenTime.AppUsage", layout: BiomeReader.screenTime, range: range)
        if case .ready = status { return (batch, status) }
        if sawDenied { return (UsageBatch(), AccessProbe.hasFullDiskAccess ? .locked : .denied) }
        return (UsageBatch(), status == .denied ? .denied : .missing)
    }

    private func read(_ path: String, _ range: DateInterval) throws -> UsageBatch {
        let db = try SQLiteDB(copying: path)
        let tables = db.tables()
        guard tables.contains("ZUSAGETIMEDITEM"), tables.contains("ZUSAGEBLOCK") else { return UsageBatch() }

        let item = db.columns("ZUSAGETIMEDITEM")
        let block = db.columns("ZUSAGEBLOCK")
        let hasCategory = tables.contains("ZUSAGECATEGORY") && item.contains("ZCATEGORY")
        let hasDomain = item.contains("ZDOMAIN")
        let hasDevice = block.contains("ZUSAGE") && tables.contains("ZUSAGE") && db.columns("ZUSAGE").contains("ZDEVICE") && tables.contains("ZCOREDEVICE")
        let deviceName = hasDevice && db.columns("ZCOREDEVICE").contains("ZNAME")

        let blockJoin = hasCategory
            ? "JOIN ZUSAGECATEGORY c ON c.Z_PK = t.ZCATEGORY JOIN ZUSAGEBLOCK b ON b.Z_PK = c.ZBLOCK"
            : "JOIN ZUSAGEBLOCK b ON b.Z_PK = t.ZBLOCK"
        let devJoin = hasDevice ? "LEFT JOIN ZUSAGE u ON u.Z_PK = b.ZUSAGE LEFT JOIN ZCOREDEVICE d ON d.Z_PK = u.ZDEVICE" : ""
        let sql = """
            SELECT b.ZSTARTDATE, t.ZBUNDLEIDENTIFIER, \(hasDomain ? "t.ZDOMAIN" : "NULL"), t.ZTOTALTIMEINSECONDS, \(deviceName ? "d.ZNAME" : "NULL")
            FROM ZUSAGETIMEDITEM t \(blockJoin) \(devJoin)
            WHERE b.ZSTARTDATE >= ? AND b.ZSTARTDATE < ?
            """
        let lo = range.start.timeIntervalSinceReferenceDate, hi = range.end.timeIntervalSinceReferenceDate

        var batch = UsageBatch()
        let rows: [(Double, String?, String?, Double, String?)] = try db.query(sql, [lo, hi]) { r in
            (r.double(0), r.string(1), r.string(2), r.double(3), r.string(4))
        }
        for (start, bundle, domain, secs, device) in rows where secs > 0 {
            let date = Date(timeIntervalSinceReferenceDate: start)
            if let bundle, !bundle.isEmpty {
                batch.apps.append(UsageSlice(bundleID: bundle, start: date, duration: min(secs, 3600), precise: false, device: device))
            } else if let domain, !domain.isEmpty {
                batch.web.append(WebSlice(domain: domain, start: date, duration: secs, device: device))
            }
        }

        if tables.contains("ZUSAGECOUNTEDITEM") {
            let counted = db.columns("ZUSAGECOUNTEDITEM")
            if counted.contains("ZNUMBEROFNOTIFICATIONS"), counted.contains("ZBUNDLEIDENTIFIER"), counted.contains("ZBLOCK") {
                let nsql = """
                    SELECT b.ZSTARTDATE, n.ZBUNDLEIDENTIFIER, n.ZNUMBEROFNOTIFICATIONS, \(deviceName ? "d.ZNAME" : "NULL")
                    FROM ZUSAGECOUNTEDITEM n JOIN ZUSAGEBLOCK b ON b.Z_PK = n.ZBLOCK \(devJoin)
                    WHERE b.ZSTARTDATE >= ? AND b.ZSTARTDATE < ? AND n.ZNUMBEROFNOTIFICATIONS > 0
                    """
                if let notes: [NotificationCount] = try? db.query(nsql, [lo, hi], { r in
                    guard let b = r.string(1) else { return nil }
                    return NotificationCount(bundleID: b, start: Date(timeIntervalSinceReferenceDate: r.double(0)), count: r.int(2), device: r.string(3))
                }) {
                    batch.notifications = notes
                }
            }
        }
        return batch
    }
}

// MARK: - knowledgeC.db

/// Reads exact app sessions from the CoreDuet knowledge store (/app/usage and /app/inFocus streams).
struct KnowledgeSource: UsageSource {
    let kind = SourceKind.knowledge
    static let path = NSHomeDirectory() + "/Library/Application Support/Knowledge/knowledgeC.db"

    func load(_ range: DateInterval) -> (UsageBatch, SourceStatus) {
        switch AccessProbe.probe(Self.path) {
        case .denied: return (UsageBatch(), .denied)
        case .missing: return (UsageBatch(), .missing)
        case .ok: break
        }
        let stamp = SQLiteCache.stamp(for: Self.path)
        if let stamp, let cached = SQLiteCache.shared.get(Self.path, stamp: stamp, covering: range) {
            return cached
        }
        do {
            let db = try SQLiteDB(copying: Self.path)
            guard db.tables().contains("ZOBJECT") else { return (UsageBatch(), .empty) }
            let sql = """
                SELECT ZVALUESTRING, ZSTARTDATE, ZENDDATE, ZSTREAMNAME FROM ZOBJECT
                WHERE ZSTREAMNAME IN ('/app/usage', '/app/inFocus') AND ZENDDATE > ? AND ZSTARTDATE < ?
                ORDER BY ZSTARTDATE
                """
            let lo = range.start.timeIntervalSinceReferenceDate, hi = range.end.timeIntervalSinceReferenceDate
            let rows: [(String, Double, Double, String)] = try db.query(sql, [lo, hi]) { r in
                guard let v = r.string(0), let s = r.string(3) else { return nil }
                return (v, r.double(1), r.double(2), s)
            }
            // Prefer /app/usage; use /app/inFocus only when /app/usage is absent.
            let usage = rows.filter { $0.3 == "/app/usage" }
            let chosen = usage.isEmpty ? rows : usage
            var batch = UsageBatch()
            for (bundle, s, e, _) in chosen where e > s {
                batch.apps.append(UsageSlice(bundleID: bundle, start: Date(timeIntervalSinceReferenceDate: s),
                                             duration: min(e - s, 4 * 3600), precise: true, device: nil))
            }
            let status: SourceStatus = batch.apps.isEmpty ? .empty : .ready(batch.apps.count)
            if let stamp { SQLiteCache.shared.set(Self.path, stamp: stamp, range: range, batch: batch, status: status) }
            return (batch, status)
        } catch {
            return (UsageBatch(), .failed("\(error)"))
        }
    }
}

// MARK: - Biome streams (SEGB files)

/// Exact reader for Biome app-focus streams. Each SEGB record carries a small protobuf with a
/// start/stop flag, a Cocoa timestamp and the app's bundle id; we parse those fields directly.
enum BiomeReader {
    struct Layout: Sendable {
        var firstTag: UInt8        // tag byte the record's protobuf starts with
        var startField: Int        // varint field: 1 = became active, 0 = stopped
        var timeField: Int         // double field: Cocoa absolute time
        var bundleField: Int       // string field: bundle identifier
    }
    /// ScreenTime.AppUsage: 08 <start> 11 <time> 1a <bundle> 28 …
    static let screenTime = Layout(firstTag: 0x08, startField: 1, timeField: 2, bundleField: 3)
    /// App.InFocus: 10 <type> 18 <start> 21 <time> 32 <bundle> 4a <version> …
    static let inFocus = Layout(firstTag: 0x10, startField: 3, timeField: 4, bundleField: 6)

    struct Event: Hashable { var time: Double; var bundle: String; var start: Bool }

    static func events(in data: Data, layout: Layout, lo: Double, hi: Double) -> [Event] {
        let b = [UInt8](data)
        let n = b.count
        var out: [Event] = []
        var p = 32   // skip the SEGB file header
        while p < n - 16 {
            guard b[p] == layout.firstTag, let (ev, len) = parse(b, at: p, layout: layout), ev.time > lo, ev.time < hi else { p += 1; continue }
            out.append(ev)
            p += len
        }
        return out
    }

    /// Parses one protobuf message (up to 12 fields) and pulls out the three fields we need.
    private static func parse(_ b: [UInt8], at start: Int, layout: Layout) -> (Event, Int)? {
        var p = start
        var flag: Int?, time: Double?, bundle: String?
        var fields = 0
        func varint() -> UInt64? {
            var v: UInt64 = 0, shift: UInt64 = 0
            while p < b.count, shift < 64 {
                let c = b[p]; p += 1
                v |= UInt64(c & 0x7F) << shift
                if c & 0x80 == 0 { return v }
                shift += 7
            }
            return nil
        }
        while p < b.count, fields < 12 {
            let save = p
            guard let key = varint(), key > 0 else { p = save; break }
            let field = Int(key >> 3), wire = key & 7
            guard field >= 1, field <= 30 else { p = save; break }
            switch wire {
            case 0:
                guard let v = varint() else { p = save; break }
                if field == layout.startField { flag = Int(v) }
            case 1:
                guard p + 8 <= b.count else { p = save; break }
                var v: UInt64 = 0
                for k in 0..<8 { v |= UInt64(b[p + k]) << (8 * k) }
                p += 8
                if field == layout.timeField { time = Double(bitPattern: v) }
            case 2:
                guard let l = varint(), l < 512, p + Int(l) <= b.count else { p = save; break }
                if field == layout.bundleField { bundle = String(bytes: b[p..<(p + Int(l))], encoding: .utf8) }
                p += Int(l)
            case 5:
                p += 4
            default:
                p = save
            }
            if p == save { break }
            fields += 1
            // the three fields we need come first; stop before running into the next record's header
            if flag != nil, time != nil, bundle != nil { break }
        }
        // Some streams store Unix time, others Cocoa time (seconds since 2001); normalise to Cocoa.
        if let t = time, t > 1_200_000_000 { time = t - 978_307_200 }
        guard let f = flag, f == 0 || f == 1, let t = time, t.isFinite, let id = bundle,
              id.contains("."), id.count >= 3, id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" || $0 == "_" })
        else { return nil }
        return (Event(time: t, bundle: id, start: f == 1), p - start)
    }

    private static let parsed = Parsed()

    /// Remembers what was in each file. macOS only adds to the newest one, so weeks of older ones needn't be read again.
    final class Parsed: @unchecked Sendable {
        private struct Entry { var size: Int64; var modified: Date; var lo: Double; var events: [Event] }
        private var entries: [String: Entry] = [:]
        private var names: [String: String] = [:]
        private let lock = NSLock()

        func events(_ path: String, size: Int64?, modified: Date?, layout: Layout, lo: Double, hi: Double) -> [Event] {
            lock.lock(); defer { lock.unlock() }
            if let e = entries[path], e.size == size, e.modified == modified, e.lo <= lo { return e.events.filter { $0.time > lo && $0.time < hi } }
            guard let data = FileManager.default.contents(atPath: path) else { return [] }
            // Everything up to now is remembered, also when a past week is asked for: the next question may be about today.
            let now = Date().addingTimeInterval(3600).timeIntervalSinceReferenceDate
            // A few thousand events name the same few dozen apps: keep each name once.
            let found = BiomeReader.events(in: data, layout: layout, lo: lo, hi: max(now, hi)).map { e in
                var e = e
                if let n = names[e.bundle] { e.bundle = n } else { names[e.bundle] = e.bundle }
                return e
            }
            if let size, let modified { entries[path] = Entry(size: size, modified: modified, lo: lo, events: found) }
            return found.filter { $0.time < hi }
        }

        func forget(under folder: String, except keep: Set<String>) {
            lock.withLock { entries = entries.filter { !$0.key.hasPrefix(folder) || keep.contains($0.key) } }
        }
    }

    /// Reads a stream's local SEGB files (tombstones and other devices skipped) for a date range.
    static func load(stream: String, layout: Layout, range: DateInterval) -> (UsageBatch, SourceStatus) {
        let dir = NSHomeDirectory() + "/Library/Biome/streams/restricted/\(stream)/local"
        switch AccessProbe.probe(dir) {
        case .denied: return (UsageBatch(), .denied)
        case .missing: return (UsageBatch(), .missing)
        case .ok: break
        }
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(atPath: dir) else { return (UsageBatch(), .denied) }
        let lo = range.start.addingTimeInterval(-6 * 3600).timeIntervalSinceReferenceDate
        let hi = min(range.end, Date()).addingTimeInterval(3600).timeIntervalSinceReferenceDate
        var events = Set<Event>(), seen = Set<String>()
        for f in files where !f.hasPrefix(".") && f != "tombstone" {
            let path = dir + "/" + f
            let a = try? fm.attributesOfItem(atPath: path)
            let mod = a?[.modificationDate] as? Date
            if let mod, mod < range.start.addingTimeInterval(-86400) { continue }
            seen.insert(path)
            events.formUnion(parsed.events(path, size: (a?[.size] as? NSNumber)?.int64Value, modified: mod, layout: layout, lo: lo, hi: hi))
        }
        parsed.forget(under: dir + "/", except: seen)
        let sorted = events.sorted { $0.time == $1.time ? (!$0.start && $1.start) : $0.time < $1.time }
        // One app is in front at a time: a start closes whatever was open.
        var batch = UsageBatch()
        var open: (String, Double)?
        func close(_ t: Double) {
            guard let (id, s) = open else { return }
            let d = min(t - s, 4 * 3600)
            if d > 0.5, t > range.start.timeIntervalSinceReferenceDate, s < range.end.timeIntervalSinceReferenceDate {
                batch.apps.append(UsageSlice(bundleID: id, start: Date(timeIntervalSinceReferenceDate: s), duration: d, precise: true, device: nil))
            }
            open = nil
        }
        for e in sorted {
            if e.start {
                close(e.time)
                open = (e.bundle, e.time)
            } else if let o = open, o.0 == e.bundle {
                close(e.time)
            }
        }
        // still in front right now
        if let (_, s) = open, Date().timeIntervalSinceReferenceDate - s < 4 * 3600 { close(Date().timeIntervalSinceReferenceDate) }
        return (batch, batch.apps.isEmpty ? .empty : .ready(batch.apps.count))
    }
}

/// App.InFocus: Biome's record of which app is frontmost.
struct BiomeSource: UsageSource {
    let kind = SourceKind.biome
    static let dir = NSHomeDirectory() + "/Library/Biome/streams/restricted/App.InFocus/local"
    func load(_ range: DateInterval) -> (UsageBatch, SourceStatus) {
        BiomeReader.load(stream: "App.InFocus", layout: BiomeReader.inFocus, range: range)
    }
}

// MARK: - Diagnostics

/// Writes a small report about which stores exist and how they're shaped, to
/// ~/Library/Application Support/Daybench/diagnostics.json. Metadata only: paths, table names,
/// row counts and stream names, never usage contents.
enum Diagnostics {
    /// The structural samples are only needed once per launch.
    private static let lock = NSLock()
    nonisolated(unsafe) private static var _didDeepSample = false
    private static func claimDeepSample() -> Bool {
        lock.withLock {
            guard !_didDeepSample else { return false }
            _didDeepSample = true
            return true
        }
    }
    static func write(statuses: [(SourceKind, SourceStatus, Int)], batches: [(SourceKind, UsageBatch)] = []) {
        var report: [String: Any] = [
            "generated": ISO8601DateFormatter().string(from: Date()),
            "os": ProcessInfo.processInfo.operatingSystemVersionString,
            "fullDiskAccess": AccessProbe.hasFullDiskAccess,
            "sources": Dictionary(uniqueKeysWithValues: statuses.map { ($0.0.rawValue, "\($0.1) rows=\($0.2)") }),
        ]
        var probes: [String: String] = [:]
        for p in ScreenTimeSource.candidatePaths + [KnowledgeSource.path, BiomeSource.dir] {
            probes[p] = "\(AccessProbe.probe(p))"
        }
        report["probes"] = probes

        // Today's totals per source, to cross-check parsers against each other.
        let dayStart = Calendar.current.startOfDay(for: Date())
        var today: [String: Any] = [:]
        for (k, b) in batches {
            var per: [String: Double] = [:]
            for s in b.apps where s.end > dayStart {
                let d = s.end.timeIntervalSince(max(s.start, dayStart))
                if d > 0 { per[s.bundleID, default: 0] += d }
            }
            let total = per.values.reduce(0, +)
            var hours = [Int](repeating: 0, count: 24)
            for s in b.apps where s.end > dayStart && !AppCatalog.ignored(s.bundleID) {
                var c = max(s.start, dayStart)
                while c < s.end {
                    let h = Calendar.current.component(.hour, from: c)
                    let next = min(s.end, Calendar.current.date(bySettingHour: h, minute: 0, second: 0, of: c)!.addingTimeInterval(3600))
                    hours[h] += Int(next.timeIntervalSince(c))
                    c = next
                }
            }
            today[k.rawValue] = ["minutes": Int(total / 60), "hourlyMinutes": hours.map { $0 / 60 },
                                 "span": b.apps.isEmpty ? "-" : "\(b.apps.map(\.start).min()!) … \(b.apps.map(\.end).max()!)",
                                 "top": per.sorted { $0.value > $1.value }.prefix(6).map { "\($0.key) \(Int($0.value / 60))m" }]
        }
        report["todayBySource"] = today

        if claimDeepSample() {
            let dir = NSHomeDirectory() + "/Library/Biome/streams/restricted/ScreenTime.AppUsage/local"
            let files = (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []
            var info: [String] = ["probe=\(AccessProbe.probe(dir)) files=\(files)"]
            for f in files.sorted().suffix(2) {
                if let data = FileManager.default.contents(atPath: dir + "/" + f) {
                    let ev = BiomeReader.events(in: data, layout: BiomeReader.screenTime, lo: 0, hi: Date().timeIntervalSinceReferenceDate + 86400)
                    info.append("\(f): \(data.count)B events=\(ev.count) first=\(ev.prefix(3).map { "\(Date(timeIntervalSinceReferenceDate: $0.time)) \($0.start) \($0.bundle)" }) last=\(ev.suffix(3).map { "\(Date(timeIntervalSinceReferenceDate: $0.time)) \($0.start) \($0.bundle)" })")
                } else { info.append("\(f): unreadable") }
            }
            let r = BiomeReader.load(stream: "ScreenTime.AppUsage", layout: BiomeReader.screenTime,
                                     range: DateInterval(start: Date().addingTimeInterval(-7 * 86400), end: Date()))
            info.append("load: \(r.1) slices=\(r.0.apps.count)")
            report["screenTimeStreamDebug"] = info
            report["streamSamples"] = [
                "ScreenTime.AppUsage": segbSample(NSHomeDirectory() + "/Library/Biome/streams/restricted/ScreenTime.AppUsage", hits: 2),
                "App.InFocus": segbSample(NSHomeDirectory() + "/Library/Biome/streams/restricted/App.InFocus", hits: 2),
            ]
        }

        var st: [String: Any] = [:]
        for p in ScreenTimeSource.candidatePaths where AccessProbe.probe(p) == .ok {
            if let db = try? SQLiteDB(copying: p) {
                var t: [String: Int] = [:]
                for name in db.tables() where name.hasPrefix("ZUSAGE") || name.hasPrefix("ZCORE") {
                    t[name] = (try? db.query("SELECT COUNT(*) FROM \(name)") { $0.int(0) })?.first ?? -1
                }
                let latest = (try? db.query("SELECT MAX(ZSTARTDATE) FROM ZUSAGEBLOCK") { $0.double(0) })?.first
                st[(p as NSString).lastPathComponent] = ["tables": t, "latestBlock": latest.map { ISO8601DateFormatter().string(from: Date(timeIntervalSinceReferenceDate: $0)) } ?? "none",
                                                          "blockColumns": Array(db.columns("ZUSAGEBLOCK")).sorted(),
                                                          "itemColumns": Array(db.columns("ZUSAGETIMEDITEM")).sorted()]
            }
        }
        report["screenTime"] = st

        if AccessProbe.probe(KnowledgeSource.path) == .ok, let db = try? SQLiteDB(copying: KnowledgeSource.path) {
            let streams: [String] = (try? db.query("SELECT ZSTREAMNAME, COUNT(*), MAX(ZSTARTDATE) FROM ZOBJECT GROUP BY ZSTREAMNAME ORDER BY 2 DESC LIMIT 40") { r in
                "\(r.string(0) ?? "?") n=\(r.int(1)) latest=\(ISO8601DateFormatter().string(from: Date(timeIntervalSinceReferenceDate: r.double(2))))"
            }) ?? []
            report["knowledgeStreams"] = streams
        }

        let biomeRoot = NSHomeDirectory() + "/Library/Biome/streams/restricted"
        if let names = try? FileManager.default.contentsOfDirectory(atPath: biomeRoot) {
            report["biomeStreams"] = names.sorted()
            if let files = try? FileManager.default.contentsOfDirectory(atPath: BiomeSource.dir) {
                report["biomeInFocusFiles"] = files.count
                if let f = files.sorted().last, let data = FileManager.default.contents(atPath: BiomeSource.dir + "/" + f) {
                    let ev = BiomeReader.events(in: data, layout: BiomeReader.inFocus, lo: 0, hi: Date().timeIntervalSinceReferenceDate + 86400)
                    report["biomeSampleEvents"] = ev.prefix(8).map { "\(Date(timeIntervalSinceReferenceDate: $0.time)) \($0.start ? "start" : "stop") \($0.bundle)" }
                    report["biomeSampleHeader"] = data.prefix(64).map { String(format: "%02x", $0) }.joined()
                }
            }
        }

        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Daybench")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: dir.appendingPathComponent("diagnostics.json"))
        }
    }

    /// Structural sample of a Biome stream: layout, a header, and raw bytes around the first
    /// few bundle identifiers with any timestamps found nearby. Used to build exact readers.
    static func segbSample(_ root: String, hits: Int = 6) -> [String: Any] {
        let fm = FileManager.default
        var out: [String: Any] = [:]
        guard let sub = try? fm.contentsOfDirectory(atPath: root) else { return ["error": "unreadable"] }
        out["subdirs"] = sub.sorted()
        var files: [(String, Int, Date)] = []
        if let e = fm.enumerator(atPath: root) {
            while let rel = e.nextObject() as? String {
                let p = root + "/" + rel
                var isDir: ObjCBool = false
                if fm.fileExists(atPath: p, isDirectory: &isDir), !isDir.boolValue,
                   let a = try? fm.attributesOfItem(atPath: p) {
                    files.append((rel, (a[.size] as? Int) ?? 0, (a[.modificationDate] as? Date) ?? .distantPast))
                }
            }
        }
        files.sort { $0.2 > $1.2 }
        out["files"] = files.prefix(12).map { "\($0.0) \($0.1)B \(ISO8601DateFormatter().string(from: $0.2))" }
        guard let newest = files.first(where: { $0.1 > 64 }), let data = fm.contents(atPath: root + "/" + newest.0) else { return out }
        let b = [UInt8](data)
        out["sampleFile"] = newest.0
        out["header"] = b.prefix(96).map { String(format: "%02x", $0) }.joined()
        let lo = Date().addingTimeInterval(-400 * 86400).timeIntervalSinceReferenceDate
        let hi = Date().addingTimeInterval(86400).timeIntervalSinceReferenceDate
        var samples: [[String: Any]] = []
        var i = 0
        while i < b.count - 2 && samples.count < hits {
            let len = Int(b[i + 1])
            if b[i] & 7 == 2, len >= 6, len < 100, i + 2 + len <= b.count,
               let s = String(bytes: b[(i + 2)..<(i + 2 + len)], encoding: .ascii),
               s.contains("."), s.first?.isLetter == true,
               s.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" || $0 == "_" }) {
                let w0 = max(0, i - 112), w1 = min(b.count, i + 2 + len + 112)
                var doubles: [String] = []
                var p = w0
                while p + 8 <= w1 {
                    var v: UInt64 = 0
                    for k in 0..<8 { v |= UInt64(b[p + k]) << (8 * k) }
                    let d = Double(bitPattern: v)
                    if d.isFinite, d > lo, d < hi {
                        doubles.append("@\(p - i) tag=\(p > 0 ? String(format: "%02x", b[p - 1]) : "-") \(ISO8601DateFormatter().string(from: Date(timeIntervalSinceReferenceDate: d)))")
                    }
                    p += 1
                }
                samples.append(["offset": i, "tag": String(format: "%02x", b[i]), "string": s,
                                "before": b[w0..<i].map { String(format: "%02x", $0) }.joined(),
                                "after": b[(i + 2 + len)..<w1].map { String(format: "%02x", $0) }.joined(),
                                "dates": doubles])
                i += 2 + len
            } else { i += 1 }
        }
        out["samples"] = samples
        return out
    }
}
