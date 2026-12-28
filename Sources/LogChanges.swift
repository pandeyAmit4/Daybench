import CoreServices
import Foundation

/// Asks macOS to note which AI logs are written to, so a refresh reads those and not thousands of files.
final class LogChanges: @unchecked Sendable {
    static let shared = LogChanges()
    private let lock = NSLock()
    private var changed: Set<String> = []
    private var lost = true          // true until we've been watching for a whole round, or when macOS dropped something
    private var stream: FSEventStreamRef?
    /// macOS reports real paths. Someone may keep ~/.claude elsewhere and link to it.
    private var real: [(real: String, path: String)] = []

    /// Starts watching, if it isn't already.
    func watch(_ folders: [String]) {
        lock.lock(); defer { lock.unlock() }
        guard stream == nil else { return }
        real = folders.map { (Self.resolved($0), $0) }
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, flags, _ in
            guard let info else { return }
            let list = (unsafeBitCast(paths, to: CFArray.self) as? [String] ?? []).prefix(count)
            Unmanaged<LogChanges>.fromOpaque(info).takeUnretainedValue().note(Array(list), lost: (0..<count).contains { LogChanges.needsFullLook(flags[$0]) })
        }
        guard let s = FSEventStreamCreate(nil, callback, &context, real.map(\.real) as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 5,
                                          FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagWatchRoot)) else { return }
        FSEventStreamSetDispatchQueue(s, DispatchQueue.global(qos: .utility))
        FSEventStreamStart(s)
        stream = s
    }

    /// Whether an event says more changed than the paths it names. A folder that's moved or removed takes its logs along
    /// without a word about them.
    static func needsFullLook(_ flag: FSEventStreamEventFlags) -> Bool {
        let f = Int(flag)
        if f & (kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagRootChanged) != 0 { return true }
        return f & kFSEventStreamEventFlagItemIsDir != 0 && f & (kFSEventStreamEventFlagItemRenamed | kFSEventStreamEventFlagItemRemoved) != 0
    }

    func note(_ paths: [String], lost missed: Bool = false) {
        lock.lock(); defer { lock.unlock() }
        if missed { lost = true }
        for p in paths {
            let r = real.first { p.hasPrefix($0.real + "/") }
            changed.insert(Self.log(r.map { $0.path + p.dropFirst($0.real.count) } ?? p))
        }
        if changed.count > 5000 { changed = []; lost = true }
    }

    /// What was written to since the last call. Nil means "can't tell: look at everything".
    func take() -> Set<String>? {
        lock.lock(); defer { lock.unlock() }
        let out = changed
        changed = []
        if lost || stream == nil { lost = stream == nil; return nil }
        return out
    }

    /// SQLite writes to side files first; the database is the log they belong to.
    static func log(_ path: String) -> String {
        for s in ["-wal", "-shm", "-journal"] where path.hasSuffix(".db" + s) { return String(path.dropLast(s.count)) }
        return path
    }

    static func resolved(_ p: String) -> String {
        guard let r = realpath(p, nil) else { return p }
        defer { free(r) }
        return String(cString: r)
    }
}
