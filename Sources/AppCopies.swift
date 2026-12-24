import AppKit

/// Tells the copy of an app you opened from hidden ones that scripts start. macOS treats them as the same app, so
/// "the running Chrome" can turn out to be one with no window at all.
enum AppCopies {
    struct Found { var main: NSRunningApplication?; var hidden: [NSRunningApplication] }

    static func of(_ bundleID: String) -> Found { sort(NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)) }

    static func sort(_ all: [NSRunningApplication]) -> Found {
        let pids = all.map(\.processIdentifier)
        let r = split(pids.map { ($0, parent($0)) }, headless: Set(pids.filter(isHeadless)))
        return Found(main: all.first { $0.processIdentifier == r.main }, hidden: all.filter { r.copies.contains($0.processIdentifier) })
    }

    /// Apps you open belong to macOS itself (process 1). Of several copies, the others were started by a program.
    static func split(_ all: [(pid: pid_t, parent: pid_t?)], headless: Set<pid_t> = []) -> (main: pid_t?, copies: [pid_t]) {
        let visible = all.filter { !headless.contains($0.pid) }
        let main = all.count == 1 ? visible.first?.pid : visible.first { $0.parent == 1 }?.pid
        return (main, all.map(\.pid).filter { $0 != main })
    }

    static func parent(_ pid: pid_t) -> pid_t? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size ? pid_t(info.pbi_ppid) : nil
    }

    /// Browsers started with --headless never show a window.
    static func isHeadless(_ pid: pid_t) -> Bool {
        var mib = [CTL_KERN, KERN_PROCARGS2, pid], size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return false }
        var raw = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &raw, &size, nil, 0) == 0, size > 4 else { return false }
        let count = raw.withUnsafeBytes { Int($0.loadUnaligned(as: Int32.self)) }
        return headless(raw[4..<size], count: count)
    }

    /// The program's path, padding, then each argument, all ending in a zero. The environment follows, and isn't looked at.
    static func headless(_ raw: ArraySlice<UInt8>, count: Int) -> Bool {
        let parts = raw.split(separator: 0, maxSplits: Int.max, omittingEmptySubsequences: true)
        return parts.dropFirst().prefix(max(0, count)).contains { $0.starts(with: Array("--headless".utf8)) }
    }

    /// Opens an app, or brings forward the copy with your windows. With only hidden copies around, macOS would wake one
    /// of those and show nothing, so this asks for a fresh one.
    @MainActor static func open(_ url: URL, id: String, activate: Bool = true) {
        let found = of(id)
        if let main = found.main, activate { main.unhide() }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = activate
        cfg.createsNewApplicationInstance = found.main == nil && !found.hidden.isEmpty
        if let main = found.main, !found.hidden.isEmpty { if activate { main.activate() } }
        else { NSWorkspace.shared.openApplication(at: url, configuration: cfg) }
    }
}
