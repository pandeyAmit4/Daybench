import AppKit
import ApplicationServices
import CoreServices
import SwiftUI

/// One AI coding session, as its own log describes it.
struct AgentRun: Identifiable, Hashable {
    enum State: Hashable { case working, yourTurn }
    var id: String             // the log file's path
    var h: AIHarness
    var project: String
    var cwd: String? = nil
    var state: State
    var started: Date          // when the current turn began, or as far back as we've seen it
    var changed: Date          // last thing logged; for `yourTurn`, when it finished
    var desktop = false        // runs inside the Claude app rather than a terminal
    var took: TimeInterval { changed.timeIntervalSince(started) }
}

/// Reads the end of a session log and says whether the agent is still working or has handed back to you.
/// Only record types, stop reasons, times and folder names are used, never what was said.
enum AgentLog {
    struct Reading: Equatable { var done: Bool; var started: Date?; var changed: Date; var cwd: String?; var desktop = false }

    static let tail = 512 * 1024

    static func read(_ url: URL, _ h: AIHarness) -> Reading? {
        guard let f = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? f.close() }
        let size = (try? f.seekToEnd()) ?? 0
        try? f.seek(toOffset: size > UInt64(tail) ? size - UInt64(tail) : 0)
        guard let data = try? f.readToEnd() else { return nil }
        return parse(data, h)
    }

    static func parse(_ data: Data, _ h: AIHarness) -> Reading? {
        var out: Reading?
        var started: Date?, cwd: String?, desktop = false
        func note(done: Bool, at t: Date) { out = Reading(done: done, started: nil, changed: t) }
        for line in data.split(separator: 0x0A) {
            // A line cut in half by the tail simply doesn't parse.
            guard let o = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                  let type = o["type"] as? String, let t = date(o["timestamp"]) else { continue }
            switch h {
            case .claudeCode:
                guard o["isSidechain"] as? Bool != true, let m = o["message"] as? [String: Any] else { continue }
                if let c = o["cwd"] as? String { cwd = c }
                if (o["entrypoint"] as? String)?.contains("desktop") == true { desktop = true }
                if type == "assistant" {
                    let stop = m["stop_reason"] as? String
                    note(done: stop != nil && stop != "tool_use" && stop != "pause_turn", at: t)
                } else if type == "user", o["isMeta"] as? Bool != true, o["isCompactSummary"] as? Bool != true {
                    let blocks = m["content"] as? [[String: Any]]
                    let isResult = blocks?.contains { $0["type"] as? String == "tool_result" } ?? false
                    if !isResult { started = t }
                    // Pressing Esc writes a user line of its own: that hands back to you too, without a card.
                    let text = (m["content"] as? String) ?? blocks?.first?["text"] as? String ?? ""
                    if text.hasPrefix("[Request interrupted") { out = nil; started = nil } else { note(done: false, at: t) }
                }
            case .codex:
                let p = o["payload"] as? [String: Any]
                if let c = p?["cwd"] as? String { cwd = c }
                switch p?["type"] as? String {
                case "task_started": started = t; note(done: false, at: t)
                case "task_complete": note(done: true, at: t)
                case "turn_aborted": out = nil; started = nil
                default: if out?.done == false { note(done: false, at: t) }
                }
            case .copilot:
                switch type {
                case "user.message": started = t; note(done: false, at: t)
                case "session.usage_checkpoint": note(done: true, at: t)
                case "assistant.turn_start", "tool.execution_start", "tool.execution_complete": note(done: false, at: t)
                default: break
                }
            case .antigravity: return nil       // a database, not a log that can be followed
            }
        }
        out?.started = started
        out?.cwd = cwd
        out?.desktop = desktop
        return out
    }

    private static func date(_ s: Any?) -> Date? { (s as? String).flatMap(ISO8601.parse) }

    /// Which tool a changed file belongs to, or nil for files that aren't a main session log.
    static func harness(for path: String) -> AIHarness? {
        if path.contains("/.claude/projects/"), path.hasSuffix(".jsonl"), !path.contains("/subagents/") { return .claudeCode }
        if path.contains("/.codex/sessions/"), path.hasSuffix(".jsonl") { return .codex }
        if path.contains("/.copilot/session-state/"), path.hasSuffix("/events.jsonl") { return .copilot }
        return nil
    }
}

/// The Claude app gives each chat an ID of its own, and keeps a small file that says which session log it belongs to.
enum ClaudeChats {
    private struct Chat: Decodable { var sessionId: String; var cliSessionId: String? }
    static let folder = URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support/Claude/claude-code-sessions")

    /// The link that opens one chat, or nil if it can't be told which one it is.
    static func link(for session: String, in folder: URL = folder) -> URL? {
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        guard !session.isEmpty, let e = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { return nil }
        // The one that just finished was written to last, so look at the newest first.
        let files = e.compactMap { $0 as? URL }.filter { $0.lastPathComponent.hasPrefix("local_") && $0.pathExtension == "json" }
            .map { ($0, (try? $0.resourceValues(forKeys: Set(keys)))?.contentModificationDate ?? .distantPast) }.sorted { $0.1 > $1.1 }
        for (f, _) in files {
            guard let d = try? Data(contentsOf: f), let c = try? JSONDecoder().decode(Chat.self, from: d), c.cliSessionId == session else { continue }
            guard c.sessionId.range(of: "^local_[A-Za-z0-9-]{1,64}$", options: .regularExpression) != nil else { return nil }
            return URL(string: "claude://code/continue?session=\(c.sessionId)")
        }
        return nil
    }
}

/// Follows AI session logs as they're written, and tells you when a long task is done and it's your turn.
@MainActor @Observable
final class AgentWatch {
    static let shared = AgentWatch()
    nonisolated private static let quietAfter: TimeInterval = 15 * 60, forgetAfter: TimeInterval = 3 * 3600

    private(set) var runs: [AgentRun] = []
    var enabled = UserDefaults.standard.object(forKey: "agents.notify") as? Bool ?? true {
        didSet { UserDefaults.standard.set(enabled, forKey: "agents.notify") }
    }
    /// Shorter tasks finish while you're still looking.
    var minMinutes = UserDefaults.standard.object(forKey: "agents.minMinutes") as? Int ?? 2 {
        didSet { UserDefaults.standard.set(minMinutes, forKey: "agents.minMinutes") }
    }

    @ObservationIgnored private var stream: FSEventStreamRef?
    @ObservationIgnored private var pending: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var starts: [String: Date] = [:]
    @ObservationIgnored private var told: [String: Date] = [:]
    @ObservationIgnored private var copilotProjects: [String: String] = [:]

    /// Runs worth showing. A tool that was closed or crashed mid-task just goes silent, so old "working" ones drop off.
    var current: [AgentRun] {
        if UsageStore.shared.demo { return Self.demo }
        let now = Date()
        return runs.filter { now.timeIntervalSince($0.changed) < ($0.state == .working ? Self.quietAfter : Self.forgetAfter) }
            .sorted { ($0.state == .yourTurn ? 0 : 1, $1.changed) < ($1.state == .yourTurn ? 0 : 1, $0.changed) }
    }
    var waiting: [AgentRun] { current.filter { $0.state == .yourTurn } }

    func start() {
        let home = NSHomeDirectory()
        let folders = [".claude/projects", ".codex/sessions", ".copilot/session-state"].map { "\(home)/\($0)" }
            .filter { FileManager.default.fileExists(atPath: $0) }
        guard stream == nil, !folders.isEmpty else { return }
        let callback: FSEventStreamCallback = { _, _, count, paths, _, _ in
            let list = (unsafeBitCast(paths, to: CFArray.self) as? [String] ?? []).prefix(count)
            let logs = Set(list.filter { AgentLog.harness(for: $0) != nil })
            guard !logs.isEmpty else { return }
            MainActor.assumeIsolated { for p in logs { AgentWatch.shared.touched(p) } }
        }
        guard let s = FSEventStreamCreate(nil, callback, nil, folders as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 2,
                                          FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes)) else { return }
        FSEventStreamSetDispatchQueue(s, .main)
        FSEventStreamStart(s)
        stream = s
        // What was already going on before Daybench opened, without announcing any of it.
        Task.detached(priority: .utility) {
            let cutoff = Date().addingTimeInterval(-Self.forgetAfter)
            var found: [(String, AIHarness, AgentLog.Reading)] = []
            for f in folders {
                guard let e = FileManager.default.enumerator(at: URL(fileURLWithPath: f), includingPropertiesForKeys: [.contentModificationDateKey]) else { continue }
                while let u = e.nextObject() as? URL {
                    guard let h = AgentLog.harness(for: u.path), let m = try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                          m > cutoff, let r = AgentLog.read(u, h) else { continue }
                    found.append((u.path, h, r))
                }
            }
            let list = found
            await MainActor.run { for (p, h, r) in list { AgentWatch.shared.apply(p, h, r) } }
        }
    }

    /// Reads a changed log once it has been still for a moment. While an agent is busy, that's at most every few seconds.
    private func touched(_ path: String) {
        guard pending[path] == nil, let h = AgentLog.harness(for: path) else { return }
        pending[path] = Task {
            // Long enough for a queued message or a stop hook to start the next turn before we call it done.
            try? await Task.sleep(for: .seconds(6))
            pending[path] = nil
            let reading = await Task.detached(priority: .utility) { AgentLog.read(URL(fileURLWithPath: path), h) }.value
            guard let run = apply(path, h, reading), run.state == .yourTurn else { return }
            announce(run)
        }
    }

    @discardableResult
    private func apply(_ path: String, _ h: AIHarness, _ reading: AgentLog.Reading?) -> AgentRun? {
        guard let r = reading else { runs.removeAll { $0.id == path }; starts[path] = nil; return nil }
        // The prompt can be further back than the part of the log we read; then keep the start we saw earlier.
        if let s = r.started { starts[path] = s } else if starts[path] == nil { starts[path] = r.changed }
        let name: String
        if h == .copilot { name = copilotName(path) } else {
            let folder = r.cwd.map { ($0 as NSString).lastPathComponent } ?? ""
            name = folder.isEmpty || r.cwd == NSHomeDirectory() ? "No project folder" : folder
        }
        let run = AgentRun(id: path, h: h, project: name, cwd: r.cwd, state: r.done ? .yourTurn : .working,
                           started: min(starts[path]!, r.changed), changed: r.changed, desktop: r.desktop)
        if let i = runs.firstIndex(where: { $0.id == path }) { runs[i] = run } else { runs.append(run) }
        return run
    }

    private func copilotName(_ path: String) -> String {
        let id = ((path as NSString).deletingLastPathComponent as NSString).lastPathComponent
        if copilotProjects[id] == nil { copilotProjects = TokenScanner.copilotProjects() }
        return copilotProjects[id] ?? "No project folder"
    }

    private func announce(_ run: AgentRun) {
        guard enabled, !UsageStore.shared.demo, Self.worthTelling(run, minMinutes: minMinutes, told: told[run.id], now: Date()) else { return }
        told[run.id] = run.changed
        guard !lookingAtIt(run) else { return }
        NudgeCenter.shared.post(Nudge(kind: .info, title: "\(run.h.name) is done in \(run.project)",
                                      body: "It worked for \(Fmt.duration(run.took)) and is waiting for you.",
                                      actions: [NudgeAction(id: "open.agent:\(run.id)", title: run.desktop ? "Open Chat" : "Show Terminal", primary: true),
                                                NudgeAction(id: "dismiss", title: "OK")]),
                                systemID: "agent.\(run.id)")
    }

    nonisolated static func worthTelling(_ run: AgentRun, minMinutes: Int, told: Date?, now: Date) -> Bool {
        run.state == .yourTurn && told != run.changed && run.took >= Double(minMinutes * 60) && now.timeIntervalSince(run.changed) < 180
    }

    private static let claudeApp = "com.anthropic.claudefordesktop"
    /// Terminals, then editors with one built in.
    private static let terminals = ["com.googlecode.iterm2", "com.mitchellh.ghostty", "dev.warp.Warp-Stable", "net.kovidgoyal.kitty", "com.github.wez.wezterm",
                                    "org.alacritty", "com.apple.Terminal", "com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92", "dev.zed.Zed"]

    private func lookingAtIt(_ run: AgentRun) -> Bool {
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        return run.desktop ? front == Self.claudeApp : Self.terminals.contains(front)
    }

    /// Opens the chat itself when it runs in the Claude app. For terminals and editors, matches the project name
    /// or working folder against open window titles via Accessibility and raises that window, falling back to the app.
    func open(_ id: String) {
        // A banner can be clicked long after the run left the list, so ask the log again.
        let existing = runs.first { $0.id == id }
        let reading = existing == nil ? AgentLog.harness(for: id).flatMap { AgentLog.read(URL(fileURLWithPath: id), $0) } : nil
        let desktop = existing?.desktop ?? reading?.desktop ?? false
        if desktop { openClaude(session: ((id as NSString).lastPathComponent as NSString).deletingPathExtension); return }

        let cwd = existing?.cwd ?? reading?.cwd
        let project = existing?.project ?? cwd.map { ($0 as NSString).lastPathComponent } ?? ""
        let harness = existing?.h ?? AgentLog.harness(for: id)
        let running = NSWorkspace.shared.runningApplications

        if AXIsProcessTrusted(), focusMatchingWindow(in: running, project: project, cwd: cwd, harness: harness) {
            return
        }
        guard let app = Self.terminals.lazy.compactMap({ w in running.first { $0.bundleIdentifier == w } }).first, let url = app.bundleURL else {
            Toast.shared.show("Couldn't find the app it's running in"); return
        }
        app.unhide()
        // Opening it, rather than only bringing it forward, also gives you a window if they were all closed.
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    private func focusMatchingWindow(in running: [NSRunningApplication], project: String, cwd: String?, harness: AIHarness?) -> Bool {
        var best: (score: Int, app: NSRunningApplication, window: AXUIElement)?
        for bundleID in Self.terminals {
            for app in running where app.bundleIdentifier == bundleID {
                let ax = AXUIElementCreateApplication(app.processIdentifier)
                AXUIElementSetMessagingTimeout(ax, 0.3)
                var raw: CFTypeRef?
                guard AXUIElementCopyAttributeValue(ax, kAXWindowsAttribute as CFString, &raw) == .success,
                      let windows = raw as? [AXUIElement] else { continue }
                for w in windows {
                    AXUIElementSetMessagingTimeout(w, 0.3)
                    var tRef: CFTypeRef?, dRef: CFTypeRef?
                    _ = AXUIElementCopyAttributeValue(w, kAXTitleAttribute as CFString, &tRef)
                    _ = AXUIElementCopyAttributeValue(w, kAXDocumentAttribute as CFString, &dRef)
                    let title = tRef as? String ?? ""
                    let doc = dRef as? String
                    let score = Self.matchScore(title: title, document: doc, project: project, cwd: cwd, harness: harness)
                    if score > (best?.score ?? 0) { best = (score, app, w) }
                }
            }
        }
        guard let hit = best else { return false }
        AXUIElementSetAttributeValue(hit.window, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(hit.window, kAXRaiseAction as CFString)
        hit.app.unhide()
        hit.app.activate()
        return true
    }

    /// Scores how well a terminal or editor window title/document matches an agent's project folder.
    nonisolated static func matchScore(title: String, document: String?, project: String, cwd: String?, harness: AIHarness? = nil, home: String = NSHomeDirectory()) -> Int {
        func isNameChar(_ c: Character) -> Bool {
            c.isLetter || c.isNumber || c == "-" || c == "_" || c == "."
        }
        /// `exact` leaves out folders inside it: "~/other" isn't a match for "~".
        func containsPath(_ haystack: String, _ path: String, exact: Bool) -> Bool {
            guard !path.isEmpty else { return false }
            var start = haystack.startIndex
            while let r = haystack.range(of: path, range: start..<haystack.endIndex) {
                let leftOK = r.lowerBound == haystack.startIndex || !isNameChar(haystack[haystack.index(before: r.lowerBound)])
                let rightOK = r.upperBound == haystack.endIndex || !(isNameChar(haystack[r.upperBound]) || (exact && haystack[r.upperBound] == "/"))
                if leftOK && rightOK { return true }
                start = r.upperBound
            }
            return false
        }

        let t = title.lowercased()
        let docPath: String = {
            guard let document else { return "" }
            if let u = URL(string: document), u.isFileURL { return u.path.lowercased() }
            return document.lowercased()
        }()
        var score = 0
        if let cwd, !cwd.isEmpty {
            let full = cwd.lowercased().hasSuffix("/") && cwd.count > 1 ? String(cwd.lowercased().dropLast()) : cwd.lowercased()
            let tilde = full.hasPrefix(home.lowercased()) ? "~" + full.dropFirst(home.count) : full
            // Every other window is somewhere inside your home folder, so for a chat started there only that folder itself counts.
            let exact = full == home.lowercased() || full == "/"
            let doc = docPath.count > 1 && docPath.hasSuffix("/") ? String(docPath.dropLast()) : docPath
            if (!doc.isEmpty && (doc == full || (!exact && doc.hasPrefix(full + "/"))))
                || containsPath(t, full, exact: exact)
                || (tilde != full && containsPath(t, tilde, exact: exact)) {
                score = 100
            }
        }
        let proj = project.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if score == 0, !proj.isEmpty, proj != "no project folder" {
            let parts = t.split { !isNameChar($0) }
            if parts.contains(where: { $0 == proj }) {
                score = 70
            }
        }
        if score > 0, let harness {
            let hint = switch harness { case .claudeCode: "claude"; case .codex: "codex"; case .copilot: "copilot"; case .antigravity: "antigravity" }
            if t.contains(hint) { score += 15 }
        }
        return score
    }

    private func openClaude(session: String) {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.claudeApp) else { Toast.shared.show("Couldn't find the Claude app"); return }
        Task {
            let link = await Task.detached(priority: .userInitiated) { ClaudeChats.link(for: session) }.value
            let cfg = NSWorkspace.OpenConfiguration()
            if let link { _ = try? await NSWorkspace.shared.open([link], withApplicationAt: app, configuration: cfg) }
            else { _ = try? await NSWorkspace.shared.openApplication(at: app, configuration: cfg) }
        }
    }

    private static var demo: [AgentRun] {
        let n = Date()
        return [AgentRun(id: "demo-1", h: .codex, project: "docs-site", state: .yourTurn, started: n.addingTimeInterval(-1500), changed: n.addingTimeInterval(-240)),
                AgentRun(id: "demo-2", h: .claudeCode, project: "atlas-web", state: .working, started: n.addingTimeInterval(-2400), changed: n)]
    }
}

// MARK: - Views

/// Who's working and who's waiting. On AI & Code, and in short form in the menu bar.
struct AgentList: View {
    @State private var watch = AgentWatch.shared
    var limit = 6

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { tl in
            VStack(spacing: 6) {
                ForEach(watch.current.prefix(limit)) { r in
                    let mine = r.state == .yourTurn
                    Button { watch.open(r.id) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: r.h.symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(r.h.color).frame(width: 18)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(r.project).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                                Text(r.h.name).font(.system(size: 10.5)).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            Text(mine ? "Your turn · \(Fmt.duration(max(60, tl.date.timeIntervalSince(r.changed)))) ago"
                                      : "Working · \(Fmt.duration(max(60, tl.date.timeIntervalSince(r.started))))")
                                .font(.system(size: 11, weight: .medium)).monospacedDigit()
                                .foregroundStyle(mine ? Category.connect.color : .secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(r.desktop ? "Open this chat in Claude" : "Show the terminal")
                }
            }
        }
    }
}

struct AgentsCard: View {
    @State private var watch = AgentWatch.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                CardHeader(title: "Agents", symbol: "person.2.wave.2", trailing: watch.waiting.isEmpty ? "all working" : "\(watch.waiting.count) waiting for you")
                Menu {
                    Toggle("Tell me when one finishes", isOn: $watch.enabled)
                    Picker("Only if it worked for at least", selection: $watch.minMinutes) {
                        Text("1 minute").tag(1); Text("2 minutes").tag(2); Text("5 minutes").tag(5); Text("15 minutes").tag(15)
                    }
                } label: { Image(systemName: watch.enabled ? "bell" : "bell.slash") }
                    .menuStyle(.button).buttonStyle(.glass).tint(nil).controlSize(.small).fixedSize()
                    .help("When to tell you").accessibilityLabel("Agent notifications")
            }
            AgentList()
        }
        .glassCard()
    }
}
