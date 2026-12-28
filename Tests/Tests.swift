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
    @MainActor static func main() async {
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

        print("The day's story")
        let ai = "com.anthropic.claudefordesktop"
        let d1 = at(2026, 12, 1)
        // Two hours in the editor with five minutes of Claude in the middle, lunch, then an hour of Claude.
        let story = StatsEngine.make(day: d1, batch: usage([
            slice(editor, at(2026, 12, 1, 9, 5), 55 * 60), slice(ai, at(2026, 12, 1, 10), 10 * 60), slice(editor, at(2026, 12, 1, 10, 10), 50 * 60),
            slice(editor, at(2026, 12, 1, 11, 20), 60), slice(ai, at(2026, 12, 1, 13), 3600)]), calendar: cal)
        let bs = DayStory.blocks(story, calendar: cal)
        check(bs.map(\.category) == [.develop, .ai], "a short detour doesn't split a stretch, and a lone minute isn't one")
        check(bs.first?.start == at(2026, 12, 1, 9, 5) && bs.first?.end == at(2026, 12, 1, 11) && bs.first?.apps == [editor, ai], "a stretch starts and ends with real use, its main app first")
        check(abs(bs.reduce(0) { $0 + $1.seconds } - (story.total - 60)) < 1, "no time is lost or counted twice")
        check(DayStory.longestBreak(bs, calendar: cal)?.length == 2 * 3600, "lunch is the longest break")
        check(DayStory.longestBreak([DayBlock(start: d1, end: at(2026, 12, 1, 0, 20), category: .ai, seconds: 1200, apps: [ai])] + bs, calendar: cal)?.length == 2 * 3600, "the night isn't a break")
        check(DayStory.blocks(StatsEngine.make(day: d1, batch: usage([]), calendar: cal), calendar: cal).isEmpty, "an empty day has no stretches")
        var hourly = usage([slice(editor, at(2026, 12, 1, 9), 1800), slice(editor, at(2026, 12, 1, 10), 1800)])
        for i in hourly.apps.indices { hourly.apps[i].precise = false }
        let hb = DayStory.blocks(StatsEngine.make(day: d1, batch: hourly, calendar: cal), calendar: cal)
        check(hb.count == 1 && hb[0].start == at(2026, 12, 1, 9) && hb[0].end == at(2026, 12, 1, 11) && abs(hb[0].seconds - 3600) < 1, "without exact sessions it uses whole hours")
        // Used 0 to 2 and 9 to 18: seven quiet hours take the room of one, and so do the six at the end.
        let rows = DayStory.hourPositions(used: (0..<24).map { $0 < 2 || (9..<18).contains($0) })
        check(rows.count == 25 && rows[2] == 2 && abs(rows[9] - 3) < 0.001 && abs(rows[18] - 12) < 0.001 && abs(rows[24] - 13) < 0.001
              && DayStory.hourPositions(used: [true, false, false, true]) == [0, 1, 2, 3, 4], "long unused hours are squeezed in the week, short gaps aren't")
        // 9 to 5 every day: at 1 PM you'd usually have four hours, not eight.
        let usual = (0..<24).map { (9..<17).contains($0) ? 3600.0 : 0 }
        check(DayStory.soFar(usual, at: at(2026, 12, 1, 13), calendar: cal) == 4 * 3600 && DayStory.soFar(usual, at: at(2026, 12, 1, 13, 30), calendar: cal) == 4.5 * 3600,
              "half a day is compared with half of a usual day")
        check(DayStory.comparison(3 * 3600, usual: 4 * 3600, unfinished: true) == "1h less than usual by this time"
              && DayStory.comparison(4 * 3600, usual: 4 * 3600 + 300, unfinished: false) == "About as much as usual"
              && DayStory.comparison(3600, usual: 0, unfinished: true) == nil, "says more, less, about the same, or nothing")
        let cut = DayStory.clipped(story, at: at(2026, 12, 1, 10, 0), calendar: cal)
        check(abs(cut.total - 55 * 60) < 1 && abs(cut.deepTime - 55 * 60) < 1 && cut.apps.count == 1, "a day cut off at 10 keeps only what came before")
        let moved = DayStory.changes(story.apps, cut.apps)
        check(moved.map(\.id) == [ai, editor] && abs(moved[0].delta - 70 * 60) < 1, "week changes put the biggest first")
        check(DayStory.headline(story, unfinished: true) == "A building day so far" && DayStory.headline(.empty(d1), unfinished: true) == "Today", "the title names what stood out")
        check(DayStory.titleLines("Visual Studio Code", width: 75, height: 47) == 2 && DayStory.titleLines("Visual Studio Code", width: 75, height: 30) == 1
              && DayStory.titleLines("Antigravity", width: 40, height: 90) == 1 && DayStory.titleLines("Microsoft Teams", width: 47, height: 90) == 1, "a long app name wraps only where it fits")
        check(DayStory.shortName("Microsoft Teams") == "Teams" && DayStory.shortName("Google Chrome") == "Chrome" && DayStory.shortName("Xcode") == "Xcode", "a name that doesn't fit loses its maker first")
        check(!SidebarFit.isSmall(960, was: false) && SidebarFit.isSmall(959, was: false) && SidebarFit.isSmall(999, was: true) && !SidebarFit.isSmall(1000, was: true), "the sidebar returns a little later than it leaves")
        let times = DayStory.usualTimes([bs, bs, []], calendar: cal)
        check(times?.start == 9 * 60 + 5 && times?.end == 14 * 60 && DayStory.usualTimes([bs], calendar: cal) == nil, "usual start and end need at least two days")

        print("Idle apps")
        let heavy = MemoryUser(id: "/Applications/A.app", name: "A", bytes: 900 << 20, bundleID: ai)
        let three = at(2026, 12, 1, 15)
        check(MemoryModel.idle([heavy], sessions: story.sessions, front: nil, now: three).first?.last == at(2026, 12, 1, 14), "an app unused for an hour is listed with when it was last used")
        check(MemoryModel.idle([heavy], sessions: story.sessions, front: ai, now: three).isEmpty
              && MemoryModel.idle([heavy], sessions: story.sessions, front: nil, now: at(2026, 12, 1, 14, 20)).isEmpty
              && MemoryModel.idle([heavy], sessions: [], front: nil, now: three).isEmpty
              && MemoryModel.idle([MemoryUser(id: "/x.app", name: "x", bytes: 900 << 20)], sessions: story.sessions, front: nil, now: three).isEmpty,
              "not the app in front, one just used, a menu bar app, or anything without records")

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

        func lib(_ p: String) -> URL { URL(fileURLWithPath: "/Users/a/Library/" + p) }
        check(LeftoverScanner.onlySettings([lib("Preferences/org.acme.tool.plist")]) && !LeftoverScanner.onlySettings([lib("Preferences/com.acme.app.plist"), lib("Caches/com.acme.app")]), "a lone settings file isn't listed")
        let shelf = FileManager.default.temporaryDirectory.appendingPathComponent("daybench-apps-\(UUID().uuidString)")
        let service = shelf.appendingPathComponent("Portal.app/Contents/XPCServices/Sign On.xpc/Contents")
        let framework = shelf.appendingPathComponent("Portal.app/Contents/Frameworks/PowerLiftKit.framework/Versions/A/Resources")
        try? FileManager.default.createDirectory(at: service, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: framework, withIntermediateDirectories: true)
        try? (["CFBundleIdentifier": "com.Acme.Broker"] as NSDictionary).write(to: service.appendingPathComponent("Info.plist"))
        try? (["CFBundleIdentifier": "com.microsoft.powerlift.PowerLiftKit"] as NSDictionary).write(to: framework.appendingPathComponent("Info.plist"))
        let nested = LeftoverScanner.nestedBundleIDs([shelf.path])
        check(nested == ["com.acme.broker", "com.microsoft.powerlift.powerliftkit"]
              && LeftoverScanner.belongsToInstalled("com.acme.broker", nested)
              && LeftoverScanner.belongsToInstalled("com.microsoft.powerlift.sqlite3", nested), "a service or framework deep inside an app keeps its data")
        try? FileManager.default.removeItem(at: shelf)

        print("Cleaner")
        check(AppCopies.split([(20, 1)], headless: [20]) == (nil, [20]) && AppCopies.split([(20, 1), (10, 1)], headless: [20]) == (10, [20]), "a windowless copy is never yours, even once its script is gone")
        let args = Array("/A/Chrome\0\0\0/A/Chrome\0--headless=new\0--port=0\0X=--headless\0".utf8)
        check(AppCopies.headless(args[...], count: 3) && !AppCopies.headless(args[...], count: 1), "a windowless copy is told by its arguments, not its environment")
        check(UninstallerModel.owns("com.acme.app.plist", "com.acme.app") && UninstallerModel.owns("TEAM.com.acme.app", "com.acme.app") && !UninstallerModel.owns("com.acme.app-ide.plist", "com.acme.app") && !UninstallerModel.owns("com.acme.appUpdater.plist", "com.acme.app"), "removing an app leaves apps with a similar ID alone")
        check(!UninstallerModel.owns("com.acme.app.beta.plist", "com.acme.app", others: ["com.acme.app.beta"]) && UninstallerModel.owns("com.acme.app.beta.plist", "com.acme.app"), "an installed beta keeps its settings")
        check(!StorageModel.offersCache("com.apple.Safari", running: []) && !StorageModel.offersCache("com.acme.app.ShipIt", running: ["com.Acme.app"]) && StorageModel.offersCache("com.acme.app", running: ["com.other.app"]) && StorageModel.offersCache("pip", running: ["com.other.app"]), "caches of open apps and macOS aren't offered")
        let shelf2 = FileManager.default.temporaryDirectory.appendingPathComponent("daybench-caches-\(UUID().uuidString)")
        for f in ["com.acme.app", "com.open.app", "com.apple.x", "pip"] { try? FileManager.default.createDirectory(at: shelf2.appendingPathComponent(f), withIntermediateDirectories: true) }
        var cacheFolder = StorageFolder(name: "c", path: shelf2.path, symbol: "", hint: "", clearable: true, mixed: true)
        try? Data(count: 20_000).write(to: shelf2.appendingPathComponent("loose.bin"))
        let (offered, unmeasured) = StorageModel.shared.contents(of: cacheFolder, running: ["com.open.app"])
        check(Set(offered.map(\.url.lastPathComponent)) == ["com.acme.app", "pip", "loose.bin"] && !offered.contains(where: \.checked), "clearing app caches starts with nothing ticked")
        check(offered.first?.url.lastPathComponent == "loose.bin" && offered[0].size >= 20_000 && Set(unmeasured.map(\.lastPathComponent)) == ["com.acme.app", "pip"], "Clear opens without adding up folders first")
        let du = StorageModel.sizes("120\t/c/com.acme.app\n8\t/c/My cache\n0\t/c/pip\n140\t/c\n")
        check(du.total == 143_360 && du.inside == ["com.acme.app": 122_880, "My cache": 8_192, "pip": 0] && StorageModel.sizes("64\t/c\n").total == 65_536 && StorageModel.sizes("").total == 0, "one look at a folder gives its size and the size of what's inside")
        cacheFolder.mixed = false
        check(StorageModel.shared.contents(of: cacheFolder, running: []).items.allSatisfy(\.checked), "a folder that's rebuilt as a whole starts ticked")
        check(StorageModel.shared.folders.filter(\.mixed).map(\.path) == ["~/Library/Caches"], "Library/Caches is treated as mixed")
        try? FileManager.default.removeItem(at: shelf2)
        let den = FileManager.default.temporaryDirectory.appendingPathComponent("daybench-editor-\(UUID().uuidString)")
        let edApp = InstalledApp(url: den.appendingPathComponent("Ed.app"), name: "Ed", bundleID: "com.acme.ed")
        for f in ["Ed.app/Contents/Resources/app", "Library/Application Support/EdCode", ".ed", "Library/Application Support/Google/Chrome"] { try? FileManager.default.createDirectory(at: den.appendingPathComponent(f), withIntermediateDirectories: true) }
        func product(_ j: String) { try? Data(j.utf8).write(to: den.appendingPathComponent("Ed.app/Contents/Resources/app/product.json")) }
        product("{\"nameShort\": \"EdCode\", \"dataFolderName\": \".ed\"}")
        check(UninstallerModel.ownPlaces(edApp, home: den).data.map(\.lastPathComponent) == ["EdCode", ".ed"], "an editor's settings and extensions are found")
        product("{\"nameShort\": \"../..\", \"dataFolderName\": \"..\"}")
        check(UninstallerModel.ownPlaces(edApp, home: den).data.isEmpty, "a name that points elsewhere is ignored")
        check(UninstallerModel.ownPlaces(InstalledApp(url: edApp.url, name: "Google Chrome", bundleID: "com.google.Chrome"), home: den).data.map(\.lastPathComponent) == ["Chrome"], "a browser's profiles are found")
        try? FileManager.default.removeItem(at: den)
        let picks = CleanRequest.picked([TrashCandidate(url: lib("a"), size: 1, checked: false), TrashCandidate(url: lib("b"), size: 2)])
        check(picks?.items.map(\.size) == [2, 1] && picks?.items.allSatisfy(\.checked) == true && CleanRequest.picked([]) == nil, "what you pick arrives ticked, largest first")
        check(AppCopies.split([(10, 1)]) == (10, []) && AppCopies.split([(10, 500)]) == (10, []), "one copy of an app is the app")
        check(AppCopies.split([(20, 500), (10, 1), (21, 500)]) == (10, [20, 21]) && AppCopies.split([(20, 500), (21, 500)]) == (nil, [20, 21]), "copies started by a script are told apart from yours")
        check(["Figma.dmg", "Figma-1.2-arm64.dmg", "figma (1).dmg", "Install Figma.pkg", "FigmaInstaller.dmg", "Figma_v3.zip"].allSatisfy { Installers.matches($0, "Figma") }, "an installer is matched to its app")
        check(Installers.matches("googlechrome.dmg", "Google Chrome") && Installers.matches("zoomusInstallerFull.pkg", "zoom.us"), "whatever the spacing")
        check(!Installers.matches("CodeRunner.dmg", "Code") && !Installers.matches("Figments.dmg", "Figma") && !Installers.matches("Notes from the vet.pkg", "Notes") && !Installers.matches("Go.dmg", "Go"), "part of another name isn't a match")
        let today = at(2026, 12, 1), figma = [Installers.App(name: "Figma", changed: at(2026, 11, 20))]
        func done(_ f: String, _ added: Date) -> Bool { Installers.judge(file: f, added: added, apps: figma, now: today).done }
        check(done("Figma.dmg", at(2026, 11, 19)) && !done("Figma.dmg", at(2026, 11, 25)), "ticked once the app is newer than the download, not before")
        check(done("Other.pkg", at(2026, 9, 1)) && !done("Other.pkg", at(2026, 11, 25)), "an unknown package is ticked after a month")
        check(!done("Family archive.dmg", at(2020, 1, 1)), "an unknown disk image never is, since it could be your own")
        let pile = FileManager.default.temporaryDirectory.appendingPathComponent("daybench-pile-\(UUID().uuidString)")
        let deep = pile.appendingPathComponent("Installers & Archives"), app = pile.appendingPathComponent("Thing.app/Contents")
        for d in [deep, app] { try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
        let bytes = Data((0..<900_000).map { _ in UInt8.random(in: 0...255) })
        for f in ["Figma.dmg", "photo.jpg", "app.zip", "notes.zip", "small.zip"] { try? bytes.prefix(f == "small.zip" ? 9_000 : 900_000).write(to: pile.appendingPathComponent(f)) }
        try? bytes.write(to: deep.appendingPathComponent("Old.pkg"))
        try? bytes.write(to: app.appendingPathComponent("inside.dmg"))
        let piled = Set(Installers.scan([pile], apps: figma, hasApp: { $0.lastPathComponent != "notes.zip" }).map(\.url.lastPathComponent))
        check(piled == ["Figma.dmg", "app.zip", "Old.pkg"], "finds installers in subfolders and zipped apps, not other files or ones inside an app")
        func zip(_ name: String, _ what: String) -> URL {
            let u = pile.appendingPathComponent(name), p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/zip"); p.arguments = ["-qr", u.path, what]; p.currentDirectoryURL = pile
            try? p.run(); p.waitUntilExit(); return u
        }
        try? Data("x".utf8).write(to: app.appendingPathComponent("Info.plist"))
        check(Installers.zipHasApp(zip("a.zip", "Thing.app")) && !Installers.zipHasApp(zip("b.zip", "photo.jpg")) && !Installers.zipHasApp(pile.appendingPathComponent("notes.zip")), "a zip counts only with an app in it")
        try? FileManager.default.removeItem(at: pile)
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("daybench-home-\(UUID().uuidString)")
        for f in ["Movies/trip.mov", "models/new.safetensors", "Pictures/Photos Library.photoslibrary/originals/x.mov", "VM.utm/disk.qcow2", ".cache/huggingface/blob", ".cache/uv/x", ".cache/mine/x", ".ssh/key", ".Trash/old", "Library/Caches/c", "web/node_modules/n", "small.txt"] {
            let u = home.appendingPathComponent(f)
            try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? bytes.prefix(f == "small.txt" ? 100 : 900_000).write(to: u)
        }
        let find = Process(), found2 = Pipe()
        find.executableURL = URL(fileURLWithPath: "/usr/bin/find"); find.arguments = StorageModel.bigSearch(home.path, over: 500_000); find.standardOutput = found2
        try? find.run()
        let big2 = Set(String(decoding: found2.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).split(separator: "\0").map { ($0 as NSString).lastPathComponent })
        check(big2 == ["trip.mov", "new.safetensors"], "large files: any kind counts, but nothing inside a library, a virtual machine, Library or a hidden folder")
        let secret = HiddenFolder.candidates(home)
        check(Set(secret.map(\.url.lastPathComponent)) == ["uv", "mine", ".ssh"] && Set(secret.filter(\.removable).map(\.url.lastPathComponent)) == ["uv", "mine"], "hidden folders: only caches can be removed, and Hugging Face has its own list")
        check(secret.filter(\.unknown).map(\.url.lastPathComponent) == ["mine"], "a cache Daybench doesn't know is marked, so Select All skips it")
        try? FileManager.default.removeItem(at: home)

        // Old and new ways Hugging Face lays out its cache: files in the model's folder, or links to a common one.
        let hf = FileManager.default.temporaryDirectory.appendingPathComponent("daybench-hf-\(UUID().uuidString)").resolvingSymlinksInPath(), hub = hf.appendingPathComponent("hub")
        func put(_ p: String, _ n: Int = 100_000) { let u = hub.appendingPathComponent(p); try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try? bytes.prefix(n).write(to: u) }
        func link(_ p: String, _ to: String) { let u = hub.appendingPathComponent(p); try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try? FileManager.default.createSymbolicLink(atPath: u.path, withDestinationPath: to) }
        func blob(_ c: String) -> String { "blobs/\(c)\(c)/" + String(repeating: c, count: 64) }
        let (oneFile, bothFile, twoFile, looseFile) = (blob("a"), blob("b"), blob("c"), blob("d"))
        for b in [oneFile, bothFile, twoFile, looseFile] { put(b, 400_000); put(b + ".refs", 90); put(b + ".lock", 1) }
        put("blobs/.huggingface-shared-blobs", 2)
        put("models--acme--old/blobs/w"); link("models--acme--old/snapshots/1/model.bin", "../../blobs/w")
        link("models--acme--one/blobs/1", "../../" + oneFile); link("models--acme--one/blobs/2", "../../" + bothFile); link("models--acme--one/snapshots/1/model.bin", "../../blobs/1")
        link("models--acme--two/blobs/2", "../../" + bothFile); link("models--acme--two/blobs/3", hub.path + "/" + twoFile)
        put("datasets--acme--set/blobs/d"); put(".locks/x"); put("version.txt")
        var cached = ModelCache.scan(hf)
        func model(_ n: String) -> ModelCache.Item? { cached.first { $0.name == n } }
        func goes(_ i: ModelCache.Item?) -> Set<String> { Set((i?.also ?? []).map { "blobs/" + $0.pathComponents.suffix(2).joined(separator: "/") }) }
        check(Set(cached.map(\.name)) == ["acme/old", "acme/one", "acme/two", "acme/set"] && model("acme/set")?.kind == "Dataset", "each model and dataset is listed, and a file that just arrived isn't called unused")
        check(goes(model("acme/one")) == [oneFile] && model("acme/one")?.sharedWith == ["acme/two"] && goes(model("acme/two")) == [twoFile] && goes(model("acme/old")) == [], "a file twoFile models use goes with neither")
        check((model("acme/one")?.size ?? 0) >= 400_000 && (model("acme/one")?.size ?? 0) < 600_000, "its size is what removing it frees")
        let late = ModelCache.scan(hf, now: Date().addingTimeInterval(3 * 86_400)).first { $0.name == "Files no model uses" }
        check(late.map { $0.url.path.hasSuffix(looseFile) && $0.also.isEmpty } == true, "files nothing links to are offered after a day, never Hugging Face's own notes")
        try? FileManager.default.removeItem(at: hub.appendingPathComponent("models--acme--two"))
        cached = ModelCache.scan(hf)
        check(goes(model("acme/one")) == [oneFile, bothFile], "once the other model is gone, the shared file goes too")
        try? FileManager.default.removeItem(at: hf)
        check(ModelCache.scan(hf).isEmpty, "no cache, no list")
        let grouped = MemoryModel.group([("/Applications/A.app/Contents/MacOS/A", 200 << 20), ("/Applications/A.app/Contents/Frameworks/H.app/Contents/MacOS/H", 300 << 20), ("/Applications/AB.app/Contents/MacOS/AB", 90 << 20), ("/usr/bin/node", 200 << 20), ("/opt/node", 200 << 20), ("/usr/bin/tiny", 1 << 20)],
                                        into: [MemoryUser(id: "/Applications/A.app/Contents/Frameworks/H.app", name: "H", bytes: 0), MemoryUser(id: "/Applications/A.app", name: "A", bytes: 0), MemoryUser(id: "/Applications/AB.app", name: "AB", bytes: 0)])
        check(grouped.apps.map(\.name) == ["A", "AB"] && grouped.apps[0].bytes == 500 << 20, "an app's helpers count toward it, a similar name doesn't")
        check(grouped.others.count == 1 && grouped.others[0].name == "node" && grouped.others[0].count == 2, "other programs are added up by name")
        func pins(_ saved: [String]?) -> [ToolID] { ToolboxStore.startingPins(saved) }
        check(pins(["storage", "uninstaller"]) == [.storage, .cleaner], "a pinned Uninstaller becomes the Cleaner")
        check(pins(nil) == [.cleaner] && pins([]) == [] && pins(["storage"]) == [.storage], "the Cleaner starts pinned, and stays off once taken off")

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
        check(part1.records.map(\.key) == [.init(.codex, "a")] && part2.records.map(\.key) == [.init(.codex, "b")] && !part2.fresh && part2.records.first?.model == "gpt-6.1-terra" && part2.records.first?.project == "docs", "a growing log is read on, a half-written line too")
        check(TokenScanner.parseCodex(growing, cutoff: long, from: part2.resume).records.isEmpty, "nothing new, nothing read")
        try? Data((codexUsage("z") + "\n" + String(repeating: codexUsage("y") + "\n", count: 9)).utf8).write(to: growing)
        let redone = TokenScanner.parseCodex(growing, cutoff: long, from: part2.resume)
        check(redone.fresh && redone.records.first?.key == .init(.codex, "z"), "a rewritten one starts over")
        check(g.first?.input == 15 && g.first?.output == 9 && g.first?.project == "atlas", "Copilot: same, with the project looked up")

        print("Only what changed")
        let saved0 = TokenRecord(id: "msg-1", h: .codex, t: 5, model: "gpt-6.1-terra-with-a-long-name", project: "atlas", input: 1, cacheRead: 2, cacheWrite: 3, output: 4, cacheWriteLong: 2, fast: true)
        let again = (try? JSONEncoder().encode(saved0)).flatMap { try? JSONDecoder().decode(TokenRecord.self, from: $0) }
        check(again?.key == saved0.key && again?.total == 10 && again?.model == saved0.model && again?.project == "atlas" && again?.cacheWriteLong == 2 && again?.fast == true, "a saved AI record comes back the same")
        let older = try? JSONDecoder().decode(TokenRecord.self, from: Data(#"{"id":"msg-1","h":"codex","t":5,"model":"m","input":1,"cacheRead":2,"cacheWrite":3,"output":4}"#.utf8))
        check(older?.key == saved0.key && older?.total == 10, "and one saved by 1.1 is still understood")
        check(TokenRecord.Key(.codex, "a") != TokenRecord.Key(.claudeCode, "a"), "two tools can use the same request ID")
        check(LogChanges.log("/x/chat.db-wal") == "/x/chat.db" && LogChanges.log("/x/chat.jsonl") == "/x/chat.jsonl", "a write to a database's side file counts as one to the database")
        func flags(_ f: Int...) -> FSEventStreamEventFlags { FSEventStreamEventFlags(f.reduce(0, |)) }
        check(LogChanges.needsFullLook(flags(kFSEventStreamEventFlagItemIsDir, kFSEventStreamEventFlagItemRenamed)) && LogChanges.needsFullLook(flags(kFSEventStreamEventFlagMustScanSubDirs)), "a moved folder means looking at everything")
        check(!LogChanges.needsFullLook(flags(kFSEventStreamEventFlagItemIsFile, kFSEventStreamEventFlagItemRenamed)) && !LogChanges.needsFullLook(flags(kFSEventStreamEventFlagItemIsDir, kFSEventStreamEventFlagItemCreated)), "a moved file or a new folder doesn't")
        let userHome = FileManager.default.homeDirectoryForCurrentUser.path
        check(TokenScanner.harness(of: userHome + "/.claude/projects/p/a.jsonl") == .claudeCode && TokenScanner.harness(of: userHome + "/.claude/projects/p/a.txt") == nil
              && TokenScanner.harness(of: userHome + "/.claude/projects/.x/a.jsonl") == nil && TokenScanner.harness(of: "/tmp/a.jsonl") == nil, "only real logs are read")

        // A made-up Biome file: 32 bytes of header, then one app start per record.
        let biome = logs.appendingPathComponent("biome"), t0 = Date().timeIntervalSinceReferenceDate
        func focus(_ time: Double, _ id: String) -> Data {
            var d = Data([0x08, 1, 0x11]); withUnsafeBytes(of: time.bitPattern.littleEndian) { d.append(contentsOf: $0) }
            d.append(contentsOf: [0x1a, UInt8(id.utf8.count)]); d.append(Data(id.utf8)); return d
        }
        let oneDay = 86_400.0, seen = BiomeReader.Parsed()
        var file0 = Data(count: 32) + focus(t0 - 5 * oneDay, "com.apple.Safari") + focus(t0 - oneDay, "com.apple.Notes") + Data(count: 32)
        func events(_ lo: Double, _ hi: Double) -> [String] {
            try? file0.write(to: biome)
            let a = try? FileManager.default.attributesOfItem(atPath: biome.path)
            return seen.events(biome.path, size: Int64(file0.count), modified: a?[.modificationDate] as? Date, layout: BiomeReader.screenTime, lo: t0 - lo * oneDay, hi: t0 - hi * oneDay).map(\.bundle)
        }
        check(events(7, 3) == ["com.apple.Safari"] && events(7, -1) == ["com.apple.Safari", "com.apple.Notes"], "looking at last week first doesn't hide this week")
        try? FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000_000)], ofItemAtPath: biome.path)
        let fixed = Date(timeIntervalSince1970: 1_000_000)
        func same(_ lo: Double) -> [String] { seen.events(biome.path, size: Int64(file0.count), modified: fixed, layout: BiomeReader.screenTime, lo: t0 - lo * oneDay, hi: t0).map(\.bundle) }
        check(same(2) == ["com.apple.Notes"] && same(9).count == 2, "and going further back reads the file again")
        file0 = file0.dropLast(32) + focus(t0 - 60, "com.apple.Mail") + Data(count: 32)
        check(events(7, -1).last == "com.apple.Mail", "a file that grew is read again")

        check(Heartbeat.interval(visible: true, focusing: false) == 1 && Heartbeat.interval(visible: false, focusing: true) == 1 && Heartbeat.interval(visible: false, focusing: false) == 5, "seconds are only counted one by one when someone can see them")
        check(abs(WellnessStore.elapsed(from: now, to: now.addingTimeInterval(5.4)) - 5.4) < 0.01 && WellnessStore.elapsed(from: nil, to: now) == 1, "a slower timer still counts all the time")
        check(WellnessStore.elapsed(from: now, to: now.addingTimeInterval(8 * 3600)) == 1 && WellnessStore.elapsed(from: now, to: now.addingTimeInterval(-60)) == 1, "but not a night's sleep, or a clock set back")

        print("Opening the chat that's done")
        let chats = logs.appendingPathComponent("chats/a/b")
        try? FileManager.default.createDirectory(at: chats, withIntermediateDirectories: true)
        func chat(_ id: String, _ session: String) { try? Data(#"{"sessionId":"\#(id)","cliSessionId":"\#(session)","title":"x"}"#.utf8).write(to: chats.appendingPathComponent("local_\(session).json")) }
        chat("local_11-aa", "one"); chat("local_22-bb", "two"); chat("local_x&source=evil", "three")
        let chatRoot = logs.appendingPathComponent("chats")
        check(ClaudeChats.link(for: "two", in: chatRoot)?.absoluteString == "claude://code/continue?session=local_22-bb", "the session's own chat is found")
        check(ClaudeChats.link(for: "none", in: chatRoot) == nil && ClaudeChats.link(for: "", in: chatRoot) == nil, "an unknown session opens just the app")
        check(ClaudeChats.link(for: "three", in: chatRoot) == nil, "an ID that isn't one never becomes a link")
        let doneCard = Nudge(kind: .info, title: "Claude Code is done", body: "", actions: [.init(id: "open.agent:/x.jsonl", title: "Open Chat", primary: true), .init(id: "dismiss", title: "OK")])
        check(doneCard.clickAction == "open.agent:/x.jsonl", "clicking the card does what its button does")
        check(Nudge(kind: .water, title: "", body: "", actions: [.init(id: "water.log", title: "", primary: true)]).clickAction == "open", "but never logs a glass by accident")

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

        check(StartupScanner.startsByItself(["RunAtLoad": true]) && StartupScanner.startsByItself(["KeepAlive": ["SuccessfulExit": false]]) && !StartupScanner.startsByItself(["StartInterval": 3600]) && !StartupScanner.startsByItself(["RunAtLoad": false, "MachServices": ["a": true]]), "only helpers that start by themselves count as startup items")
        check(HealthChecks.memory(available: 34, pressure: .high).level == .fair && HealthChecks.memory(available: 12, pressure: .normal).level == .good && HealthChecks.memory(available: 12, pressure: .critical).level == .poor, "memory health follows what macOS reports")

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

        print("Updates")
        check(UpdateStore.isNewer("1.1", than: "1.0") && UpdateStore.isNewer("1.10", than: "1.9") && UpdateStore.isNewer("2", than: "1.9.9"), "newer versions are newer, also past 9")
        check(!UpdateStore.isNewer("1.1", than: "1.1.0") && !UpdateStore.isNewer("1.0", than: "1.1"), "the same or an older one isn't")
        func tag(_ t: String) -> String? { UpdateStore.version(in: Data("{\"tag_name\":\"\(t)\"}".utf8)) }
        check(tag("v1.2") == "1.2" && tag("v1.2 click here") == nil && tag("nightly") == nil && UpdateStore.version(in: Data("oops".utf8)) == nil, "only a plain version number is accepted")

        print("Clipboard pictures")
        let pngT = "public.png", tiffT = "public.tiff", str = "public.utf8-plain-text"
        check(ClipImages.wanted(types: [pngT, tiffT], text: nil) == .png && ClipImages.wanted(types: [tiffT], text: nil) == .tiff, "a screenshot is kept, as PNG when there is one")
        check(ClipImages.wanted(types: [pngT, str], text: "Total 42") == nil, "copied cells stay text")
        check(ClipImages.wanted(types: [tiffT, str], text: "https://example.com/cat.png") == .tiff, "a web picture that brings its link is a picture")
        check(ClipImages.wanted(types: [tiffT, "public.file-url"], text: nil) == nil && ClipImages.wanted(types: [str], text: "hi") == nil, "a file's icon and plain text aren't pictures")
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 30, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let one = ClipImages.encode(rep.tiffRepresentation!, isPNG: false)
        check(one?.0.width == 40 && one?.0.height == 30 && one.map { ClipImages.isOurs($0.0.file) && $0.1.starts(with: [0x89, 0x50]) } == true, "a TIFF becomes a PNG with a safe name")
        check(ClipImages.encode(Data("nope".utf8), isPNG: true) == nil && !ClipImages.isOurs("../clipboard.json"), "broken pictures are ignored, and only its own files can be deleted")
        ClipImages.folder = FileManager.default.temporaryDirectory.appendingPathComponent("daybench-test-\(UUID().uuidString)", isDirectory: true)
        if let (info, data) = one {
            let saved = ClipImages.write(data, info)
            let mode = (try? FileManager.default.attributesOfItem(atPath: ClipImages.url(info).path)[.posixPermissions]) as? Int
            check(saved && mode == 0o600 && (try? Data(contentsOf: ClipImages.url(info))) == data, "a picture is saved for you alone and reads back the same")
            let board = NSPasteboard(name: .init("daybench-test-\(UUID().uuidString)"))
            ClipImageProvider.put(data, on: board)
            check(board.data(forType: .png) == data && board.data(forType: .tiff).flatMap(NSBitmapImageRep.init(data:))?.pixelsWide == 40, "and pastes as PNG or TIFF")
            board.releaseGlobally()
            ClipImages.remove([info.file, "../keep.png"])
            check(!FileManager.default.fileExists(atPath: ClipImages.url(info).path), "removing an item deletes its file")
        }
        try? FileManager.default.removeItem(at: ClipImages.folder)
        func pic(_ mb: Int, pinned: Bool = false) -> ClipItem { ClipItem(text: "", date: Date(), pinned: pinned, image: ClipImage(file: "x", width: 1, height: 1, bytes: mb * 1_000_000)) }
        let many = (0..<65).map { _ in pic(1) } + [pic(1, pinned: true)]
        check(ClipImages.excess(many) == Set(many[60..<65].map(\.id)), "keeps the newest 60 and every pin")
        let big = (0..<16).map { _ in pic(20) }
        check(ClipImages.excess(big) == Set(big[15...].map(\.id)), "and stays under 300 MB")
        let old = try? JSONDecoder().decode([ClipItem].self, from: Data(#"[{"id":"7C6B2F0E-0F0A-4C2B-9B6E-0A1B2C3D4E5F","text":"hello","date":0,"pinned":true}]"#.utf8))
        check(old?.first?.text == "hello" && old?.first?.image == nil, "history from 1.0 still opens")

        print("Meetings")
        func counts(others: Bool = true, mine: Bool = true, link: Bool = false, own: Bool = true, allDay: Bool = false, declined: Bool = false, canceled: Bool = false, hours: Double = 1) -> Bool {
            MeetingRules.counts(allDay: allDay, canceled: canceled, declined: declined, mine: mine, others: others, callLink: link, ownCalendar: own, seconds: hours * 3600)
        }
        check(counts() && counts(others: false, link: true), "meetings with others count, and so do calls in your own calendar")
        check(!counts(others: false) && !counts(mine: false) && !counts(allDay: true) && !counts(declined: true) && !counts(canceled: true) && !counts(hours: 9), "lunch, other people's meetings, all-day, declined, canceled and very long ones don't")
        check(!counts(mine: false, link: true) && !counts(others: false, link: true, own: false), "nor does a call you aren't part of")
        check(MeetingRules.hasCallLink("https://us02web.zoom.us/j/123") && MeetingRules.hasCallLink("https://meet.google.com/abc-defg-hij") && !MeetingRules.hasCallLink("Room 4"), "call links are recognized")
        let names: Set<String> = ["atlas", "atlas-web", "docs-site", "app"]
        check(MeetingRules.match("Atlas web: planning", names) == "atlas-web" && MeetingRules.match("Atlas sync", names) == "atlas", "the title picks the project, longest name first")
        check(MeetingRules.match("Atlassian intro", names) == nil && MeetingRules.match("App review", names) == nil && MeetingRules.match("", names) == nil, "part of a word or a very short name doesn't")
        check(MeetingRules.key("Weekly  Sync!") == MeetingRules.key("weekly sync") && !MeetingRules.key("Weekly sync").contains("w"), "titles are remembered as fingerprints")
        let nine = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date())!
        func clock(_ min: Double) -> Date { nine.addingTimeInterval(min * 60) }
        let work = [clock(10), clock(20), clock(30)].map(\.timeIntervalSince1970)
        func hours(_ m: [Meeting]) -> Double { TimesheetModel.build(name: "p", path: nil, times: work, tokens: [], commits: [], meetings: m).seconds / 60 }
        check(abs(hours([]) - 25) < 0.01, "20 minutes of work plus 5 to get started")
        check(abs(hours([Meeting(title: "a", start: clock(0), end: clock(60))]) - 60) < 0.01, "work during a meeting counts once")
        check(abs(hours([Meeting(title: "a", start: clock(25), end: clock(55))]) - 50) < 0.01, "a partial overlap counts once")
        check(abs(hours([Meeting(title: "a", start: clock(120), end: clock(150)), Meeting(title: "b", start: clock(130), end: clock(140))]) - 55) < 0.01, "two meetings at the same time count once")
        check(TimesheetModel.cell("=HYPERLINK(1)") == "\"'=HYPERLINK(1)\"" && TimesheetModel.cell("a \"b\"") == "\"a \"\"b\"\"\"", "a title can't become a spreadsheet formula")

        print("Hardening & edge cases")
        // Shell & AppleScript argument safety
        let tricky = "/Applications/Day\"$(id)\" `bench`.app"
        let relArgs = Relauncher.arguments(for: tricky)
        check(relArgs.count == 4 && relArgs[2] == "--" && relArgs[3] == tricky && !relArgs[1].contains(tricky), "relaunch passes bundle path via positional arg, never interpolated")
        let adminCmd = "echo \"a\\b\"\nrm -rf /nope"
        let adminArgs = Shell.adminArgs(for: adminCmd)
        check(adminArgs.last == adminCmd && adminArgs.contains("on run argv") && adminArgs.contains("--"), "admin shell command goes through osascript argv")
        // SQLite URI percent-encoding
        check(SQLite.uri(path: "/Users/a/100%?a#b.db", query: "mode=ro") == "file:/Users/a/100%25%3Fa%23b.db?mode=ro", "SQLite URI encodes %, ? and # in paths")
        // Network rate wraparound / reset safety
        check(PulseModel.netRate(prev: 1000, cur: 3000, dt: 2) == 1000 && PulseModel.netRate(prev: 4_294_967_290, cur: 100, dt: 2) == 0, "network rate clamps counter resets instead of underflowing")
        // Thread-safe ISO 8601 parsing
        check(ISO8601.parse("2026-12-22T10:00:00.123Z") != nil && ISO8601.parse("2026-12-22T10:00:00Z") != nil && ISO8601.parse("not-a-date") == nil, "ISO8601 parses with and without fractional seconds")
        // DST-safe KeepAwake.untilMidnight & TokenStore.peakHour
        let dstBackNoon = at(2026, 10, 25, 0, 30)   // Europe/Brussels clocks go back: 25h day
        check(abs(KeepAwake.untilMidnight(from: dstBackNoon, calendar: cal) - 24.5 * 3600) < 1, "untilMidnight counts 25h on fall-back day")
        let dstFwdNoon = at(2026, 3, 29, 0, 30)     // Europe/Brussels clocks spring forward: 23h day
        check(abs(KeepAwake.untilMidnight(from: dstFwdNoon, calendar: cal) - 22.5 * 3600) < 1, "untilMidnight counts 23h on spring-forward day")
        let lateRec = TokenRecord(id: "dst-1", h: .claudeCode, t: at(2026, 10, 25, 23, 15).timeIntervalSince1970, model: "m", project: nil, input: 1, cacheRead: 0, cacheWrite: 0, output: 500)
        check(TokenStore.peakHour(in: [lateRec], on: at(2026, 10, 25), calendar: cal)?.hour == 23, "peakHour maps 23:15 on a 25-hour DST day to hour 23")
        // Clipboard ignored apps
        check(ClipboardStore.shouldIgnore(app: "com.bitwarden.desktop", excluded: ClipboardStore.defaultExcludedApps)
              && ClipboardStore.shouldIgnore(app: "COM.APPLE.PASSWORDS", excluded: ClipboardStore.defaultExcludedApps)
              && !ClipboardStore.shouldIgnore(app: "com.apple.Safari", excluded: ClipboardStore.defaultExcludedApps), "clipboard ignores excluded apps case-insensitively")
        // SQLiteCache hit/miss behavior
        let cacheProbe = SQLiteCache()
        let cacheRange = DateInterval(start: at(2026, 12, 1), end: at(2026, 12, 8))
        let s1 = SQLiteCache.Stamp(size: 100, modified: at(2026, 12, 7), walSize: 20, walModified: at(2026, 12, 7, 12))
        let s2 = SQLiteCache.Stamp(size: 100, modified: at(2026, 12, 7), walSize: 40, walModified: at(2026, 12, 7, 13))
        cacheProbe.set("/tmp/k.db", stamp: s1, range: cacheRange, batch: UsageBatch(), status: .ready(5))
        check(cacheProbe.get("/tmp/k.db", stamp: s1, covering: DateInterval(start: at(2026, 12, 2), end: at(2026, 12, 7))) != nil, "SQLiteCache hits for unchanged file covering range")
        check(cacheProbe.get("/tmp/k.db", stamp: s2, covering: cacheRange) == nil, "SQLiteCache misses when WAL grows")
        check(cacheProbe.get("/tmp/k.db", stamp: s1, covering: DateInterval(start: at(2026, 11, 20), end: at(2026, 12, 8))) == nil, "SQLiteCache misses when requested range expands")
        // Soundscape atomic track round-trip without CaseIterable allocation
        let synth = Synth()
        check(Soundscape.allCases.allSatisfy { s in synth.target = s; return synth.target == s }, "every soundscape round-trips cleanly through Synth")

        print("Next meeting, window match, legibility, units, links & dev junk")
        // Call URL extraction & next-meeting selection
        check(MeetingRules.callURL(in: [nil, "Join here: https://meet.google.com/abc-defg-hij).", "notes"])?.absoluteString == "https://meet.google.com/abc-defg-hij", "extracts Meet link and trims punctuation")
        check(MeetingRules.callURL(in: ["https://us02web.zoom.us/j/987654321?pwd=xyz"])?.host == "us02web.zoom.us", "extracts Zoom link with query")
        check(MeetingRules.callURL(in: ["Room 4", "https://example.com/docs", "javascript:zoom.us/j/1"]) == nil, "ignores non-call links and non-http schemes")
        check(MeetingRules.callURL(in: ["https://evil.example/meet.google.com/abc", "https://evil.example/?u=https://zoom.us/j/123"]) == nil
              && !MeetingRules.hasCallLink("https://evil.example/meet.google.com/abc"),
              "rejects spoofed call links where a provider domain only appears in the path or query")
        let dupA = Meeting(title: "Sync", start: now, end: now.addingTimeInterval(1800), joinURL: nil)
        let dupB = Meeting(title: "Sync", start: now, end: now.addingTimeInterval(1800), joinURL: URL(string: "https://meet.google.com/xyz-abcd-efg"))
        let deduped = MeetingRules.deduplicate([dupA, dupB])
        check(deduped.count == 1 && deduped.first?.joinURL == dupB.joinURL, "deduplicates meetings across two calendars and keeps the copy with a call link")
        let mPast = Meeting(title: "Ending", start: now.addingTimeInterval(-3540), end: now.addingTimeInterval(60))
        let mLive = Meeting(title: "Standup", start: now.addingTimeInterval(-600), end: now.addingTimeInterval(1200), joinURL: URL(string: "https://meet.google.com/a-b-c"))
        let mSoon = Meeting(title: "Review", start: now.addingTimeInterval(900), end: now.addingTimeInterval(2700))
        let mLongNoLink = Meeting(title: "Workshop", start: now.addingTimeInterval(-1800), end: now.addingTimeInterval(7200), joinURL: nil)
        let mCallInTwo = Meeting(title: "Quick Call", start: now.addingTimeInterval(120), end: now.addingTimeInterval(1920), joinURL: URL(string: "https://us02web.zoom.us/j/555"))
        let mFar = Meeting(title: "Tomorrow", start: now.addingTimeInterval(18 * 3600), end: now.addingTimeInterval(19 * 3600))
        check(MeetingRules.next(in: [mSoon, mLive], now: now)?.title == "Standup", "in-progress meeting with >2m left wins")
        check(MeetingRules.next(in: [mLongNoLink, mCallInTwo], now: now)?.title == "Quick Call", "a long linkless event doesn't hide an upcoming call starting soon")
        check(MeetingRules.next(in: [mPast, mSoon], now: now)?.title == "Review", "ending-soon meeting yields to upcoming one")
        check(MeetingRules.next(in: [mFar], now: now) == nil, "meetings over 12h away aren't shown as next")
        check(MeetingRules.countdown(for: mLive, now: now).hasPrefix("Now") && MeetingRules.countdown(for: mSoon, now: now).hasPrefix("In "), "countdown labels live and upcoming meetings")

        // Exact terminal window matching
        check(AgentWatch.matchScore(title: "Daybench — zsh", document: "file:///Users/me/workspace/Daybench", project: "Daybench", cwd: "/Users/me/workspace/Daybench", harness: .claudeCode, home: "/Users/me") == 100, "exact cwd in document scores 100")
        check(AgentWatch.matchScore(title: "~/workspace/Daybench — claude", document: nil, project: "Daybench", cwd: "/Users/me/workspace/Daybench", harness: .claudeCode, home: "/Users/me") == 115, "tilde path plus harness hint scores highest")
        func homeScore(_ title: String, _ doc: String? = nil) -> Int { AgentWatch.matchScore(title: title, document: doc, project: "No project folder", cwd: "/Users/me", home: "/Users/me") }
        check(homeScore("~/other — zsh") == 0 && homeScore("zsh", "file:///Users/me/other") == 0 && homeScore("/Users/me/other") == 0
              && homeScore("~ — zsh") == 100 && homeScore("zsh", "file:///Users/me/") == 100, "a chat started in the home folder doesn't match windows in other folders")
        let whole = AgentWatch.matchScore(title: "atlas-web — zsh", document: nil, project: "atlas-web", cwd: nil)
        check(whole == 70
              && AgentWatch.matchScore(title: "my-atlas-web-backup", document: nil, project: "atlas-web", cwd: nil) == 0
              && AgentWatch.matchScore(title: "api-docs — zsh", document: nil, project: "api", cwd: "/Users/me/code/api", home: "/Users/me") == 0
              && AgentWatch.matchScore(title: "~/code/api-docs — claude", document: nil, project: "api", cwd: "/Users/me/code/api", home: "/Users/me") == 0
              && AgentWatch.matchScore(title: "other-repo — zsh", document: nil, project: "atlas-web", cwd: nil) == 0,
              "exact project/path tokens match and never collide with sibling names like api-docs")

        // Legibility helpers
        check(!Surface.effectiveGlass(preference: true, reduceTransparency: true) && Surface.effectiveGlass(preference: true, reduceTransparency: false) && !Surface.effectiveGlass(preference: false, reduceTransparency: false), "Reduce Transparency overrides Liquid Glass")
        check(Ink.opacity(0.5, highContrast: true) > Ink.opacity(0.5, highContrast: false) && Ink.opacity(0.08, highContrast: true) > 0.08, "Increase Contrast lifts captions and borders")

        // Clipboard filters
        let cText = ClipItem(text: "hello", date: now, pinned: false)
        let cLink = ClipItem(text: "https://daybench.app", date: now, pinned: true)
        let cImg = ClipItem(text: "", date: now, pinned: false, image: ClipImage(file: "a.png", width: 10, height: 10, bytes: 100))
        check(ClipFilter.images.matches(cImg) && !ClipFilter.images.matches(cText) && ClipFilter.links.matches(cLink) && !ClipFilter.links.matches(cText) && ClipFilter.pinned.matches(cLink) && !ClipFilter.pinned.matches(cImg) && ClipFilter.text.matches(cText) && !ClipFilter.text.matches(cImg), "clipboard filter chips match each kind")

        // Unit conversion
        let us = Locale(identifier: "en_US")
        check(UnitConvert.evaluate("32 f to c", locale: us)?.display == "0 °C" && UnitConvert.evaluate("100 c in f", locale: us)?.display == "212 °F", "temperature converts C and F")
        check(UnitConvert.evaluate("120 lb to kg", locale: us)?.display == "54.43 kg" && UnitConvert.evaluate("10 km to mi", locale: us)?.display == "6.21 mi", "weight and length convert accurately")
        let de = Locale(identifier: "de_DE")
        check(UnitConvert.evaluate("0,125 kg to g", locale: us)?.display == "125 g" && UnitConvert.evaluate("0,125 kg to g", locale: de)?.display == "125 g"
              && UnitConvert.evaluate("1,250 kg to g", locale: de)?.display == "1.250 g" && UnitConvert.evaluate("1,250 kg to g", locale: us)?.display == "1,250,000 g"
              && UnitConvert.evaluate("1,000,000 b to mb", locale: de)?.display == "1 MB", "a comma is a decimal point or a thousands separator depending on where you live")
        check(UnitConvert.evaluate("1,000 lb to kg", locale: us)?.display == "453.59 kg"
              && UnitConvert.evaluate("12,5 kg to g", locale: us)?.display == "12,500 g",
              "distinguishes thousands commas from European decimal commas")
        check(UnitConvert.evaluate("2 pints to ml", locale: us)?.display == "946.35 ml"
              && UnitConvert.evaluate("2 pt to ml", locale: us)?.display == "946.35 ml"
              && UnitConvert.evaluate("12 pt to px", locale: us)?.display == "16 px",
              "handles pints and disambiguates pt between volume and CSS points")
        check(UnitConvert.evaluate("24 px to rem", locale: us)?.display == "1.5 rem" && UnitConvert.evaluate("500 mb to gb", locale: us)?.display == "0.5 GB", "CSS and data units convert accurately")
        check(UnitConvert.evaluate("10 kg to km", locale: us) == nil && UnitConvert.evaluate("hello to world", locale: us) == nil, "mismatched or non-unit queries return nil")

        // Link cleaner
        let dirty = LinkCleaner.clean("https://example.com/post?id=42&utm_source=twitter&utm_medium=social&fbclid=abc")
        check(dirty?.url == "https://example.com/post?id=42" && dirty?.removed == 3, "strips tracking params while keeping real ones")
        let encodedPlus = LinkCleaner.clean("https://example.com/search?q=a%2Bb&utm_source=x")
        check(encodedPlus?.url == "https://example.com/search?q=a%2Bb" && encodedPlus?.removed == 1, "preserves percent-encoded characters like %2B when stripping trackers")
        let allTrackers = LinkCleaner.clean("https://x.com/user/status/123?s=20&t=xyz")
        check(allTrackers?.url == "https://x.com/user/status/123" && allTrackers?.removed == 2, "strips X tracking params and drops empty ?")
        let alreadyClean = LinkCleaner.clean("https://youtube.com/watch?v=dQw4w9WgXcQ&t=30")
        check(alreadyClean?.url == "https://youtube.com/watch?v=dQw4w9WgXcQ&t=30" && alreadyClean?.removed == 0, "keeps meaningful YouTube params untouched")
        check(LinkCleaner.clean("not a url") == nil, "non-URLs return nil")

        // Developer junk scanner
        let devRoot = FileManager.default.temporaryDirectory.appendingPathComponent("daybench-devjunk-\(UUID().uuidString)")
        let oldNode = devRoot.appendingPathComponent("old-web")
        let freshNode = devRoot.appendingPathComponent("active-web")
        let oldRust = devRoot.appendingPathComponent("old-rust")
        let fakeTarget = devRoot.appendingPathComponent("not-rust")
        let oldPy = devRoot.appendingPathComponent("old-py")
        for u in [oldNode.appendingPathComponent("node_modules"), freshNode.appendingPathComponent("node_modules"), freshNode.appendingPathComponent("src"),
                  oldRust.appendingPathComponent("target"), fakeTarget.appendingPathComponent("target"), oldPy.appendingPathComponent(".venv")] {
            try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        }
        try? Data("{}".utf8).write(to: oldNode.appendingPathComponent("package.json"))
        try? Data("{}".utf8).write(to: freshNode.appendingPathComponent("package.json"))
        try? Data("console.log(1)".utf8).write(to: freshNode.appendingPathComponent("src/index.ts"))
        try? Data("[package]".utf8).write(to: oldRust.appendingPathComponent("Cargo.toml"))
        try? Data("[project]".utf8).write(to: oldPy.appendingPathComponent("pyproject.toml"))
        // Age old projects back 60 days (and age freshNode's node_modules too, keeping src/index.ts fresh).
        let sixtyDaysAgo = now.addingTimeInterval(-60 * 86_400)
        for u in [oldNode, oldNode.appendingPathComponent("package.json"), oldNode.appendingPathComponent("node_modules"),
                  oldRust, oldRust.appendingPathComponent("Cargo.toml"), oldRust.appendingPathComponent("target"),
                  oldPy, oldPy.appendingPathComponent("pyproject.toml"), oldPy.appendingPathComponent(".venv"),
                  fakeTarget, fakeTarget.appendingPathComponent("target"),
                  freshNode.appendingPathComponent("node_modules")] {
            try? FileManager.default.setAttributes([.modificationDate: sixtyDaysAgo], ofItemAtPath: u.path)
        }
        check(DevJunk.classify(oldNode.appendingPathComponent("node_modules")) == .node
              && DevJunk.classify(oldRust.appendingPathComponent("target")) == .rust
              && DevJunk.classify(oldPy.appendingPathComponent(".venv")) == .python
              && DevJunk.classify(fakeTarget.appendingPathComponent("target")) == nil, "classifies only verified Node, Rust and Python project folders")
        let junk = await DevJunk.scan(roots: [devRoot], staleDays: 30, minBytes: 1, now: now, measure: { _ in 20_000_000 })
        check(Set(junk.map(\.project)) == ["old-web", "old-rust", "old-py"], "offers untouched projects and skips active ones and plain target folders")
        // An edit a long way down counts, and a project too big to check in full is never offered.
        let deepApp = devRoot.appendingPathComponent("deep-app"), deepDir = deepApp.appendingPathComponent("src/a/b/c/d/e/f/g")
        try? FileManager.default.createDirectory(at: deepDir, withIntermediateDirectories: true)
        for f in ["src/1.ts", "src/2.ts", "src/3.ts"] { try? Data("x".utf8).write(to: deepApp.appendingPathComponent(f)) }
        if let e = FileManager.default.enumerator(at: deepApp, includingPropertiesForKeys: nil) {
            for u in e.allObjects.compactMap({ $0 as? URL }) + [deepApp] { try? FileManager.default.setAttributes([.modificationDate: sixtyDaysAgo], ofItemAtPath: u.path) }
        }
        let monthAgo = now.addingTimeInterval(-30 * 86_400)
        check(DevJunk.lastTouched(project: deepApp, ignoring: "node_modules", cutoff: monthAgo, limit: 5) == nil
              && DevJunk.lastTouched(project: deepApp, ignoring: "node_modules", cutoff: monthAgo).map { $0 <= monthAgo } == true, "a project with too many files to check has no date")
        try? Data("new".utf8).write(to: deepDir.appendingPathComponent("page.ts"))
        try? FileManager.default.setAttributes([.modificationDate: sixtyDaysAgo], ofItemAtPath: deepDir.path)
        check(DevJunk.lastTouched(project: deepApp, ignoring: "node_modules", cutoff: monthAgo).map { $0 > monthAgo } == true, "an edit eight folders down counts as recent work")
        // Monorepo: root `.git` commit OR deep nested file edit keeps a nested app out of stale junk.
        let mono = devRoot.appendingPathComponent("mono")
        let monoApp = mono.appendingPathComponent("apps/web")
        let monoDeep = monoApp.appendingPathComponent("src/features/auth")
        for u in [mono.appendingPathComponent(".git/logs"), monoApp.appendingPathComponent("node_modules"), monoDeep] {
            try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        }
        try? Data("{}".utf8).write(to: monoApp.appendingPathComponent("package.json"))
        try? Data("export const x = 1".utf8).write(to: monoDeep.appendingPathComponent("login.ts"))
        try? Data("ref".utf8).write(to: mono.appendingPathComponent(".git/logs/HEAD"))
        for u in [mono, mono.appendingPathComponent("apps"), monoApp, monoApp.appendingPathComponent("package.json"),
                  monoApp.appendingPathComponent("node_modules"), monoApp.appendingPathComponent("src"),
                  monoApp.appendingPathComponent("src/features"), monoDeep, monoDeep.appendingPathComponent("login.ts")] {
            try? FileManager.default.setAttributes([.modificationDate: sixtyDaysAgo], ofItemAtPath: u.path)
        }
        // Only root `.git/logs/HEAD` is fresh -> monorepo app must not be listed.
        let monoJunk = await DevJunk.scan(roots: [mono], staleDays: 30, minBytes: 1, now: now, measure: { _ in 20_000_000 })
        check(monoJunk.isEmpty, "recent commit in enclosing monorepo .git keeps nested app out of stale list")
        // Age .git too, then edit deep nested source file -> must still not be listed.
        try? FileManager.default.setAttributes([.modificationDate: sixtyDaysAgo], ofItemAtPath: mono.appendingPathComponent(".git/logs/HEAD").path)
        try? FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: monoDeep.appendingPathComponent("login.ts").path)
        let monoDeepJunk = await DevJunk.scan(roots: [mono], staleDays: 30, minBytes: 1, now: now, measure: { _ in 20_000_000 })
        check(monoDeepJunk.isEmpty, "recent edit in deep nested source file keeps app out of stale list")
        try? FileManager.default.removeItem(at: devRoot)

        // Toolbox start, Active Now, custom Tidy rules, Settings backup, Screenshots blur & Shortcuts
        print("Toolbox start, Active Now, Tidy rules, backup, blur & Shortcuts")
        check(UsageStore.initialMode(setupDone: false, hasFullDiskAccess: false, savedSource: nil, demo: false) == .toolbox
              && UsageStore.initialMode(setupDone: true, hasFullDiskAccess: false, savedSource: nil, demo: false) == .toolbox
              && UsageStore.initialMode(setupDone: true, hasFullDiskAccess: true, savedSource: nil, demo: false) == .day
              && UsageStore.initialMode(setupDone: true, hasFullDiskAccess: false, savedSource: .live, demo: false) == .day
              && UsageStore.initialMode(setupDone: false, hasFullDiskAccess: false, savedSource: nil, demo: true) == .day,
              "new users and users without Full Disk Access start in Toolbox; FDA, Live default and demo start in Today")

        check(ActiveNow.entries(awakeOn: false, awakeRemaining: nil, focusRemaining: nil, musicTrack: nil, workingAgents: 0, pinnedShots: 0, quietOnCall: false).isEmpty,
              "Active Now strip stays hidden when nothing is running")
        let activeItems = ActiveNow.entries(awakeOn: true, awakeRemaining: 120, focusRemaining: 900, musicTrack: "Soft Rain", workingAgents: 2, pinnedShots: 1, quietOnCall: true)
        check(activeItems.count == 6
              && activeItems.contains(where: { $0.kind == .keepAwake && $0.label.contains("2:00") && $0.stopHelp != nil })
              && activeItems.contains(where: { $0.kind == .agents && $0.label == "2 agents working" && $0.stopHelp == nil })
              && activeItems.contains(where: { $0.kind == .pinnedShots && $0.label == "1 pinned shot" && $0.stopHelp != nil }),
              "Active Now lists every live activity with accurate labels")

        let invRule = Tidy.Rule(name: "Invoices", nameContains: "invoice, receipt", extensions: ["pdf"], destination: "Invoices")
        let offRule = Tidy.Rule(name: "Disabled", enabled: false, nameContains: "invoice", extensions: [], destination: "Nope")
        let emptyRule = Tidy.Rule(name: "Empty", nameContains: "", extensions: [], destination: "Empty")
        check(invRule.matches(fileName: "Acme_Invoice_2026.pdf", ext: "pdf")
              && invRule.matches(fileName: "coffee-receipt.PDF", ext: "PDF")
              && !invRule.matches(fileName: "Acme_Invoice_2026.png", ext: "png")
              && !invRule.matches(fileName: "notes.pdf", ext: "pdf")
              && !offRule.matches(fileName: "invoice.pdf", ext: "pdf")
              && !emptyRule.isValid,
              "custom Tidy rules match combined name and extension criteria and ignore disabled or incomplete rules")
        let customRoot = FileManager.default.temporaryDirectory.appendingPathComponent("daybench-tidy-rules-\(UUID().uuidString)")
        let extDest = FileManager.default.temporaryDirectory.appendingPathComponent("daybench-tidy-dest-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: customRoot, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: extDest, withIntermediateDirectories: true)   // pre-existing empty destination folder
        try? Data("pdf".utf8).write(to: customRoot.appendingPathComponent("acme-invoice.pdf"))
        try? Data("png".utf8).write(to: customRoot.appendingPathComponent("photo.png"))
        let absRule = Tidy.Rule(name: "Invoices", nameContains: "invoice", extensions: ["pdf"], destination: extDest.path)
        let customFound = Tidy.scan(customRoot, olderThan: 0, rules: [absRule])
        check(customFound.count == 2
              && customFound.first(where: { $0.url.lastPathComponent == "acme-invoice.pdf" })?.ruleID == absRule.id
              && customFound.first(where: { $0.url.lastPathComponent == "photo.png" })?.ruleID == nil,
              "Tidy scan assigns matching files to custom rules and leaves others to built-in kinds")
        let customMoves = Tidy.move(customFound, in: customRoot, rules: [absRule])
        check(FileManager.default.fileExists(atPath: extDest.appendingPathComponent("acme-invoice.pdf").path)
              && FileManager.default.fileExists(atPath: customRoot.appendingPathComponent("Images/photo.png").path),
              "Tidy move routes custom-rule files to their destination and falls back to kind folders")
        check(Tidy.undo(customMoves).isEmpty
              && FileManager.default.fileExists(atPath: customRoot.appendingPathComponent("acme-invoice.pdf").path)
              && FileManager.default.fileExists(atPath: customRoot.appendingPathComponent("photo.png").path)
              && FileManager.default.fileExists(atPath: extDest.path)
              && !FileManager.default.fileExists(atPath: customRoot.appendingPathComponent("Images").path),
              "Tidy undo restores files, removes folders Tidy created, and keeps pre-existing empty destination folders")
        try? FileManager.default.removeItem(at: customRoot)
        try? FileManager.default.removeItem(at: extDest)

        let snap = SettingsSnapshot(
            themeID: "midnight",
            glassSurfaces: false,
            menuShowsTime: false,
            defaultSource: "screenTime",
            nudgeStyle: "both",
            quietDuringCalls: true,
            pinnedTools: ["cleaner", "screenshots"],
            tidyRules: [invRule],
            clockZones: ["Europe/London", "Asia/Tokyo"],
            clipboardEnabled: true,
            clipboardClearOnLock: true,
            clipboardExcludedApps: ["com.1password.1password"]
        )
        let encodedSnap = try? SettingsBackup.encode(snap)
        let decodedSnap = encodedSnap.flatMap { try? SettingsBackup.decode($0) }
        check(decodedSnap?.themeID == "midnight"
              && decodedSnap?.glassSurfaces == false
              && decodedSnap?.tidyRules == [invRule]
              && decodedSnap?.pinnedTools == ["cleaner", "screenshots"]
              && decodedSnap?.clipboardClearOnLock == true,
              "settings snapshot round-trips through JSON cleanly")
        var futureSnap = snap; futureSnap.schemaVersion = 99
        let futureData = try? SettingsBackup.encode(futureSnap)
        check(futureData.flatMap({ try? SettingsBackup.decode($0) }) == nil
              && (try? SettingsBackup.decode(Data("not json".utf8))) == nil,
              "settings import rejects corrupt files and unknown future schema versions")

        // Screenshot blur / pixelate redaction: simulate crisp 2px high-contrast text strokes in a small 80x40 crop.
        let w = 80, h = 40
        var pixels = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                let i = (y * w + x) * 4
                let dark = (x / 2) % 2 == 0
                let v: UInt8 = dark ? 0 : 255
                pixels[i] = v; pixels[i + 1] = v; pixels[i + 2] = v; pixels[i + 3] = 255
            }
        }
        let cgColorSpace = CGColorSpaceCreateDeviceRGB()
        let testCG = pixels.withUnsafeMutableBytes { buf -> CGImage? in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: cgColorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            return ctx.makeImage()
        }
        func pixelLum(_ img: CGImage, x: Int, y: Int) -> Int {
            var px = [UInt8](repeating: 0, count: 4)
            px.withUnsafeMutableBytes { buf in
                if let ctx = CGContext(data: buf.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                       space: cgColorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                    ctx.draw(img, in: CGRect(x: -x, y: -(img.height - 1 - y), width: img.width, height: img.height))
                }
            }
            return Int(px[0])
        }
        if let src = testCG {
            let centerRegion = BlurRegion(rect: CGRect(x: 0.25, y: 0.2, width: 0.5, height: 0.6))
            let blurred = ScreenshotBlur.render(src, regions: [centerRegion], style: .blur, strength: 0.2)
            let pixelated = ScreenshotBlur.render(src, regions: [centerRegion], style: .pixelate, strength: 0.2)
            // Inside the region (x=36 vs x=38, originally 0 vs 255), both blur and pixelate must collapse stripe contrast.
            let bDiff = blurred.map { abs(pixelLum($0, x: 36, y: 20) - pixelLum($0, x: 38, y: 20)) } ?? 255
            let pDiff = pixelated.map { abs(pixelLum($0, x: 36, y: 20) - pixelLum($0, x: 38, y: 20)) } ?? 255
            // Outside the region (x=0 vs x=2), original crisp 0/255 contrast must stay untouched.
            let outDark = blurred.map { pixelLum($0, x: 0, y: 2) }
            let outLight = blurred.map { pixelLum($0, x: 2, y: 2) }
            let png = blurred.flatMap { ScreenshotBlur.pngData(of: $0) }
            check(blurred != nil && pixelated != nil
                  && bDiff < 25 && pDiff < 25
                  && outDark == 0 && outLight == 255
                  && (png?.count ?? 0) > 50,
                  "screenshot blur and pixelate wipe out high-contrast strokes even at lowest strength, leave outside pixels untouched, and encode PNG")
        } else {
            check(false, "failed to create test CGImage for screenshot blur")
        }

        // Shortcuts / AppIntents helpers
        check(GetScreenTimeIntent.formatSummary(total: 0, deep: 0, focusScore: 0).contains("No screen time")
              && GetScreenTimeIntent.formatSummary(total: 7200, deep: 3600, focusScore: 82.4).contains("focus score 82"),
              "Shortcuts Screen Time intent formats empty and active day summaries")
        check(SoundscapeChoice.allCases.count == Soundscape.allCases.count, "every ambient track is exposed to Apple Shortcuts")

        // Look
        check(Set(Theme.all.map(\.id)).count == Theme.all.count
              && Theme.all.allSatisfy { t in Category.allCases.allSatisfy { t.palette[$0] != nil } }, "every theme has its own id and a color for every category")
        check(UsageStore.Mode.allCases.filter { !$0.quietBackground } == [.day, .week], "only Today and Week show the full sky")
        check(Theme.resolve(Theme.automatic, systemDark: true).id == "dark" && Theme.resolve(Theme.automatic, systemDark: false).id == "light"
              && Theme.resolve("crimson", systemDark: false).id == "crimson", "Automatic follows the Mac, and a picked theme doesn't")
        check(Theme.choice(nil) == nil && Theme.choice("crimson") == "crimson" && Theme.choice("midnight") == nil
              && Theme.choice("daylight") == "light" && ["graphite", "aurora", "nebula"].allSatisfy { Theme.choice($0) == "dark" },
              "a saved theme that was removed becomes the plain look nearest to it")
        check(Theme.all.allSatisfy { Look.contrast(Look.rgb(.white), Look.rgb($0.accentFill)) >= 4.5 }, "white text on main buttons is easy to read in every theme")
        check([Theme.light, .dark].allSatisfy { t in
            let card = Look.rgb(t.cardFill)
            return Look.contrast(Look.rgb(t.ink), card) >= 12 && Look.contrast(Look.rgb(t.accent), card) >= 4.5
                && Category.allCases.filter { $0 != .other }.allSatisfy { Look.contrast(Look.rgb(t.color($0)), card) >= 3 }
        }, "text, links and category colors stand out from the cards in the plain look")
        let named = Category.allCases.filter { $0 != .system && $0 != .other }
        check([Theme.light, .dark].allSatisfy { t in Look.closest(named.map { t.color($0) }) >= 7 },
              "people with any kind of color vision can tell the category colors apart")

        // Wellness redesign helpers
        print("Wellness")
        check(WellnessSettings().stretchInterval == 45
              && WellnessSettings.intervalChoices(base: [30, 45, 60, 90], current: 45) == [30, 45, 60, 90]
              && WellnessSettings.intervalChoices(base: [30, 45, 60, 90], current: 50) == [30, 45, 50, 60, 90],
              "stretch interval defaults to 45m and preserves legacy saved intervals in sorted order")
        let neckOnly = StretchLibrary.customRoutine(for: [.neck])
        let neckWrists = StretchLibrary.customRoutine(for: [.neck, .wrists])
        check(StretchLibrary.customRoutine(for: []) == nil
              && StretchLibrary.customRoutine(for: [.eyes]) == nil
              && neckOnly?.stretches.count == 2 && neckOnly?.seconds == 55
              && neckWrists?.name == "Neck & Wrists" && neckWrists?.stretches.count == 4 && neckWrists?.seconds == 115,
              "tight-area custom routine picks matching stretches with their real summed duration")
        let bIn = BreathCycle.state(at: 2)
        let bHold = BreathCycle.state(at: 6)
        let bOut = BreathCycle.state(at: 10)
        let bEnd = BreathCycle.state(at: 60)
        check(bIn.phase == .inhale && bIn.scale > 0.6 && bIn.scale < 0.9
              && bHold.phase == .hold && bHold.scale == 1.0
              && bOut.phase == .exhale && bOut.scale > 0.6 && bOut.scale < 0.9
              && bEnd.totalRemaining == 0,
              "4-4-4 calm breathing phases, scale and remaining time stay accurate across the minute")

        print(failures == 0 ? "\nAll passed." : "\n\(failures) failed.")
        exit(failures == 0 ? 0 : 1)
    }
}

/// Color checks: contrast as WCAG counts it, and how far apart colors look (OKLab × 100), also to people who see
/// little red or green (Machado et al., 2009).
enum Look {
    static func rgb(_ c: Color) -> SIMD3<Double> {
        let n = NSColor(c).usingColorSpace(.sRGB)!
        func lin(_ v: CGFloat) -> Double { let v = Double(v); return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return [lin(n.redComponent), lin(n.greenComponent), lin(n.blueComponent)]
    }
    static func dot(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { (a * b).sum() }
    static func contrast(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double {
        let w: SIMD3<Double> = [0.2126, 0.7152, 0.0722], x = dot(a, w), y = dot(b, w)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }
    static func lab(_ c: SIMD3<Double>) -> SIMD3<Double> {
        let l = cbrt(max(0, dot(c, [0.4122214708, 0.5363325363, 0.0514459929])))
        let m = cbrt(max(0, dot(c, [0.2119034982, 0.6806995451, 0.1073969566])))
        let s = cbrt(max(0, dot(c, [0.0883024619, 0.2817188376, 0.6299787005])))
        let v: SIMD3<Double> = [l, m, s]
        return [dot(v, [0.2104542553, 0.7936177850, -0.0040720468]), dot(v, [1.9779984951, -2.4285922050, 0.4505937099]),
                dot(v, [0.0259040371, 0.7827717662, -0.8086757660])]
    }
    static let sight: [[SIMD3<Double>]] = [
        [[1, 0, 0], [0, 1, 0], [0, 0, 1]],
        [[0.367322, 0.860646, -0.227968], [0.280085, 0.672501, 0.047413], [-0.011820, 0.042940, 0.968881]],
        [[0.152286, 1.052583, -0.204868], [0.114503, 0.786281, 0.099216], [-0.003882, -0.048116, 1.051998]],
    ]
    static func closest(_ colors: [Color]) -> Double {
        var least = Double.infinity
        for m in sight {
            let p = colors.map { c in let v = rgb(c); return lab([dot(m[0], v), dot(m[1], v), dot(m[2], v)]) }
            for i in p.indices { for j in p.indices where j > i { let d = p[i] - p[j]; least = min(least, 100 * dot(d, d).squareRoot()) } }
        }
        return least
    }
}
