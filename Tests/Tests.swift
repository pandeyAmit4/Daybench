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
        try? FileManager.default.createDirectory(at: service, withIntermediateDirectories: true)
        try? (["CFBundleIdentifier": "com.Acme.Broker"] as NSDictionary).write(to: service.appendingPathComponent("Info.plist"))
        let nested = LeftoverScanner.nestedBundleIDs([shelf.path])
        check(nested == ["com.acme.broker"] && LeftoverScanner.belongsToInstalled("com.acme.broker", nested), "a service deep inside an app keeps its data")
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
        let offered = await StorageModel.shared.contents(of: cacheFolder, running: ["com.open.app"])
        check(Set(offered.map(\.url.lastPathComponent)) == ["com.acme.app", "pip"] && !offered.contains(where: \.checked), "clearing app caches starts with nothing ticked")
        cacheFolder.mixed = false
        check(await StorageModel.shared.contents(of: cacheFolder, running: []).allSatisfy(\.checked), "a folder that's rebuilt as a whole starts ticked")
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

        print(failures == 0 ? "\nAll passed." : "\n\(failures) failed.")
        exit(failures == 0 ? 0 : 1)
    }
}
