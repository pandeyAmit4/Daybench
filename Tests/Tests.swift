import Carbon.HIToolbox
import ImageIO
import SwiftUI

// A small test runner, so the project needs no Xcode project or packages. Run it with ./test.sh.
// It covers logic that takes plain input and gives plain output. It never touches your Daybench data.

/// Stands in for the app target, which isn't compiled into the tests.
struct OpenWindowBridge: View { var body: some View { EmptyView() } }

@MainActor var failures = 0
@MainActor func check(_ ok: Bool, _ what: String) {
    print(ok ? "  ok    \(what)" : "  FAIL  \(what)")
    if !ok { failures += 1 }
}

@main
struct Tests {
    @MainActor static func main() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Brussels")!
        func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
            cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
        }
        func slice(_ id: String, _ start: Date, _ seconds: Double) -> UsageSlice {
            UsageSlice(bundleID: id, start: start, duration: seconds, precise: true, device: nil)
        }
        func usage(_ s: [UsageSlice]) -> UsageBatch { var b = UsageBatch(); b.apps = s; return b }

        print("Daily stats")
        let editor = "com.apple.dt.Xcode"
        var day = StatsEngine.make(day: at(2026, 12, 1), batch: usage([slice(editor, at(2026, 12, 1, 9, 30), 3600)]), calendar: cal)
        check(abs(day.total - 3600) < 1, "one hour of use totals one hour")
        check(abs(day.hourTotal(9) - 1800) < 1 && abs(day.hourTotal(10) - 1800) < 1, "it's split across the two clock hours")
        day = StatsEngine.make(day: at(2026, 12, 2), batch: usage([slice(editor, at(2026, 12, 1, 23, 30), 3600)]), calendar: cal)
        check(abs(day.total - 1800) < 1, "a session over midnight counts only its own half")
        // Clocks go back on 25 October 2026: 2 AM happens twice, so 1:30 to 4:30 is four hours.
        let back = at(2026, 10, 25, 1, 30)
        day = StatsEngine.make(day: back, batch: usage([slice(editor, back, at(2026, 10, 25, 4, 30).timeIntervalSince(back))]), calendar: cal)
        check(abs(day.total - 4 * 3600) < 1 && abs(day.hourTotal(2) - 2 * 3600) < 1, "clocks going back: finishes, and 2 AM holds two hours")
        let ahead = at(2026, 3, 29, 1, 30)
        day = StatsEngine.make(day: ahead, batch: usage([slice(editor, ahead, 3600)]), calendar: cal)
        check(abs(day.hourly.reduce(0) { $0 + $1.values.reduce(0, +) } - 3600) < 1, "clocks going forward: no time lost")

        print("Wind-down")
        func night(_ d: Date, _ h: Int, _ m: Int = 0) -> String? { ToolsStore.night(at: d, hour: h, minute: m, calendar: cal) }
        check(night(at(2026, 12, 1, 23, 10), 23) != nil, "fires after the time you set")
        check(night(at(2026, 12, 1, 23, 10), 23) == night(at(2026, 12, 2, 1), 23), "after midnight is still the same night")
        check(night(at(2026, 12, 2, 9), 23) == nil, "never fires in the morning")
        check(night(at(2026, 12, 2, 9), 0, 30) == nil && night(at(2026, 12, 2, 1), 0, 30) != nil, "a time after midnight works")

        print("Live tracking")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("daybench-tests-\(UUID().uuidString)")
        let tracker = LiveTracker(folder: folder)
        let midnight = Calendar.current.startOfDay(for: Date())
        let lost = LiveTracker.Session(b: editor, s: midnight.addingTimeInterval(-600).timeIntervalSinceReferenceDate, e: midnight.addingTimeInterval(300).timeIntervalSinceReferenceDate)
        try? JSONEncoder().encode(lost).write(to: folder.appendingPathComponent("pending.json"))
        tracker.recover()
        let saved = tracker.load(DateInterval(start: midnight.addingTimeInterval(-86_400), end: midnight.addingTimeInterval(86_400))).apps
        check(saved.count == 2 && abs(saved.reduce(0) { $0 + $1.duration } - 900) < 1, "a session cut off by a crash is recovered and split at midnight")
        tracker.recover()
        check(tracker.load(DateInterval(start: midnight.addingTimeInterval(-86_400), end: midnight.addingTimeInterval(86_400))).apps.count == 2, "and only counted once")
        try? FileManager.default.removeItem(at: folder)

        print("AI burn")
        let now = at(2026, 12, 1, 19, 30)
        func request(_ minutesAgo: Double, _ h: AIHarness = .claudeCode, _ tokens: Int = 1000) -> TokenRecord {
            TokenRecord(id: UUID().uuidString, h: h, t: now.timeIntervalSince1970 - minutesAgo * 60, model: "m", project: "p", input: tokens, cacheRead: 0, cacheWrite: 0, output: 0)
        }
        // Working since 12:40, so windows open at 12:00 and 17:00. A six-hour look-back would get this wrong.
        let burn = BurnMath.compute(stride(from: 0, through: 410, by: 5).map { request(Double($0)) }, now: now)
        check(burn.windowStart == at(2026, 12, 1, 17), "Claude's window is anchored to the start of the day's work")
        check(BurnMath.compute([request(400)], now: now).windowStart == nil, "no window once five hours have passed")
        check(BurnMath.compute([request(5, .codex)], now: now).windowStart == nil, "other tools don't open a Claude window")
        check(BurnMath.compute(stride(from: 0, through: 60, by: 0.2).map { request($0) }, now: now).runaway != nil, "an hour nonstop counts as a possible loop")
        check(BurnMath.compute(stride(from: 0, through: 20, by: 0.2).map { request($0) }, now: now).runaway == nil, "twenty minutes doesn't")

        print("Command bar")
        func first(_ q: String) -> String? { CommandCatalog.parsed(q).first?.title }
        check(first("kill port 3000")?.contains("3000") == true, "kill port 3000")
        check(CommandCatalog.parsed("kill port 99999").isEmpty, "port numbers past 65535 are refused")
        check(first("keep awake 2h")?.contains("2h") == true, "keep awake 2h")
        check(first("awake 1h30")?.contains("1h 30m") == true, "awake 1h30")
        check(first("focus 40")?.contains("40") == true, "focus 40")
        check(CommandCatalog.parsed("grab text").isEmpty, "ordinary words aren't read as numbers")

        print("Calls")
        check(CallDetector.countsAsCall("com.microsoft.teams2") && CallDetector.countsAsCall("com.google.Chrome.helper"), "a meeting app or a browser counts")
        check(CallDetector.countsAsCall(""), "so does an app macOS can't name")
        check(!CallDetector.countsAsCall("com.apple.CoreSpeech") && !CallDetector.countsAsCall("com.apple.SiriNCService"), "Siri listening in the background doesn't")
        check(!CallDetector.countsAsCall(Brand.bundleID), "nor does Daybench")

        print("Shortcuts")
        func keys(_ k: Int, _ m: Int) -> Shortcut { Shortcut(key: UInt32(k), modifiers: UInt32(m)) }
        check(Shortcut.commandBarDefault.text == "⌥Space", "the default reads ⌥Space")
        check(keys(kVK_Return, cmdKey | shiftKey | optionKey | controlKey).keys == ["⌃", "⌥", "⇧", "⌘", "↩"], "modifiers are in macOS's order")
        check(keys(kVK_ANSI_K, controlKey | optionKey).problem(takenByMacOS: []) == nil, "⌃⌥K is fine")
        check(keys(kVK_ANSI_K, 0).problem(takenByMacOS: []) != nil && keys(kVK_ANSI_K, shiftKey).problem(takenByMacOS: []) != nil, "a plain or shifted letter is refused")
        check(keys(kVK_F6, 0).problem(takenByMacOS: []) == nil, "a function key on its own is fine")
        check(keys(kVK_ANSI_C, cmdKey).problem(takenByMacOS: []) != nil, "⌘C is refused, so copying keeps working")
        check(keys(kVK_Space, controlKey).problem(takenByMacOS: [keys(kVK_Space, controlKey)]) != nil, "one macOS uses is refused")
        let off = try? JSONEncoder().encode(Shortcut?.none)
        check(off != nil && (try? JSONDecoder().decode(Shortcut?.self, from: off!)) == .some(nil), "turning it off is remembered")

        print("Leftover files")
        func id(_ name: String, _ folder: String = "Caches") -> String? { LeftoverScanner.bundleID(from: name, folder: folder) }
        check(id("com.Acme.App.plist", "Preferences") == "com.acme.app", "a settings file maps to its app")
        check(id("AB12CD34EF.com.acme.shared", "Group Containers") == "com.acme.shared", "a team prefix is removed")
        check(id("com.apple.Safari") == nil && id("group.com.apple.notes", "Group Containers") == nil, "Apple's files are never considered")
        check(id("Slack") == nil && id("app.daybench.mac") == nil, "neither are plain names or Daybench itself")
        check(LeftoverScanner.belongsToInstalled("com.acme.app.helper", ["com.acme.app"]), "a helper belongs to its installed app")
        check(!LeftoverScanner.belongsToInstalled("com.acme.gone", ["com.acme.app"]), "a removed app from the same maker doesn't")

        print("Prices and budget")
        func rec(_ model: String, _ i: Int, _ r: Int = 0, _ w: Int = 0, _ o: Int = 0, long: Int? = nil, fast: Bool? = nil) -> TokenRecord {
            TokenRecord(id: UUID().uuidString, h: .claudeCode, t: 0, model: model, project: nil, input: i, cacheRead: r, cacheWrite: w, output: o, cacheWriteLong: long, fast: fast)
        }
        func cost(_ r: TokenRecord) -> Double { TokenPrice.of(r.model)?.cost(r) ?? -1 }
        func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.000001 }
        // The worked example on Anthropic's pricing page: 10,000 input, 40,000 cached and 15,000 output on Claude Opus 5.6.
        check(near(cost(rec("claude-opus-5-6", 10_000, 40_000, 0, 15_000)), 0.348), "matches Anthropic's own worked example")
        check(near(cost(rec("claude-opus-5-6", 0, 0, 1_000_000, 0, long: 400_000)), 0.6 * 5 + 0.4 * 8), "one-hour cache writes cost more than five-minute ones")
        check(near(cost(rec("claude-haiku-5-5", 100_000)), 0.01) && near(cost(rec("claude-haiku-5-5", 60_000, 60_000)), 0.06 * 0.5 + 0.06 * 0.05), "long prompts pay the long-prompt price")
        check(near(cost(rec("claude-opus-5-6", 1_000_000, fast: true)), 8), "fast mode is double")
        check(TokenPrice.of("claude-sonnet-5.5") == TokenPrice.of("claude-sonnet-5-5") && TokenPrice.of("claude-haiku-4-5-20251001") != nil && TokenPrice.of("claude-opus-5-6[1m]") != nil, "every way of writing a model finds its price")
        check(TokenPrice.of("Gemini") == nil && TokenPrice.of("claude-opus-9") == nil, "an unknown model has no price")
        var mixed = TokenTotals(); mixed.add(rec("claude-opus-5-6", 1000)); mixed.add(rec("Gemini", 500))
        check(near(mixed.cost, 0.004) && mixed.unpriced == 500, "its tokens are counted as unpriced, not as free")
        let budget = TokenBudget(unit: .dollars, amount: 20)
        check(budget.alert(used: 15.9, already: []) == nil && budget.alert(used: 16, already: []) == "warn", "warns from 80%")
        check(budget.alert(used: 18, already: ["warn"]) == nil && budget.alert(used: 20, already: ["warn"]) == "over", "once, then again when it's used up")
        check(budget.alert(used: 25, already: ["over"]) == nil, "and no more that day")
        check(TokenBudget.round(38_412_000) == 39_000_000 && TokenBudget.round(0) == 0, "suggestions are round numbers")

        print("AI tool logs")
        let logs = FileManager.default.temporaryDirectory.appendingPathComponent("daybench-logs-\(UUID().uuidString)/session-1")
        try? FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        func log(_ name: String, _ lines: [String]) -> URL {
            let u = logs.appendingPathComponent(name); try? lines.joined(separator: "\n").write(to: u, atomically: true, encoding: .utf8); return u
        }
        func claude(_ time: String, _ stop: String, _ out: Int) -> String {
            #"{"type":"assistant","timestamp":"2026-12-22T\#(time).000Z","cwd":"/Users/me/atlas","requestId":"r1","message":{"id":"m1","model":"claude-opus-5-6","stop_reason":"\#(stop)","usage":{"input_tokens":10,"cache_read_input_tokens":20,"cache_creation_input_tokens":30,"cache_creation":{"ephemeral_1h_input_tokens":12,"ephemeral_5m_input_tokens":18},"output_tokens":\#(out),"speed":"standard"}}}"#
        }
        let long = Date(timeIntervalSince1970: 0)
        let c = TokenScanner.parseClaude(log("claude.jsonl", [claude("10:00:00", "tool_use", 5), claude("10:00:01", "tool_use", 40), "half a li"]), cutoff: long).records
        check(c.count == 1 && c.first?.output == 40, "Claude Code: a reply logged twice counts once")
        check(c.first?.cacheWrite == 30 && c.first?.cacheWriteLong == 12 && c.first?.project == "atlas" && c.first?.fast == nil, "with its cache split, project and speed")
        let x = TokenScanner.parseCodex(log("codex.jsonl", [
            #"{"type":"turn_context","timestamp":"2026-12-22T10:00:00.000Z","payload":{"model":"gpt-6.1-terra","cwd":"/Users/me/docs"}}"#,
            #"{"type":"token_usage_record","timestamp":"2026-12-22T10:00:02.000Z","payload":{"response_id":"a","usage":{"input_tokens":100,"cached_input_tokens":60,"cache_write_input_tokens":10,"output_tokens":7}}}"#]), cutoff: long).records
        check(x.first?.input == 30 && x.first?.cacheRead == 60 && x.first?.cacheWrite == 10 && x.first?.model == "gpt-6.1-terra", "Codex: cached tokens aren't counted twice")
        let g = TokenScanner.parseCopilot(log("events.jsonl", [
            #"{"type":"session.usage_record","timestamp":"2026-12-22T10:00:02.000Z","data":{"usage":{"model":"claude-sonnet-5.5","inputTokens":100,"cacheReadTokens":80,"cacheWriteTokens":5,"outputTokens":9,"accounting":{"usageId":"u"}}}}"#]), cutoff: long, projects: ["session-1": "atlas"]).records
        // A log that grows is read on from where the last scan stopped.
        func more(_ u: URL, _ s: String) { if let f = try? FileHandle(forWritingTo: u) { f.seekToEndOfFile(); f.write(Data(s.utf8)); try? f.close() } }
        let codexUsage = { (id: String) in #"{"type":"token_usage_record","timestamp":"2026-12-22T10:00:09.000Z","payload":{"response_id":"\#(id)","usage":{"input_tokens":5,"output_tokens":1}}}"# }
        let growing = log("grow.jsonl", [#"{"type":"turn_context","payload":{"model":"gpt-6.1-terra","cwd":"/Users/me/docs"}}"#, codexUsage("a"), String(codexUsage("b").prefix(40))])
        let part1 = TokenScanner.parseCodex(growing, cutoff: long)
        more(growing, String(codexUsage("b").dropFirst(40)) + "\n")
        let part2 = TokenScanner.parseCodex(growing, cutoff: long, from: part1.resume)
        check(part1.records.map(\.id) == ["a"] && part2.records.map(\.id) == ["b"] && !part2.fresh && part2.records.first?.model == "gpt-6.1-terra" && part2.records.first?.project == "docs", "a growing log is read on, a half-written line too")
        check(TokenScanner.parseCodex(growing, cutoff: long, from: part2.resume).records.isEmpty, "nothing new, nothing read")
        try? Data((codexUsage("z") + "\n" + String(repeating: codexUsage("y") + "\n", count: 9)).utf8).write(to: growing)
        let redone = TokenScanner.parseCodex(growing, cutoff: long, from: part2.resume)
        check(redone.fresh && redone.records.first?.id == "z", "a rewritten one starts over")
        check(g.first?.input == 15 && g.first?.output == 9 && g.first?.project == "atlas", "Copilot: same, with the project looked up")

        print("Agents")
        func said(_ time: String, _ text: String, _ extra: String = "") -> String { #"{"type":"user","timestamp":"2026-12-22T\#(time).000Z","cwd":"/Users/me/atlas"\#(extra),"message":{"role":"user","content":"\#(text)"}}"# }
        let result = #"{"type":"user","timestamp":"2026-12-22T10:04:00.000Z","message":{"content":[{"type":"tool_result","content":"ok"}]}}"#
        func read(_ l: [String], _ h: AIHarness = .claudeCode) -> AgentLog.Reading? { AgentLog.parse(Data(l.joined(separator: "\n").utf8), h) }
        let busy = read([said("10:00:00", "go"), claude("10:01:00", "tool_use", 1), result])
        check(busy?.done == false && busy?.cwd == "/Users/me/atlas", "a tool still running means it's working")
        let done = read([said("10:00:00", "go"), claude("10:01:00", "tool_use", 1), result, claude("10:05:00", "end_turn", 1), #"{"type":"cost-state"}"#])
        check(done?.done == true && done.map { $0.changed.timeIntervalSince($0.started!) } == 300, "a finished turn is your turn, timed from your message")
        check(read([said("10:00:00", "go"), claude("10:05:00", "end_turn", 1), said("10:06:00", "and now this")])?.done == false, "a new message puts it back to work")
        check(read([said("10:00:00", "go"), claude("10:05:00", "end_turn", 1), said("10:06:00", "note", #","isMeta":true"#)])?.done == true, "the app's own notes don't")
        check(read([said("10:00:00", "go"), said("10:02:00", "[Request interrupted by user]")]) == nil, "stopping it yourself isn't news")
        func codex(_ time: String, _ kind: String) -> String { #"{"type":"event_msg","timestamp":"2026-12-22T\#(time).000Z","payload":{"type":"\#(kind)"}}"# }
        check(read([codex("10:00:00", "task_started"), codex("10:03:00", "token_count")], .codex)?.done == false && read([codex("10:00:00", "task_started"), codex("10:03:00", "task_complete")], .codex)?.done == true, "Codex says so itself")
        check(AgentLog.harness(for: "/Users/me/.claude/projects/p/s/subagents/agent-1.jsonl") == nil && AgentLog.harness(for: "/Users/me/.claude/projects/p/s.jsonl") == .claudeCode, "subagents don't count as sessions")
        let end = Date()
        let run = AgentRun(id: "a", h: .claudeCode, project: "p", state: .yourTurn, started: end.addingTimeInterval(-180), changed: end)
        check(AgentWatch.worthTelling(run, minMinutes: 2, told: nil, now: end) && !AgentWatch.worthTelling(run, minMinutes: 5, told: nil, now: end), "only long tasks are announced")
        check(!AgentWatch.worthTelling(run, minMinutes: 2, told: end, now: end) && !AgentWatch.worthTelling(run, minMinutes: 2, told: nil, now: end.addingTimeInterval(600)), "once, and never late")

        print("Calculator")
        func calc(_ s: String, comma: Bool = false) -> Double? { Calc.evaluate(s, commaIsDecimal: comma) }
        check(calc("12*1.21") == 14.52 && calc("(3+4)/2") == 3.5 && calc("2+3*4") == 14 && calc("-2^2") == -4, "sums, brackets and order")
        check(near(calc("18% of 240") ?? 0, 43.2) && near(calc("200+10%") ?? 0, 220) && near(calc("200 - 10%") ?? 0, 180), "percentages work like on a calculator")
        check(calc("1,234*2") == 2468 && calc("1,5*2", comma: true) == 3, "commas follow the country you're in")
        check(calc("3000") == nil && calc("kill port 3000") == nil && calc("2+") == nil && calc("1/0") == nil && calc("((2") == nil, "anything else isn't a sum")

        print("Windows")
        let desk = CGRect(x: 0, y: 25, width: 1500, height: 900)
        check(Snap.left.frame(in: desk, size: .zero) == CGRect(x: 0, y: 25, width: 750, height: 900), "left half")
        check(Snap.right.frame(in: desk, size: .zero, step: 1) == CGRect(x: 500, y: 25, width: 1000, height: 900) && Snap.right.frame(in: desk, size: .zero, step: 2) == CGRect(x: 1000, y: 25, width: 500, height: 900), "right again: two thirds, then a third, still against the edge")
        check(Snap.bottomRight.frame(in: desk, size: .zero) == CGRect(x: 750, y: 475, width: 750, height: 450), "a corner")
        check(Snap.center.frame(in: desk, size: CGSize(width: 3000, height: 100)).width == 1500, "a window never ends up bigger than the screen")
        let second = CGRect(x: 1500, y: 0, width: 3000, height: 1800)
        check(Snap.carry(CGRect(x: 0, y: 25, width: 750, height: 900), from: desk, to: second) == CGRect(x: 1500, y: 0, width: 1500, height: 1800), "a left half stays a left half on another display")
        check(HotAction.windows.count == Snap.allCases.count, "every move has a shortcut")
        let standard = HotAction.allCases.compactMap(\.standard)
        check(Set(standard.map(\.text)).count == standard.count, "no two shortcuts start out the same")

        print("World clock")
        let brussels = TimeZone(identifier: "Europe/Brussels")!, kolkata = TimeZone(identifier: "Asia/Kolkata")!, ny = TimeZone(identifier: "America/New_York")!
        check(WorldClock.difference(kolkata, from: brussels, at: at(2026, 12, 1)) == "+4h 30m" && WorldClock.difference(kolkata, from: brussels, at: at(2026, 7, 1)) == "+3h 30m", "half hours and summer time are counted")
        check(WorldClock.difference(ny, from: brussels, at: at(2026, 12, 1)) == "−6h" && WorldClock.difference(brussels, from: brussels, at: Date()) == "same time", "behind and equal")
        check(WorldClock.dayNote(ny, home: brussels, at: at(2026, 12, 1, 3)) == "Yesterday" && WorldClock.dayNote(kolkata, home: brussels, at: at(2026, 12, 31, 22)) == "Tomorrow" && WorldClock.dayNote(ny, home: brussels, at: at(2026, 12, 1, 12)) == nil, "yesterday and tomorrow, over new year too")
        check(WorldClock.search("san fr").first?.zone == "America/Los_Angeles" && WorldClock.search("sao").contains { $0.zone == "America/Sao_Paulo" }, "cities are found without their own zone or accents")

        print("Startup items")
        check(StartupScanner.disabled("disabled services = {\n\t\"com.a.b\" => disabled\n\t\"com.c.d\" => enabled\n\t\"com.e.f\" => true\n}") == ["com.a.b", "com.e.f"], "reads what's switched off")
        check(StartupScanner.guessName("com.google.keystone.agent") == "Google keystone" && StartupScanner.guessName("org.example.xpc") == "Example", "labels become readable")
        check(StartupScanner.guessName("homebrew.mxcl.postgresql@16") == "postgresql@16 (Homebrew)" && StartupScanner.guessName("com.github.facebook.watchman") == "Watchman", "Homebrew services and GitHub projects are told apart")
        let agent = logs.appendingPathComponent("a.plist")
        try? PropertyListSerialization.data(fromPropertyList: ["Label": "com.gone.helper", "ProgramArguments": ["/Applications/Gone.app/x"]], format: .xml, options: 0).write(to: agent)
        check(StartupScanner.read(agent, .mine, off: [])?.missing == true && StartupScanner.read(agent, .mine, off: ["com.gone.helper"])?.on == false, "a helper whose program is gone is spotted")

        print("Tidy")
        check(Tidy.kind("HEIC") == .images && Tidy.kind("pdf") == .documents && Tidy.kind("dmg") == .installers && Tidy.kind("mov") == .media && Tidy.kind("zzz") == .other && Tidy.kind("docx") == .documents, "files are sorted by kind")
        let mess = logs.appendingPathComponent("mess")
        try? FileManager.default.createDirectory(at: mess.appendingPathComponent("Project"), withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: mess.appendingPathComponent("Images"), withIntermediateDirectories: true)
        for f in ["a.png", "b.pdf", "c.crdownload", ".hidden", "Images/a.png"] { try? Data(f.utf8).write(to: mess.appendingPathComponent(f)) }
        func has(_ f: String) -> Bool { FileManager.default.fileExists(atPath: mess.appendingPathComponent(f).path) }
        check(Tidy.scan(mess, olderThan: 7).isEmpty, "new files are left alone")
        let found = Tidy.scan(mess, olderThan: 0)
        check(Set(found.map(\.url.lastPathComponent)) == ["a.png", "b.pdf"], "so are folders, hidden files and unfinished downloads")
        let moves = Tidy.move(found, in: mess)
        check(moves.count == 2 && has("Images/a 2.png") && has("Documents/b.pdf") && (try? String(contentsOf: mess.appendingPathComponent("Images/a.png"), encoding: .utf8)) == "Images/a.png", "nothing is overwritten")
        check(Tidy.undo(moves).isEmpty && has("a.png") && has("b.pdf") && !has("Documents") && has("Images/a.png"), "undo puts them back and removes only folders it emptied")

        print("Converter")
        let art = CGContext(data: nil, width: 400, height: 200, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        art.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1)); art.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
        let png = logs.appendingPathComponent("pic.png")
        let dest = CGImageDestinationCreateWithURL(png as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, art.makeImage()!, [kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 50.8, kCGImagePropertyGPSLatitudeRef: "N"]] as CFDictionary)
        CGImageDestinationFinalize(dest)
        func props(_ u: URL) -> [CFString: Any] { CGImageSourceCreateWithURL(u as CFURL, nil).flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] } ?? [:] }
        var options = Convert.Options(); options.maxSide = 100
        let small = try? Convert.image(png, to: Convert.freeName(logs, "pic", "jpg"), options)
        check(small.map { props($0)[kCGImagePropertyPixelWidth] as? Int } == 100 && small.map { props($0)[kCGImagePropertyPixelHeight] as? Int } == 50, "resizes in proportion")
        check(small.map { props($0)[kCGImagePropertyGPSDictionary] == nil } == true, "leaves the location out")
        options.strip = false; options.maxSide = nil
        let kept = try? Convert.image(png, to: Convert.freeName(logs, "pic", "jpg"), options)
        check(kept?.lastPathComponent == "pic 2.jpg" && kept.map { props($0)[kCGImagePropertyPixelWidth] as? Int } == 400, "never overwrites, and never enlarges")
        check(kept.map { props($0)[kCGImagePropertyGPSDictionary] != nil } == true, "keeps the details when asked to")
        let corner = kept.flatMap { NSBitmapImageRep(data: (try? Data(contentsOf: $0)) ?? Data())?.colorAt(x: 390, y: 10) }
        check((corner?.redComponent ?? 0) > 0.95 && (corner?.greenComponent ?? 0) > 0.95, "see-through parts turn white, not black")
        try? FileManager.default.removeItem(at: logs.deletingLastPathComponent())

        print("Toolbox")
        check(Set(ToolID.allCases.map(\.name)).count == ToolID.allCases.count && ToolID.allCases.allSatisfy { NSImage(systemSymbolName: $0.symbol, accessibilityDescription: nil) != nil }, "every tool has its own name and a real symbol")
        check(Snap.allCases.allSatisfy { NSImage(systemSymbolName: $0.symbol, accessibilityDescription: nil) != nil }, "so does every window move")
        check(ToolSection.allCases.allSatisfy { s in ToolID.allCases.contains { $0.section == s } }, "no section is empty")

        print(failures == 0 ? "\nAll passed." : "\n\(failures) failed.")
        exit(failures == 0 ? 0 : 1)
    }
}
