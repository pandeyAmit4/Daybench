import SwiftUI
import AppKit

// MARK: - Storage

struct DiskSpace {
    var total: Int64
    var free: Int64
    var used: Int64 { total - free }

    static func root() -> DiskSpace? {
        let url = URL(fileURLWithPath: "/")
        guard let v = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]),
              let total = v.volumeTotalCapacity, let free = v.volumeAvailableCapacityForImportantUsage else { return nil }
        return DiskSpace(total: Int64(total), free: free)
    }
}

struct StorageFolder: Identifiable {
    var name: String
    var path: String
    var symbol: String
    var hint: String
    /// Folders whose contents apps rebuild by themselves, so clearing them is safe.
    var clearable: Bool
    /// Holds every app's cache side by side, some still in use and some not rebuilt. Nothing in it starts ticked.
    var mixed = false
    var size: Int64? = nil
    var id: String { path }
    var url: URL { URL(fileURLWithPath: (path as NSString).expandingTildeInPath) }
}

@MainActor @Observable
final class StorageModel {
    static let shared = StorageModel()
    var space = DiskSpace.root()
    var folders: [StorageFolder] = [
        .init(name: "Downloads", path: "~/Downloads", symbol: "arrow.down.circle", hint: "Installers and files you've downloaded", clearable: false),
        .init(name: "Desktop", path: "~/Desktop", symbol: "menubar.dock.rectangle", hint: "Files on your desktop", clearable: false),
        .init(name: "Documents", path: "~/Documents", symbol: "doc", hint: "Your documents", clearable: false),
        .init(name: "Movies", path: "~/Movies", symbol: "film", hint: "Videos and screen recordings", clearable: false),
        .init(name: "Pictures", path: "~/Pictures", symbol: "photo", hint: "Includes the Photos library", clearable: false),
        .init(name: "Music", path: "~/Music", symbol: "music.note", hint: "Music and GarageBand files", clearable: false),
        .init(name: "App caches", path: "~/Library/Caches", symbol: "shippingbox", hint: "Apps rebuild most of these", clearable: true, mixed: true),
        .init(name: "Xcode build files", path: "~/Library/Developer/Xcode/DerivedData", symbol: "hammer", hint: "Rebuilt on the next build", clearable: true),
        .init(name: "iOS Simulators", path: "~/Library/Developer/CoreSimulator/Devices", symbol: "iphone", hint: "Manage in Xcode → Devices", clearable: false),
        .init(name: "iPhone & iPad backups", path: "~/Library/Application Support/MobileSync/Backup", symbol: "iphone.gen3", hint: "Old device backups", clearable: false),
        .init(name: "npm cache", path: "~/.npm/_cacache", symbol: "cube.box", hint: "Downloaded again when needed", clearable: true),
        .init(name: "Trash", path: "~/.Trash", symbol: "trash", hint: "Still uses space until emptied", clearable: false),
    ]
    var scanning = false
    var bigFiles: [TrashCandidate] = []
    var bigThreshold: Int64 = 500_000_000
    var findingBig = false
    private(set) var bigSearched = false
    var oldDownloads: [TrashCandidate] = []
    /// The size of everything directly inside the folders you can clear, by folder and name. Clear… opens with these,
    /// because adding up a large cache again can take many seconds.
    @ObservationIgnored private var inside: [String: [String: Int64]] = [:]
    @ObservationIgnored private var scannedAt = Date.distantPast

    /// Daybench can stay open for days, so sizes from a while ago are read again when you come back to the page.
    func scanIfStale() {
        if Date().timeIntervalSince(scannedAt) > 600 { scan() }
    }

    func scan() {
        guard !scanning else { return }
        scanning = true
        scannedAt = Date()
        space = DiskSpace.root()
        Task {
            await withTaskGroup(of: (String, Int64, [String: Int64]).self) { group in
                for f in folders where FileManager.default.fileExists(atPath: f.url.path) {
                    let url = f.url, id = f.id, each = f.clearable
                    group.addTask {
                        let r = Self.sizes(await Shell.run("/usr/bin/du", (each ? ["-k", "-d", "1"] : ["-sk"]) + [url.path]).out)
                        return (id, r.total, r.inside)
                    }
                }
                for await (id, size, parts) in group {
                    if let i = folders.firstIndex(where: { $0.id == id }) { folders[i].size = size }
                    inside[id] = parts
                }
            }
            for i in folders.indices where folders[i].size == nil { folders[i].size = 0 }
            scanning = false
            findOldDownloads()
        }
    }

    /// Walks the home folder rather than asking Spotlight, which leaves out hidden folders and kinds of files it doesn't
    /// know, such as AI models. Takes a few seconds.
    func findBig() {
        findingBig = true
        let threshold = bigThreshold
        Task {
            let out = await Shell.run("/usr/bin/find", Self.bigSearch(NSHomeDirectory(), over: threshold)).out
            let list = await Task.detached(priority: .utility) {
                out.split(separator: "\0").compactMap { p -> TrashCandidate? in
                    let u = URL(fileURLWithPath: String(p))
                    // What it takes on this disk: a file that's only in iCloud takes nothing.
                    let size = Int64((try? u.resourceValues(forKeys: [.totalFileAllocatedSizeKey]))?.totalFileAllocatedSize ?? 0)
                    return size >= threshold ? TrashCandidate(url: u, size: size, checked: false) : nil
                }
                .sorted { $0.size > $1.size }
            }.value
            guard threshold == bigThreshold else { return }   // another size was picked meanwhile
            bigFiles = Array(list.prefix(60))
            findingBig = false
            bigSearched = true
        }
    }

    /// Folders that look like one item in Finder. Taking a file out of one breaks it.
    nonisolated static let packages = ["app", "bundle", "framework", "photoslibrary", "photolibrary", "migratedphotolibrary", "aplibrary", "musiclibrary", "tvlibrary",
                                       "fcpbundle", "imovielibrary", "theater", "logicx", "band", "sparsebundle", "backupbundle", "utm", "pvm", "vmwarevm", "vbox"]

    nonisolated static func bigSearch(_ home: String, over size: Int64) -> [String] {
        let skipped = ["-path", home + "/Library", "-o", "-name", ".?*", "-o", "-name", "node_modules"] + packages.flatMap { ["-o", "-iname", "*." + $0] }
        return ["-x", home, "-mindepth", "1", "-type", "d", "("] + skipped + [")", "-prune", "-o", "-type", "f", "-size", "+\(size)c", "-print0"]
    }

    private(set) var hidden: [HiddenFolder] = []
    private(set) var findingHidden = false
    private(set) var hiddenSearched = false

    /// Adds up the hidden folders in your home folder, a few at a time. Some hold a great many small files, so this can take a minute.
    func findHidden() {
        guard !findingHidden else { return }
        findingHidden = true
        hidden = []
        Task {
            var waiting = await Task.detached { HiddenFolder.candidates(URL(fileURLWithPath: NSHomeDirectory())) }.value[...]
            await withTaskGroup(of: (HiddenFolder, Int64).self) { group in
                func next() {
                    guard let f = waiting.popFirst() else { return }
                    group.addTask(priority: .utility) {
                        let out = await Shell.run("/usr/bin/du", ["-skx", f.url.path]).out
                        return (f, (Int64(out.split(separator: "\t").first.map(String.init) ?? "") ?? 0) * 1024)
                    }
                }
                for _ in 0..<3 { next() }
                for await (f, size) in group {
                    if size >= 250_000_000 {
                        var f = f
                        f.size = size
                        hidden.append(f)
                        hidden.sort { $0.size > $1.size }
                    }
                    next()
                }
            }
            findingHidden = false
            hiddenSearched = true
        }
    }

    func findOldDownloads() {
        let dir = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads")
        let keys: [URLResourceKey] = [.contentAccessDateKey, .creationDateKey, .contentModificationDateKey, .totalFileAllocatedSizeKey, .isDirectoryKey]
        let cutoff = Date().addingTimeInterval(-90 * 86_400)
        Task {
            let list: [TrashCandidate] = await withCheckedContinuation { c in
                DispatchQueue.global(qos: .utility).async {
                    let items = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
                    var r: [TrashCandidate] = []
                    for u in items {
                        guard let v = try? u.resourceValues(forKeys: Set(keys)) else { continue }
                        // macOS skips most updates of the access date, so also ask when it was last opened from Finder or an app.
                        let opened = MDItemCreateWithURL(nil, u as CFURL).flatMap { MDItemCopyAttribute($0, kMDItemLastUsedDate) as? Date }
                        let last = [v.contentAccessDate, v.creationDate, v.contentModificationDate, opened].compactMap { $0 }.max() ?? .distantPast
                        guard last < cutoff else { continue }
                        let size = v.isDirectory == true ? FileSize.of(u) : Int64(v.totalFileAllocatedSize ?? 0)
                        r.append(TrashCandidate(url: u, size: size, note: "Last used \(last.formatted(date: .abbreviated, time: .omitted))", checked: false))
                    }
                    c.resume(returning: r.sorted { $0.size > $1.size })
                }
            }
            oldDownloads = list
        }
    }

    /// What `du` found: one line per folder inside, then the folder itself.
    nonisolated static func sizes(_ du: String) -> (total: Int64, inside: [String: Int64]) {
        var all = du.split(separator: "\n").compactMap { line -> (String, Int64)? in
            let parts = line.split(separator: "\t", maxSplits: 1)
            guard parts.count == 2, let kb = Int64(parts[0].trimmingCharacters(in: .whitespaces)) else { return nil }
            return ((String(parts[1]) as NSString).lastPathComponent, kb * 1024)
        }
        let total = all.popLast()?.1 ?? 0
        return (total, Dictionary(all, uniquingKeysWith: +))
    }

    /// What can be cleared from a folder, largest first, without measuring anything big.
    /// Folders that weren't there at the last scan come last and are in `unmeasured`.
    func contents(of folder: StorageFolder, running: [String]? = nil) -> (items: [TrashCandidate], unmeasured: Set<URL>) {
        let keys: [URLResourceKey] = [.isDirectoryKey, .totalFileAllocatedSizeKey]
        let found = (try? FileManager.default.contentsOfDirectory(at: folder.url, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
        let running = running ?? NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
        let known = inside[folder.id] ?? [:]
        var items: [TrashCandidate] = [], unmeasured: Set<URL> = []
        for u in found where !folder.mixed || Self.offersCache(u.lastPathComponent, running: running) {
            let v = try? u.resourceValues(forKeys: Set(keys))
            let size = v?.isDirectory == true ? known[u.lastPathComponent] : Int64(v?.totalFileAllocatedSize ?? 0)
            if size == nil { unmeasured.insert(u) }
            items.append(TrashCandidate(url: u, size: size ?? 0, checked: !folder.mixed))
        }
        return (items.sorted { (unmeasured.contains($0.url) ? -1 : $0.size) > (unmeasured.contains($1.url) ? -1 : $1.size) }, unmeasured)
    }

    /// Leaves out macOS's own caches and those of apps that are open.
    nonisolated static func offersCache(_ name: String, running: [String]) -> Bool {
        let n = name.lowercased(), key = LeftoverScanner.productKey(n)
        return !n.hasPrefix("com.apple.") && !(n.contains(".") && running.contains { LeftoverScanner.productKey($0.lowercased()) == key })
    }
}

/// A folder in your home folder that Finder doesn't show.
struct HiddenFolder: Identifiable, Hashable {
    var url: URL
    var size: Int64 = 0
    var note: String
    /// Only downloads that come back by themselves. The rest can hold settings, history or installed tools.
    var removable: Bool
    var unknown = false   // left out of Select All
    var id: URL { url }
    var candidate: TrashCandidate { TrashCandidate(url: url, size: size, note: note) }

    /// Everything in ~/.cache on its own, and each other hidden folder.
    static func candidates(_ home: URL) -> [HiddenFolder] {
        let fm = FileManager.default
        func folders(_ dir: URL) -> [URL] {
            ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey])) ?? []).filter {
                let v = try? $0.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                return v?.isDirectory == true && v?.isSymbolicLink != true
            }
        }
        let known = ["torch": "AI models from PyTorch", "whisper": "Speech models from Whisper", "uv": "Python packages",
                     "pip": "Python packages", "puppeteer": "Browsers for automated tests", "ms-playwright": "Browsers for automated tests"]
        let tools = [".npm": "Downloaded npm packages", ".gradle": "Gradle downloads and settings", ".android": "Android emulators and settings", ".lmstudio": "LM Studio and its AI models",
                     ".ollama": "Ollama's AI models", ".rustup": "Rust versions", ".cargo": "Rust packages and tools", ".nvm": "Node versions", ".bun": "Bun and its packages",
                     ".pub-cache": "Dart and Flutter packages", ".docker": "Docker settings and data", ".vscode": "Visual Studio Code extensions", ".cursor": "Cursor extensions and settings",
                     ".claude": "Claude Code history and settings", ".codex": "Codex history and settings", ".gemini": "Gemini history and settings", ".local": "Tools installed from Terminal"]
        // Hugging Face has a list of its own, model by model.
        let caches = folders(home.appendingPathComponent(".cache")).filter { $0.lastPathComponent != "huggingface" }.map { u -> HiddenFolder in
            if let what = known[u.lastPathComponent] { return HiddenFolder(url: u, note: what + ". Downloaded again when needed", removable: true) }
            // Any script can keep things here, and some took hours or money to make.
            return HiddenFolder(url: u, note: "A cache Daybench doesn't know. Look inside before you remove it", removable: true, unknown: true)
        }
        let others = folders(home).filter { $0.lastPathComponent.hasPrefix(".") && ![".cache", ".Trash"].contains($0.lastPathComponent) }.map { u in
            let name = u.lastPathComponent, removable = name == ".npm"
            return HiddenFolder(url: u, note: (tools[name] ?? "Belongs to a tool") + (removable ? ". Downloaded again when needed" : ". Clean it up from the tool itself"), removable: removable)
        }
        return caches + others
    }
}

struct StorageView: View {
    @Environment(\.narrowLayout) private var narrow
    @State private var model = StorageModel.shared
    @State private var review: ReviewRequest?

    struct ReviewRequest: Identifiable {
        var id = UUID()
        var title: String
        var detail: String
        var items: [TrashCandidate]
        var unmeasured: Set<URL> = []
    }

    var body: some View {
        let t = Theme.current
        VStack(spacing: 18) {
            if let s = model.space {
                VStack(alignment: .leading, spacing: 14) {
                    FlowRow(spacing: 18) {
                        BigStat(value: Fmt.bytes(s.free), caption: "free", tint: s.free < 20_000_000_000 ? Category.play.color : nil)
                        BigStat(value: Fmt.bytes(s.used), caption: "used of \(Fmt.bytes(s.total))")
                        Button("Open Storage settings") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.settings.Storage")!)
                        }
                        .softButton(compact: true)
                    }
                    StorageBar(space: s, folders: model.folders)
                    Text("“System Data” in Settings is mostly caches, logs, Time Machine snapshots and simulator files. macOS clears much of it by itself when space runs low.")
                        .font(.system(size: 11.5)).foregroundStyle(Ink.o(0.5))
                }
                .glassCard(padding: 22)
            }

            AdaptiveColumns(equalHeight: false) {
                ToolCard("Where the space goes", symbol: "chart.bar.doc.horizontal", accessory: {
                    if model.scanning { ProgressView().controlSize(.small) }
                }) {
                    let maxSize = max(model.folders.compactMap(\.size).max() ?? 1, 1)
                    VStack(spacing: 4) {
                        ForEach(model.folders.sorted { ($0.size ?? -1) > ($1.size ?? -1) }) { f in
                            FolderRow(folder: f, maxSize: maxSize) {
                                let c = model.contents(of: f)
                                review = ReviewRequest(title: "Clear \(f.name)", detail: f.mixed ? "Nothing is ticked yet. Quit an app before you remove its cache. Caches of open apps with a known name, and macOS's own, aren't listed."
                                                            : "\(f.hint). Pick what to move to the Trash.", items: c.items, unmeasured: c.unmeasured)
                            }
                        }
                    }
                }

                VStack(spacing: 18) {
                    ToolCard("Large files", symbol: "doc.badge.ellipsis", accessory: {
                        BigSizePicker()
                    }) {
                        if model.findingBig { ProgressView().frame(maxWidth: .infinity).padding(.vertical, 20) }
                        else if model.bigFiles.isEmpty {
                            Text("No files over \(Fmt.bytes(model.bigThreshold)) in your home folder (app data in Library isn't included). Try a smaller size.").font(.system(size: 12.5)).foregroundStyle(Ink.o(0.55))
                        } else {
                            VStack(spacing: 2) {
                                ForEach(model.bigFiles.prefix(8)) { f in FileLine(item: f) }
                            }
                            Button("Review \(model.bigFiles.count) large files…") {
                                review = ReviewRequest(title: "Large files", detail: "Nothing is selected yet. Tick the files you no longer need.", items: model.bigFiles)
                            }
                            .softButton(compact: true)
                        }
                    }

                    ToolCard("Old downloads", symbol: "clock.arrow.circlepath") {
                        if model.oldDownloads.isEmpty {
                            Text("Nothing in Downloads has gone unopened for 90 days.").font(.system(size: 12.5)).foregroundStyle(Ink.o(0.55))
                        } else {
                            let total = model.oldDownloads.reduce(0) { $0 + $1.size }
                            Text("\(model.oldDownloads.count) items you haven't opened in 90 days, \(Fmt.bytes(total)) in all.")
                                .font(.system(size: 12.5)).foregroundStyle(Ink.o(0.65))
                            Button("Review old downloads…") {
                                review = ReviewRequest(title: "Old downloads", detail: "Files in Downloads not opened for 90 days. Nothing is ticked yet. Tick what you no longer need.", items: model.oldDownloads)
                            }
                            .softButton(compact: true)
                        }
                    }
                }
                .frame(width: narrow ? nil : 400)
            }
        }
        .tint(t.accent)
        .onAppear {
            model.scanIfStale()
            if !model.bigSearched, !model.findingBig { model.findBig() }
        }
        .quickLookOnSpace()
        .sheet(item: $review) { r in
            TrashReviewSheet(title: r.title, detail: r.detail, items: r.items, unmeasured: r.unmeasured) { moved, failed in
                Toast.shared.show(failed.isEmpty ? "Moved \(moved) items to the Trash" : "Moved \(moved); \(failed.count) couldn't be moved")
                model.scan(); model.findBig()
            }
        }
    }
}

struct StorageBar: View {
    var space: DiskSpace
    var folders: [StorageFolder]
    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            let known = folders.compactMap(\.size).reduce(0, +)
            let other = max(0, space.used - known)
            let parts: [(Int64, Color)] = [(known, Theme.current.accent), (other, Ink.o(0.35)), (space.free, Ink.o(0.08))]
            HStack(spacing: 2) {
                ForEach(Array(parts.enumerated()), id: \.offset) { _, p in
                    RoundedRectangle(cornerRadius: 4).fill(p.1).frame(width: max(2, w * CGFloat(p.0) / CGFloat(max(space.total, 1)) - 2))
                }
            }
        }
        .frame(height: 16)
        .overlay(alignment: .bottomLeading) {
            HStack(spacing: 14) {
                legend(Theme.current.accent, "Folders below")
                legend(Ink.o(0.35), "Apps, system & other")
                legend(Ink.o(0.12), "Free")
            }
            .offset(y: 22)
        }
        .padding(.bottom, 20)
    }
    private func legend(_ c: Color, _ s: String) -> some View {
        HStack(spacing: 5) { Circle().fill(c).frame(width: 7, height: 7); Text(s).font(.system(size: 10.5)).foregroundStyle(Ink.o(0.5)) }
    }
}

struct FolderRow: View {
    var folder: StorageFolder
    var maxSize: Int64
    var onClear: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: folder.symbol).font(.system(size: 13)).foregroundStyle(Ink.o(0.6)).frame(width: 22)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(folder.name).font(.system(size: 13, weight: .semibold))
                    Text(folder.hint).font(.system(size: 11)).foregroundStyle(Ink.o(0.45)).lineLimit(1)
                    Spacer()
                    Text(folder.size.map(Fmt.bytes) ?? "…").font(.system(size: 12.5, weight: .semibold)).monospacedDigit()
                }
                GeometryReader { g in
                    Capsule().fill(Theme.current.accent.opacity(0.85))
                        .frame(width: max(3, g.size.width * CGFloat(folder.size ?? 0) / CGFloat(maxSize)))
                }
                .frame(height: 5)
            }
            HStack(spacing: 4) {
                Button { NSWorkspace.shared.activateFileViewerSelecting([folder.url]) } label: { Image(systemName: "magnifyingglass") }
                    .help("Show in Finder")
                if folder.clearable && (folder.size ?? 0) > 0 {
                    Button("Clear…", action: onClear).help("Review, then move to the Trash")
                }
            }
            .softButton(compact: true)
            .opacity(hover ? 1 : 0.35)
        }
        .padding(.vertical, 7).padding(.horizontal, 8)
        .background(RoundedRectangle(cornerRadius: 10).fill(Ink.o(hover ? 0.05 : 0)))
        .onHover { hover = $0 }
    }
}

struct FileLine: View {
    var item: TrashCandidate
    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path)).resizable().frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.url.lastPathComponent).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                Text(item.url.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    .font(.system(size: 10.5)).foregroundStyle(Ink.o(0.45)).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            Text(Fmt.bytes(item.size)).font(.system(size: 12, weight: .semibold)).monospacedDigit()
            Button { FilePreview.shared.toggle(item.url) } label: { Image(systemName: "eye") }
                .buttonStyle(.plain).foregroundStyle(Ink.o(0.5)).help("Quick Look (Space)")
            Button { NSWorkspace.shared.activateFileViewerSelecting([item.url]) } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.plain).foregroundStyle(Ink.o(0.5)).help("Show in Finder")
        }
        .padding(.vertical, 4)
        .onHover { inside in if inside { CleanerStore.shared.point(at: item.url) } }
    }
}

// MARK: - Uninstaller

struct InstalledApp: Identifiable, Hashable {
    var url: URL
    var name: String
    var bundleID: String?
    var id: URL { url }
}

@MainActor @Observable
final class UninstallerModel {
    var apps: [InstalledApp] = []
    var query = ""
    var selected: InstalledApp?
    var leftovers: [TrashCandidate] = []
    var appSize: Int64 = 0
    var searching = false
    private(set) var sizes: [URL: Int64] = [:]
    /// What the files each app keeps add up to. Found in the background, so an app can miss from it for a while.
    private(set) var kept: [URL: Int64] = [:]
    private(set) var measuringSizes = false
    private(set) var measuringKept = false
    func total(_ app: InstalledApp) -> Int64 { (sizes[app.url] ?? 0) + (kept[app.url] ?? 0) }
    private(set) var lastOpened: [URL: Date] = [:]
    var sort = Sort.name
    enum Sort: String, CaseIterable { case name = "Name", size = "Size", unused = "Least recently opened" }

    var measuredSizesCount: Int { apps.filter { sizes[$0.url] != nil }.count }
    var measuredKeptCount: Int { apps.filter { kept[$0.url] != nil }.count }
    var isCalculating: Bool { measuringSizes || measuringKept }

    var statusMessage: String? {
        guard !apps.isEmpty else { return nil }
        if measuringSizes { return "Calculating sizes… \(measuredSizesCount) of \(apps.count)" }
        if measuringKept { return "Adding app data… \(measuredKeptCount) of \(apps.count)" }
        return nil
    }

    var progress: Double {
        guard !apps.isEmpty else { return 0 }
        let n = Double(apps.count)
        if measuringSizes { return Double(measuredSizesCount) / n }
        if measuringKept { return Double(measuredKeptCount) / n }
        return 1
    }

    var shown: [InstalledApp] {
        let list = apps.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
        switch sort {
        case .name: return list
        case .size: return list.sorted { total($0) > total($1) }
        case .unused: return list.sorted { (lastOpened[$0.url] ?? .distantPast) < (lastOpened[$1.url] ?? .distantPast) }
        }
    }

    /// The small line under an app's name.
    func detail(_ app: InstalledApp) -> String {
        let size: String
        if let s = sizes[app.url] {
            if s > 0 {
                let suffix = (kept[app.url] == nil && measuringKept) ? " + data…" : (kept[app.url] == nil ? " …" : "")
                size = Fmt.bytes(total(app)) + suffix
            } else {
                size = "Part of macOS"
            }
        } else {
            size = measuringSizes ? "Calculating…" : "…"
        }
        guard sort == .unused else { return size }
        return size + " · " + (lastOpened[app.url].map { "opened \($0.formatted(date: .abbreviated, time: .omitted))" } ?? "no record of opening it")
    }

    private func measure() {
        let list = apps.map(\.url)
        Task {
            let found = await Task.detached(priority: .utility) {
                list.reduce(into: [URL: Date]()) { r, u in
                    if let item = MDItemCreateWithURL(nil, u as CFURL), let d = MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date { r[u] = d }
                }
            }.value
            lastOpened = found
            // Measure apps concurrently a few at a time so small apps appear immediately instead of waiting behind huge bundles.
            let new = list.filter { sizes[$0] == nil }
            if !new.isEmpty, !measuringSizes {
                measuringSizes = true
                var waiting = new[...]
                await withTaskGroup(of: (URL, Int64?).self) { group in
                    func next() {
                        guard let u = waiting.popFirst() else { return }
                        group.addTask(priority: .utility) {
                            let out = await Shell.run("/usr/bin/du", ["-sk", u.path]).out
                            let kb = out.split(separator: "\t", maxSplits: 1).first.flatMap { Int64($0.trimmingCharacters(in: .whitespaces)) }
                            return (u, kb.map { $0 * 1024 })
                        }
                    }
                    for _ in 0..<4 { next() }
                    for await (u, size) in group {
                        if let size { sizes[u] = size }
                        next()
                    }
                }
                measuringSizes = false
            }
            await measureKept()
        }
    }

    /// Adds the files each app keeps to its size, two apps at a time, so the list shows the same total as the details.
    private func measureKept() async {
        guard !measuringKept else { return }
        measuringKept = true
        defer { measuringKept = false }
        let all = apps
        var waiting = all.filter { kept[$0.url] == nil }[...]
        await withTaskGroup(of: (URL, Int64).self) { group in
            func next() {
                guard let app = waiting.popFirst() else { return }
                group.addTask(priority: .utility) { (app.url, await Self.findLeftovers(app, others: all).reduce(0) { $0 + $1.size }) }
            }
            next(); next()
            for await (u, size) in group { kept[u] = size; next() }
        }
    }

    func loadApps() {
        let dirs = ["/Applications", NSHomeDirectory() + "/Applications"]
        var list: [InstalledApp] = []
        for d in dirs {
            let items = (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: d), includingPropertiesForKeys: nil)) ?? []
            for u in items where u.pathExtension == "app" {
                let b = Bundle(url: u)
                list.append(InstalledApp(url: u, name: u.deletingPathExtension().lastPathComponent, bundleID: b?.bundleIdentifier))
            }
        }
        apps = list.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        measure()
    }

    func select(_ app: InstalledApp) {
        selected = app
        leftovers = []
        searching = true
        Task {
            let size: Int64
            if let known = sizes[app.url] { size = known } else { size = await FileSize.ofAsync(app.url) }
            let found = await Self.findLeftovers(app, others: apps)
            guard selected == app else { return }   // another app was picked meanwhile
            appSize = size
            leftovers = found
            sizes[app.url] = size
            kept[app.url] = found.reduce(0) { $0 + $1.size }
            searching = false
        }
    }

    /// True if a file named after a bundle ID is this app's: "com.acme.app.plist", but not "com.acme.app-pro.plist",
    /// nor "com.acme.app.beta.plist" while the beta is installed.
    nonisolated static func owns(_ file: String, _ id: String, others: [String] = []) -> Bool {
        func matches(_ id: String) -> Bool { file == id || file.hasPrefix(id + ".") || file.hasSuffix("." + id) }
        return matches(id) && !others.contains { $0.hasPrefix(id + ".") && matches($0) }
    }

    /// Browsers keep your profiles under a name of their own.
    nonisolated static let profiles = ["com.google.Chrome": "Google/Chrome", "com.google.Chrome.beta": "Google/Chrome Beta", "com.google.Chrome.canary": "Google/Chrome Canary",
                                       "com.brave.Browser": "BraveSoftware/Brave-Browser", "com.microsoft.edgemac": "Microsoft Edge", "org.mozilla.firefox": "Firefox",
                                       "company.thebrowser.Browser": "Arc", "com.vivaldi.Vivaldi": "Vivaldi", "org.chromium.Chromium": "Chromium"]

    /// Places that aren't named after the app's ID. Editors built on VS Code say where theirs are in product.json.
    nonisolated static func ownPlaces(_ app: InstalledApp, home: URL) -> (data: [URL], caches: [URL]) {
        let lib = home.appendingPathComponent("Library")
        var data: [URL] = [], caches: [URL] = []
        if let p = profiles[app.bundleID ?? ""] {
            data.append(lib.appendingPathComponent("Application Support/" + p)); caches.append(lib.appendingPathComponent("Caches/" + p))
        }
        // Names come from a file inside the app, so take only plain ones: nothing that could point at another folder.
        func plain(_ s: String?) -> String? { s.flatMap { $0.count > 1 && $0 != ".." && !$0.contains("/") ? $0 : nil } }
        if let d = try? Data(contentsOf: app.url.appendingPathComponent("Contents/Resources/app/product.json")),
           let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], j["dataFolderName"] != nil {
            if let n = plain(j["nameShort"] as? String) { data.append(lib.appendingPathComponent("Application Support/" + n)) }
            if let n = plain(j["dataFolderName"] as? String), n.hasPrefix(".") { data.append(home.appendingPathComponent(n)) }
        }
        let fm = FileManager.default
        return (data.filter { fm.fileExists(atPath: $0.path) }, caches.filter { fm.fileExists(atPath: $0.path) })
    }

    /// Only exact matches on the app's bundle ID or name, in the places macOS apps keep their data.
    static func findLeftovers(_ app: InstalledApp, others: [InstalledApp] = []) async -> [TrashCandidate] {
        let otherIDs = others.filter { $0.url != app.url }.compactMap(\.bundleID)
        let twin = app.bundleID.map(otherIDs.contains) ?? false   // a second copy uses the same files
        let lib = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library")
        let fm = FileManager.default
        var found: [URL] = []
        let names = [app.bundleID, app.name].compactMap { $0 }.filter { !$0.isEmpty }
        let exact = ["Application Support", "Caches", "Containers", "Logs", "HTTPStorages", "WebKit", "Application Scripts", "Saved Application State"]
        for folder in exact {
            for n in names {
                for candidate in [n, n + ".savedState", n + ".binarycookies"] {
                    let u = lib.appendingPathComponent(folder).appendingPathComponent(candidate)
                    if fm.fileExists(atPath: u.path) { found.append(u) }
                }
            }
        }
        if let id = app.bundleID {
            for folder in ["Preferences", "Preferences/ByHost", "LaunchAgents", "Group Containers", "Cookies"] {
                let dir = lib.appendingPathComponent(folder)
                for f in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] where owns(f, id, others: otherIDs) {
                    found.append(dir.appendingPathComponent(f))
                }
            }
        }
        let own = ownPlaces(app, home: URL(fileURLWithPath: NSHomeDirectory()))
        let personal = Set(own.data.map(\.standardizedFileURL.path))
        found += own.data + own.caches
        var seen = Set<String>()
        found = found.filter { seen.insert($0.standardizedFileURL.path).inserted }
        // All at once: a browser's folders hold tens of thousands of small files.
        let sizes = await withTaskGroup(of: (URL, Int64).self) { group in
            for u in found {
                group.addTask {
                    let kb = await Shell.run("/usr/bin/du", ["-sk", u.path]).out.split(separator: "\t").first.flatMap { Int64($0) }
                    return (u, (kb ?? 0) * 1024)
                }
            }
            return await group.reduce(into: [URL: Int64]()) { $0[$1.0] = $1.1 }
        }
        var out: [TrashCandidate] = []
        for u in found {
            let mine = personal.contains(u.standardizedFileURL.path)
            let why = twin ? "Another copy of this app uses it too. " : mine ? "Your settings, extensions or profiles. " : ""
            out.append(TrashCandidate(url: u, size: sizes[u] ?? 0, note: why + u.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"), checked: !twin && !mine))
        }
        return out.sorted { $0.size > $1.size }
    }
}

/// The Cleaner's first tab.
struct AppRemovalView: View {
    @Environment(\.narrowLayout) private var narrow
    @State private var model = CleanerStore.shared.apps
    @State private var review = false
    @State private var protected: InstalledApp?
    @State private var stillThere: InstalledApp?
    @State private var movedCount = 0
    @State private var ticks = 0

    var body: some View {
        apps
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in ticks += 1 }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in ticks += 1 }
        .alert(protected.map { "\($0.name) needs your password to remove" } ?? "", isPresented: Binding(get: { protected != nil }, set: { if !$0 { protected = nil } }), presenting: protected) { app in
            Button("Remove with Password…") { Task { await removeAsAdmin(app) } }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([app.url]) }
            Button("Not Now", role: .cancel) {}
        } message: { app in
            Text("\(app.name) is still installed. macOS didn't let Daybench move it, which is normal for apps from the App Store or an administrator's installer.\(movedCount > 0 ? " The other \(movedCount) item\(movedCount == 1 ? "" : "s") you ticked did go to the Trash." : "")\n\nRemove with Password moves the app to the Trash too. macOS asks for the password; Daybench never sees it. Or show it in Finder and drag it to the Trash yourself.")
        }
        .background {
            Color.clear.alert(stillThere.map { "\($0.name) wasn't removed" } ?? "", isPresented: Binding(get: { stillThere != nil }, set: { if !$0 { stillThere = nil } }), presenting: stillThere) { app in
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([app.url]) }
                Button("OK", role: .cancel) {}
            } message: { app in
                Text("Either the password prompt was cancelled or macOS blocked the move. \(app.name) is still in \(app.url.deletingLastPathComponent().path). You can drag it to the Trash in Finder, which asks for your password itself.")
            }
        }
    }

    /// Moves the app into your Trash with an administrator prompt drawn by macOS, so it can still be put back.
    private func removeAsAdmin(_ app: InstalledApp) async {
        func q(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let trash = NSHomeDirectory() + "/.Trash/"
        let spare = trash + "\(app.name) \(Int(Date().timeIntervalSince1970)).app"
        // Pick another name if one is taken: mv into an existing folder would nest the app inside it.
        let ok = await Shell.runAsAdmin("d=\(q(trash + app.url.lastPathComponent)); [ -e \"$d\" ] && d=\(q(spare)); /bin/mv \(q(app.url.path)) \"$d\"")
        if ok && !FileManager.default.fileExists(atPath: app.url.path) {
            Toast.shared.show("\(app.name) moved to the Trash")
            model.selected = nil
            model.loadApps()
        } else {
            stillThere = app
        }
    }

    private var apps: some View {
        AdaptiveColumns(equalHeight: false) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Ink.o(0.5))
                    TextField("Search \(model.apps.count) apps", text: $model.query).textFieldStyle(.plain)
                }
                .padding(.horizontal, 12).padding(.vertical, 8).pillSurface(glass: false)
                Picker("Sort by", selection: $model.sort) { ForEach(UninstallerModel.Sort.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                    .pickerStyle(.menu).font(.system(size: 12)).fixedSize()
                if let msg = model.statusMessage {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.mini)
                            Text(msg)
                                .font(.system(size: 11, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(Ink.o(0.65))
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        ProgressView(value: model.progress)
                            .progressViewStyle(.linear)
                            .tint(Theme.current.accent)
                            .controlSize(.mini)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Ink.o(0.05)))
                    .transition(.opacity)
                }
                ScrollView(.vertical) {
                LazyVStack(spacing: 2) {
                    ForEach(model.shown) { app in
                        let on = model.selected == app
                        Button { model.select(app) } label: {
                            HStack(spacing: 10) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(width: 26, height: 26)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(app.name).font(.system(size: 13, weight: on ? .semibold : .regular)).foregroundStyle(Ink.c).lineLimit(1)
                                    Text(model.detail(app)).font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.o(0.5)).lineLimit(1)
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: 9).fill(on ? Theme.current.accent.opacity(0.16) : .clear))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                }
                .scrollIndicators(.automatic)
            }
            .glassCard(padding: 16)
            .frame(width: narrow ? nil : 320, height: narrow ? 230 : nil)
            .frame(maxHeight: narrow ? 230 : .infinity)

            // Scrolls only when the details are taller than the window.
            ScrollView(.vertical) {
            VStack(spacing: 18) {
                if let app = model.selected {
                    let _ = ticks   // look again when an app opens or quits
                    let copies = AppCopies.of(app.bundleID ?? "-")
                    let running = copies.main != nil || !copies.hidden.isEmpty
                    VStack(alignment: .leading, spacing: 16) {
                        FlowRow(spacing: 14) {
                            HStack(spacing: 14) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(width: narrow ? 48 : 64, height: narrow ? 48 : 64)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(app.name).font(.system(size: narrow ? 18 : 20, weight: .semibold)).lineLimit(2)
                                    Text(app.bundleID ?? "No bundle ID").font(.system(size: 11.5, design: .monospaced)).foregroundStyle(Ink.o(0.5)).lineLimit(1).truncationMode(.middle)
                                }
                            }
                            BigStat(
                                value: model.searching
                                    ? (model.sizes[app.url].map { Fmt.bytes($0) + "…" } ?? "…")
                                    : Fmt.bytes(model.appSize + model.leftovers.reduce(0) { $0 + $1.size }),
                                caption: model.searching
                                    ? "calculating total…"
                                    : (model.leftovers.isEmpty ? "in all" : "\(Fmt.bytes(model.appSize)) app + \(Fmt.bytes(model.leftovers.reduce(0) { $0 + $1.size })) files")
                            )
                        }
                        if app.bundleID == Bundle.main.bundleIdentifier {
                            Label("This is Daybench itself.", systemImage: "exclamationmark.triangle").font(.system(size: 12)).foregroundStyle(Category.social.color)
                        }
                        HStack(spacing: 10) {
                            if let main = copies.main {
                                Button("Quit \(app.name) first") { main.terminate() }.softButton(compact: true)
                            } else if running {
                                Button("Quit Hidden Copies") { copies.hidden.forEach { $0.terminate() } }.softButton(compact: true)
                            }
                            Button("Review and remove…") { review = true }
                                .accentButton(compact: true)
                                .disabled(model.searching || running)
                            if model.searching { ProgressView().controlSize(.small) }
                        }
                        if copies.main == nil, running {
                            Text("A script or another app is running \(copies.hidden.count) hidden cop\(copies.hidden.count == 1 ? "y" : "ies") of \(app.name). Quitting them stops that work.")
                                .font(.system(size: 12)).foregroundStyle(Category.social.color).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .glassCard(padding: 22)

                    ToolCard("Files it keeps", symbol: "folder", accessory: {
                        HStack(spacing: 6) {
                            if model.searching { ProgressView().controlSize(.mini) }
                            Text(model.searching ? "Scanning Library…" : "\(model.leftovers.count) found").font(.system(size: 11)).foregroundStyle(Ink.o(0.5))
                        }
                    }) {
                        if model.searching {
                            HStack(spacing: 10) {
                                ProgressView().controlSize(.small)
                                Text("Looking for \(app.name)'s settings, caches and support files…")
                                    .font(.system(size: 12.5)).foregroundStyle(Ink.o(0.6))
                            }
                            .padding(.vertical, 12)
                        } else if model.leftovers.isEmpty {
                            Text("No settings or caches found for this app.").font(.system(size: 12.5)).foregroundStyle(Ink.o(0.55))
                        }
                        VStack(spacing: 2) { ForEach(model.leftovers) { FileLine(item: $0) } }
                    }
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "trash.square").font(.system(size: 40)).foregroundStyle(Ink.o(0.25))
                        Text("Pick an app to see the files it keeps").font(.system(size: 14, weight: .semibold)).foregroundStyle(Ink.o(0.6))
                        Text("Dragging an app to the Trash leaves its settings, caches and helpers behind. Daybench finds what's stored under the app's own ID or name, and moves it to the Trash with the app. A few apps keep files elsewhere too.")
                            .font(.system(size: 12)).foregroundStyle(Ink.o(0.5)).multilineTextAlignment(.center).frame(maxWidth: 420)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 70)
                    .glassCard()
                }
            }
            .padding(.bottom, 2)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.automatic)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .sheet(isPresented: $review) {
            if let app = model.selected {
                TrashReviewSheet(title: "Remove \(app.name)",
                                 detail: "The app and the files it keeps. Untick anything you want to keep. Profiles and extensions start unticked, because they can hold things you can't get back.",
                                 items: [TrashCandidate(url: app.url, size: model.appSize, note: app.url.deletingLastPathComponent().path)] + model.leftovers) { moved, failed in
                    if failed.contains(app.url.lastPathComponent) {
                        // The app itself needs an administrator: explain, and offer the password route.
                        movedCount = moved
                        model.select(app)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { protected = app }
                    } else {
                        Toast.shared.show("Moved \(moved) items to the Trash")
                        model.selected = nil
                        model.loadApps()
                    }
                }
            }
        }
    }
}

// MARK: - Disks

struct MountedDisk: Identifiable, Hashable {
    var url: URL
    var name: String
    var total: Int64
    var free: Int64
    var isNetwork: Bool
    var id: URL { url }

    static func list() -> [MountedDisk] {
        let keys: [URLResourceKey] = [.volumeNameKey, .volumeIsEjectableKey, .volumeIsRemovableKey, .volumeIsInternalKey, .volumeIsLocalKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeIsRootFileSystemKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        return urls.compactMap { u in
            guard let v = try? u.resourceValues(forKeys: Set(keys)), v.volumeIsRootFileSystem != true else { return nil }
            let external = v.volumeIsEjectable == true || v.volumeIsRemovable == true || v.volumeIsInternal == false || v.volumeIsLocal == false
            guard external, u.path.hasPrefix("/Volumes/") else { return nil }
            return MountedDisk(url: u, name: v.volumeName ?? u.lastPathComponent, total: Int64(v.volumeTotalCapacity ?? 0), free: Int64(v.volumeAvailableCapacity ?? 0), isNetwork: v.volumeIsLocal == false)
        }
    }
}

struct DiskUser: Identifiable, Hashable {
    var pid: Int32
    var command: String
    var id: Int32 { pid }
}

struct DisksView: View {
    @State private var disks = MountedDisk.list()
    @State private var blockers: [URL: [DiskUser]] = [:]
    @State private var busy: URL?

    var body: some View {
        VStack(spacing: 18) {
            if disks.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "externaldrive.badge.checkmark").font(.system(size: 36)).foregroundStyle(Ink.o(0.3))
                    Text("No external drives connected").font(.system(size: 14, weight: .semibold)).foregroundStyle(Ink.o(0.6))
                    Text("Plug in a drive, SD card or disk image and it shows up here.").font(.system(size: 12)).foregroundStyle(Ink.o(0.5))
                }
                .frame(maxWidth: .infinity).padding(.vertical, 60).glassCard()
            } else {
                HStack {
                    Text("\(disks.count) drive\(disks.count == 1 ? "" : "s") connected").font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Button("Eject all") { Task { for d in disks { await eject(d) } } }.accentButton(compact: true)
                }
                .glassCard(padding: 14)
                ForEach(disks) { d in
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 14) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: d.url.path)).resizable().frame(width: 40, height: 40)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(d.name).font(.system(size: 14, weight: .semibold))
                                Text("\(Fmt.bytes(d.free)) free of \(Fmt.bytes(d.total))\(d.isNetwork ? " · network" : "")")
                                    .font(.system(size: 11.5)).foregroundStyle(Ink.o(0.55))
                            }
                            Spacer()
                            if busy == d.url { ProgressView().controlSize(.small) }
                            Button { NSWorkspace.shared.open(d.url) } label: { Image(systemName: "folder") }.softButton(compact: true).help("Open")
                            Button("Eject") { Task { await eject(d) } }.softButton(compact: true)
                        }
                        if let users = blockers[d.url] {
                            VStack(alignment: .leading, spacing: 8) {
                                Label(users.isEmpty ? "macOS couldn't eject it, but no app has files open on it. Try again in a moment." : "These are using it, so it can't be ejected yet:",
                                      systemImage: "exclamationmark.triangle.fill")
                                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(Category.social.color)
                                ForEach(users) { u in
                                    let app = NSRunningApplication(processIdentifier: u.pid)
                                    HStack(spacing: 10) {
                                        if let icon = app?.icon { Image(nsImage: icon).resizable().frame(width: 20, height: 20) }
                                        Text(app?.localizedName ?? u.command).font(.system(size: 12.5, weight: .medium))
                                        Text("pid \(u.pid)").font(.system(size: 10.5)).foregroundStyle(Ink.o(0.4))
                                        Spacer()
                                        if let app, app.activationPolicy == .regular {
                                            Button("Quit") { app.terminate() }.softButton(compact: true)
                                        }
                                    }
                                }
                            }
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Category.social.color.opacity(0.08)))
                        }
                    }
                    .glassCard(padding: 18)
                }
            }
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didMountNotification)) { _ in disks = MountedDisk.list() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnmountNotification)) { _ in disks = MountedDisk.list() }
    }

    private func eject(_ d: MountedDisk) async {
        busy = d.url
        defer { busy = nil }
        do {
            try NSWorkspace.shared.unmountAndEjectDevice(at: d.url)
            blockers[d.url] = nil
            Toast.shared.show("\(d.name) ejected. You can unplug it.")
            disks = MountedDisk.list()
        } catch {
            let out = await Shell.run("/usr/sbin/lsof", ["-F", "pc", "+f", "--", d.url.path]).out
            var users: [DiskUser] = []
            var pid: Int32?
            for line in out.split(separator: "\n") {
                if line.hasPrefix("p") { pid = Int32(line.dropFirst()) }
                else if line.hasPrefix("c"), let p = pid, !users.contains(where: { $0.pid == p }) { users.append(DiskUser(pid: p, command: String(line.dropFirst()))) }
            }
            blockers[d.url] = users
        }
    }
}

// MARK: - Quick fixes

struct Tweak: Identifiable {
    var id: String { domain + key }
    var title: String
    var detail: String
    var domain: String
    var key: String
    /// The value that means "on" for this switch.
    var onValue: Bool = true
    var restart: String
}

@MainActor @Observable
final class TweaksModel {
    var values: [String: Bool] = [:]
    var running: String?

    let finder: [Tweak] = [
        .init(title: "Show hidden files", detail: "Files starting with a dot, like .gitignore. ⇧⌘. also toggles this in Finder.", domain: "com.apple.finder", key: "AppleShowAllFiles", restart: "Finder"),
        .init(title: "Show all file extensions", detail: "photo.heic instead of photo.", domain: "NSGlobalDomain", key: "AppleShowAllExtensions", restart: "Finder"),
        .init(title: "Show path bar", detail: "The folder path along the bottom of each window.", domain: "com.apple.finder", key: "ShowPathbar", restart: "Finder"),
        .init(title: "Show status bar", detail: "Item count and free space.", domain: "com.apple.finder", key: "ShowStatusBar", restart: "Finder"),
        .init(title: "Folders on top", detail: "Keep folders above files when sorting by name.", domain: "com.apple.finder", key: "_FXSortFoldersFirst", restart: "Finder"),
        .init(title: "Hide desktop icons", detail: "A clean desktop for screen sharing. Files stay where they are.", domain: "com.apple.finder", key: "CreateDesktop", onValue: false, restart: "Finder"),
        .init(title: "No .DS_Store on network and USB drives", detail: "Stops Finder leaving hidden files on shared drives.", domain: "com.apple.desktopservices", key: "DSDontWriteNetworkStores", restart: "Finder"),
    ]
    let dock: [Tweak] = [
        .init(title: "Auto-hide the Dock", detail: "More room for windows.", domain: "com.apple.dock", key: "autohide", restart: "Dock"),
        .init(title: "Show recent apps in the Dock", detail: "Apps you opened lately appear at the end.", domain: "com.apple.dock", key: "show-recents", restart: "Dock"),
        .init(title: "Dim hidden apps", detail: "Apps hidden with ⌘H look faded in the Dock.", domain: "com.apple.dock", key: "showhidden", restart: "Dock"),
    ]
    let screenshots: [Tweak] = [
        .init(title: "Window shadow in screenshots", detail: "Turn off for clean window captures.", domain: "com.apple.screencapture", key: "disable-shadow", onValue: false, restart: "SystemUIServer"),
    ]

    func load() {
        for t in finder + dock + screenshots {
            let id = t.id, dom = t.domain, key = t.key
            Task {
                let r = await Shell.run("/usr/bin/defaults", ["read", dom, key])
                let raw = r.out.trimmingCharacters(in: .whitespacesAndNewlines)
                let stored: Bool? = r.status == 0 ? (raw == "1" || raw.lowercased() == "true") : nil
                values[id] = stored ?? Self.systemDefault(key)
            }
        }
    }

    static func systemDefault(_ key: String) -> Bool {
        ["CreateDesktop", "show-recents"].contains(key)
    }

    func isOn(_ t: Tweak) -> Bool { (values[t.id] ?? false) == t.onValue }

    func set(_ t: Tweak, on: Bool) {
        let stored = on ? t.onValue : !t.onValue
        values[t.id] = stored
        Task {
            _ = await Shell.run("/usr/bin/defaults", ["write", t.domain, t.key, "-bool", stored ? "true" : "false"])
            if t.key == "DSDontWriteNetworkStores" {
                _ = await Shell.run("/usr/bin/defaults", ["write", t.domain, "DSDontWriteUSBStores", "-bool", stored ? "true" : "false"])
            }
            _ = await Shell.run("/usr/bin/killall", [t.restart])
        }
    }

    func resetAll() {
        Task {
            for t in finder + dock + screenshots {
                _ = await Shell.run("/usr/bin/defaults", ["delete", t.domain, t.key])
            }
            _ = await Shell.run("/usr/bin/defaults", ["delete", "com.apple.desktopservices", "DSDontWriteUSBStores"])
            for p in ["Finder", "Dock", "SystemUIServer"] { _ = await Shell.run("/usr/bin/killall", [p]) }
            load()
            Toast.shared.show("Back to macOS defaults")
        }
    }

    func fix(_ name: String, _ work: @escaping () async -> Bool, done: String) {
        running = name
        Task {
            let ok = await work()
            running = nil
            Toast.shared.show(ok ? done : "That didn't work. Nothing was changed.")
        }
    }
}

struct QuickFixesView: View {
    @Environment(\.narrowLayout) private var narrow
    @State private var model = TweaksModel()
    @State private var shotFormat = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "type") ?? "png"

    var body: some View {
        VStack(spacing: 18) {
            ToolCard("Fix it", symbol: "wrench.adjustable") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 12)], spacing: 12) {
                    fixTile("Restart Finder", "Finder is frozen or windows won't refresh.", "folder") {
                        model.fix("Restart Finder", { await Shell.run("/usr/bin/killall", ["Finder"]).status == 0 }, done: "Finder restarted")
                    }
                    fixTile("Restart the Dock", "Dock, Mission Control or app switching acting up.", "dock.rectangle") {
                        model.fix("Restart the Dock", { await Shell.run("/usr/bin/killall", ["Dock"]).status == 0 }, done: "Dock restarted")
                    }
                    fixTile("Restart the menu bar", "Menu bar icons or Control Center stuck.", "menubar.rectangle") {
                        model.fix("Restart the menu bar", {
                            _ = await Shell.run("/usr/bin/killall", ["ControlCenter"])
                            return await Shell.run("/usr/bin/killall", ["SystemUIServer"]).status == 0
                        }, done: "Menu bar restarted")
                    }
                    fixTile("Flush DNS", "Sites won't load but Wi-Fi is connected. Asks for your password.", "network") {
                        model.fix("Flush DNS", { await Shell.runAsAdmin("dscacheutil -flushcache; killall -HUP mDNSResponder") }, done: "DNS cache cleared")
                    }
                    fixTile("Fix no sound", "Audio disappeared or is crackling. Asks for your password.", "speaker.wave.2") {
                        model.fix("Fix no sound", { await Shell.runAsAdmin("killall coreaudiod") }, done: "Sound system restarted")
                    }
                    fixTile("Rebuild Spotlight", "Search can't find files you know exist. Takes a while to finish; asks for your password.", "magnifyingglass") {
                        model.fix("Rebuild Spotlight", { await Shell.runAsAdmin("mdutil -E /") }, done: "Spotlight is re-indexing in the background")
                    }
                }
            }

            AdaptiveColumns {
                ToolCard("Finder", symbol: "folder") { tweakList(model.finder) }
                VStack(spacing: 18) {
                    ToolCard("Dock", symbol: "dock.rectangle") { tweakList(model.dock) }
                    ToolCard("Screenshots", symbol: "camera.viewfinder") {
                        tweakList(model.screenshots)
                        HStack {
                            Text("Format").font(.system(size: 13, weight: .semibold))
                            Spacer()
                            Picker("", selection: $shotFormat) {
                                Text("PNG").tag("png"); Text("JPG").tag("jpg"); Text("HEIC").tag("heic"); Text("PDF").tag("pdf")
                            }
                            .labelsHidden().pickerStyle(.segmented).tint(Theme.current.accentFill).frame(width: 220)
                            .onChange(of: shotFormat) {
                                Task {
                                    _ = await Shell.run("/usr/bin/defaults", ["write", "com.apple.screencapture", "type", shotFormat])
                                    _ = await Shell.run("/usr/bin/killall", ["SystemUIServer"])
                                }
                            }
                        }
                        Button("Change where screenshots are saved…") { chooseShotFolder() }.softButton(compact: true)
                    }
                }
                .frame(width: narrow ? nil : 420)
            }

            HStack {
                Text("Every switch here is a standard macOS setting. Daybench restarts Finder or the Dock so changes apply right away.")
                    .font(.system(size: 11.5)).foregroundStyle(Ink.o(0.5))
                Spacer()
                Button("Reset all to macOS defaults") { model.resetAll() }.softButton(compact: true)
            }
        }
        .onAppear { model.load() }
    }

    private func tweakList(_ list: [Tweak]) -> some View {
        VStack(spacing: 10) {
            ForEach(list) { t in
                SwitchRow(title: t.title, detail: t.detail, isOn: Binding(get: { model.isOn(t) }, set: { model.set(t, on: $0) }))
            }
        }
    }

    private func fixTile(_ title: String, _ detail: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(ToolID.quickFixes.tint).frame(width: 24)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.c)
                    Text(detail).font(.system(size: 11)).foregroundStyle(Ink.o(0.5)).fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                if model.running == title { ProgressView().controlSize(.small) }
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 70, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Ink.o(0.045)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(model.running != nil)
    }

    private func chooseShotFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Save screenshots here"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            _ = await Shell.run("/usr/bin/defaults", ["write", "com.apple.screencapture", "location", url.path])
            _ = await Shell.run("/usr/bin/killall", ["SystemUIServer"])
            Toast.shared.show("Screenshots now save to \(url.lastPathComponent)")
        }
    }
}
