import AppKit
import SwiftUI

// MARK: - Shell of the tool

enum CleanerTab: String, CaseIterable, Identifiable {
    case apps, leftovers, oldFiles, bigFiles, memory
    var id: String { rawValue }
    var title: String {
        switch self {
        case .apps: "Remove apps"
        case .leftovers: "Leftovers"
        case .oldFiles: "Old downloads"
        case .bigFiles: "Large files"
        case .memory: "Memory"
        }
    }
    var symbol: String {
        switch self {
        case .apps: "square.stack.3d.up.fill"
        case .leftovers: "app.dashed"
        case .oldFiles: "shippingbox.fill"
        case .bigFiles: "doc.fill"
        case .memory: "memorychip.fill"
        }
    }
}

/// Holds the tab and what each one found, so switching tabs or tools doesn't start every search again.
@MainActor @Observable
final class CleanerStore {
    static let shared = CleanerStore()
    var tab = CleanerTab.apps
    let apps = UninstallerModel()
    let leftovers = LeftoversModel()
    let files = StorageModel.shared
    let memory = MemoryModel()
    let models = ModelCacheModel()
    let devJunk = DevJunkModel()
    private(set) var installers: [TrashCandidate]?
    /// The file currently pointed at in the Cleaner, previewed when the user presses Space.
    @ObservationIgnored var previewURL: URL?
    @ObservationIgnored private var started = false

    func point(at url: URL) {
        previewURL = url
        FilePreview.shared.updateIfOpen(url)
    }

    /// Downloads nobody has opened in 90 days, without the installers that have a list of their own.
    var oldDownloads: [TrashCandidate] {
        let own = Set((installers ?? []).map(\.url.path))
        return files.oldDownloads.filter { !own.contains($0.url.path) }.map { var c = $0; c.checked = false; return c }
    }

    func start() {
        guard !started else { return }
        started = true
        apps.loadApps()
        memory.sample()
        Task { await leftovers.scan() }
        // Without Full Disk Access macOS asks about each folder, so then we only look once you open the tab.
        if AccessProbe.hasFullDiskAccess { openOldFiles(); openBigFiles() }
    }

    func openOldFiles() { if installers == nil, !lookingForInstallers { findOldFiles() } }
    func openBigFiles() {
        if !files.bigSearched, !files.findingBig { files.findBig() }
        if !models.scanned, !models.scanning { Task { await models.scan() } }
        if !devJunk.scanned, !devJunk.scanning { Task { await devJunk.scan() } }
    }
    private var lookingForInstallers = false

    func findOldFiles() {
        lookingForInstallers = true
        files.findOldDownloads()
        Task { installers = await Task.detached(priority: .utility) { Installers.scan() }.value; lookingForInstallers = false }
    }

    /// The line under a tab's name: what's waiting there.
    func caption(_ tab: CleanerTab) -> String {
        func size(_ items: [TrashCandidate]) -> String { items.isEmpty ? "Nothing found" : Fmt.bytes(items.reduce(0) { $0 + $1.size }) }
        switch tab {
        case .apps:
            if apps.measuringSizes { return "\(apps.apps.count) apps · sizing…" }
            return "\(apps.apps.count) apps"
        case .leftovers:
            let total = leftovers.orphanTotal + leftovers.cacheTotal
            return !leftovers.scanned ? "Looking…" : (total > 0 ? Fmt.bytes(total) : "Nothing found")
        case .oldFiles:
            guard let installers else { return lookingForInstallers ? "Looking…" : "Open to look" }
            let all = installers + oldDownloads
            return installers.isEmpty || all.isEmpty ? size(all) : "\(size(all)), \(installers.count) installer\(installers.count == 1 ? "" : "s")"
        case .bigFiles:
            if files.findingBig { return "Looking…" }
            guard files.bigSearched else { return "Open to look" }
            let extra = files.hidden.reduce(models.total + devJunk.total) { $0 + $1.size }
            return files.bigFiles.isEmpty && extra == 0 ? "None over \(Fmt.bytes(files.bigThreshold))" : Fmt.bytes(files.bigFiles.reduce(extra) { $0 + $1.size })
        case .memory: return memory.used > 0 ? "\(Int((memory.usedShare * 100).rounded()))% in use" : "Measuring…"
        }
    }

    func isLoading(_ tab: CleanerTab) -> Bool {
        switch tab {
        case .apps: apps.isCalculating
        case .leftovers: !leftovers.scanned
        case .oldFiles: lookingForInstallers
        case .bigFiles: files.findingBig || models.scanning || devJunk.scanning
        case .memory: memory.used == 0
        }
    }
}

struct CleanerView: View {
    @Environment(\.narrowLayout) private var narrow
    @State private var store = CleanerStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if narrow {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 145), spacing: 8)], spacing: 8) {
                    ForEach(CleanerTab.allCases) { tab in
                        BigTab(title: tab.title, caption: store.caption(tab), symbol: tab.symbol, on: store.tab == tab, loading: store.isLoading(tab)) { store.tab = tab }
                    }
                }
            } else {
                HStack(spacing: 10) {
                    ForEach(CleanerTab.allCases) { tab in
                        BigTab(title: tab.title, caption: store.caption(tab), symbol: tab.symbol, on: store.tab == tab, loading: store.isLoading(tab)) { store.tab = tab }
                    }
                }
            }
            switch store.tab {
            case .apps: AppRemovalView()
            case .leftovers: LeftoversView()
            case .oldFiles: OldFilesView()
            case .bigFiles: BigFilesView()
            case .memory: MemoryView()
            }
        }
        .onAppear { store.start() }
        .quickLookOnSpace()
    }
}

/// A tab the size of a card. The open one is filled with the accent color, so it can't be missed.
struct BigTab: View {
    var title: String
    var caption: String
    var symbol: String
    var on: Bool
    var loading = false
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        let t = Theme.current
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        let ink = on ? Color.white : t.ink
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(on ? ink : t.accent)
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(ink)
                    HStack(spacing: 5) {
                        if loading {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(on ? ink : t.accent)
                        }
                        Text(caption).font(.system(size: 11.5, weight: .medium)).monospacedDigit()
                            .foregroundStyle(on ? ink.opacity(0.85) : Ink.o(0.6))
                    }
                }
                .lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 60)
            .modifier(TabSurface(on: on, hover: hover))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityLabel("\(title), \(caption)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private struct TabSurface: ViewModifier {
        var on: Bool
        var hover: Bool
        func body(content: Content) -> some View {
            let t = Theme.current
            let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
            if on {
                content
                    .background(shape.fill(t.accentFill))
            } else {
                content.modifier(TileSurface(tint: t.accent, hover: hover))
            }
        }
    }
}

// MARK: - Installers

/// Installers that have done their job: disk images, packages, and zips with an app inside, in Downloads and on the Desktop.
enum Installers {
    struct App { var name: String; var changed: Date }
    static let kinds: Set<String> = ["dmg", "pkg", "mpkg", "xip", "iso"]

    static func scan() -> [TrashCandidate] {
        let fm = FileManager.default
        let folders = [FileManager.SearchPathDirectory.downloadsDirectory, .desktopDirectory].compactMap { fm.urls(for: $0, in: .userDomainMask).first }
        var apps: [App] = [], macOS: [TrashCandidate] = []
        for u in (try? fm.contentsOfDirectory(at: URL(fileURLWithPath: "/Applications"), includingPropertiesForKeys: nil)) ?? [] where u.pathExtension == "app" {
            let name = u.deletingPathExtension().lastPathComponent
            let v = try? u.resourceValues(forKeys: [.addedToDirectoryDateKey, .contentModificationDateKey])
            apps.append(App(name: name, changed: max(v?.addedToDirectoryDate ?? .distantPast, v?.contentModificationDate ?? .distantPast)))
            if name.hasPrefix("Install macOS") {
                macOS.append(TrashCandidate(url: u, size: FileSize.of(u), note: "Apple's installer for a macOS update. You can download it again", checked: false))
            }
        }
        return (macOS + scan(folders, apps: apps)).sorted { $0.size > $1.size }
    }

    static func scan(_ folders: [URL], apps: [App], now: Date = Date(), hasApp: (URL) -> Bool = zipHasApp) -> [TrashCandidate] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .addedToDirectoryDateKey, .creationDateKey, .totalFileAllocatedSizeKey]
        var out: [TrashCandidate] = [], zips = 0
        for folder in folders {
            guard let e = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles], errorHandler: { _, _ in true }) else { continue }
            for case let u as URL in e {
                guard let v = try? u.resourceValues(forKeys: keys), v.isSymbolicLink != true else { continue }
                let ext = u.pathExtension.lowercased(), folderLike = v.isDirectory == true
                if folderLike, v.isPackage == true || e.level >= 3 || kinds.contains(ext) { e.skipDescendants() }
                guard kinds.contains(ext) || (ext == "zip" && !folderLike) else { continue }
                // Nothing on disk means it's only in iCloud: opening it would download it, and removing it frees nothing.
                let size = folderLike ? FileSize.of(u) : Int64(v.totalFileAllocatedSize ?? 0)
                guard size > 0 else { continue }
                if ext == "zip" {
                    guard size > 500_000, zips < 80 else { continue }
                    zips += 1
                    guard hasApp(u) else { continue }
                }
                let added = v.addedToDirectoryDate ?? v.creationDate ?? now
                let verdict = judge(file: u.lastPathComponent, added: added, apps: apps, now: now)
                out.append(TrashCandidate(url: u, size: size, note: verdict.note, checked: verdict.done))
            }
        }
        return out
    }

    /// Ticked only when it's clearly finished with: its app is installed and has changed since the download, or it's a
    /// month-old package or app. Other disk images can hold someone's own files, so those are left for the person to tick.
    static func judge(file: String, added: Date, apps: [App], now: Date) -> (done: Bool, note: String) {
        let when = "added \(added.formatted(date: .abbreviated, time: .omitted))"
        if let app = apps.first(where: { matches(file, $0.name) }) {
            if app.changed >= added { return (true, "\(app.name) is installed · \(when)") }
            return (false, "Newer than the \(app.name) you have, so maybe not installed yet · \(when)")
        }
        let old = now.timeIntervalSince(added) > 30 * 86_400
        let image = ["dmg", "iso"].contains((file as NSString).pathExtension.lowercased())
        if image { return (false, "Disk image. Check it isn't one of your own · \(when)") }
        return (old, old ? "Over a month old · \(when)" : "Recent · \(when)")
    }

    /// "Figma-1.2-arm64.dmg" is Figma, "CodeRunner.dmg" isn't Code.
    static func matches(_ file: String, _ app: String) -> Bool {
        func plain(_ s: String) -> String { String(s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }) }
        let name = plain(app)
        var rest = plain((file as NSString).deletingPathExtension)
        guard name.count >= 3 else { return false }
        if !rest.hasPrefix(name) { for lead in ["installer", "install", "setup"] where rest.hasPrefix(lead) { rest.removeFirst(lead.count); break } }
        guard rest.hasPrefix(name) else { return false }
        rest.removeFirst(name.count)
        guard let next = rest.first else { return true }
        return next.isNumber || ["v", "mac", "osx", "darwin", "arm", "aarch", "apple", "silicon", "universal", "intel", "x64", "x86", "amd", "install", "setup",
                                 "latest", "stable", "release", "beta", "full", "desktop", "standalone", "enterprise"]
            .contains { rest.hasPrefix($0) && ($0 != "v" || rest.dropFirst().first?.isNumber == true) }
    }

    /// Reads only the zip's table of contents.
    static func zipHasApp(_ url: URL) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/zipinfo")
        p.arguments = ["-1", url.path, "*.app/Contents/Info.plist"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return false }
        let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        // At the top or one folder down. An app buried deeper is part of something else.
        return out.split(separator: "\n").contains { $0.split(separator: "/").firstIndex { $0.hasSuffix(".app") }.map { $0 <= 1 } ?? false }
    }
}

/// What a file list on a Cleaner tab asks the review sheet to show.
struct CleanRequest: Identifiable {
    var id = UUID()
    var title: String
    var detail: String
    var items: [TrashCandidate]
}

// MARK: - Picking several

/// The checkbox in front of a row.
struct PickBox<ID: Hashable>: View {
    var id: ID
    var name: String
    @Binding var picks: Set<ID>
    var body: some View {
        Toggle(name, isOn: Binding(get: { picks.contains(id) }, set: { on in if on { picks.insert(id) } else { picks.remove(id) } }))
            .toggleStyle(.checkbox).labelsHidden()
    }
}

/// "Select All" for one list, or "Select None" once all of it is picked.
struct PickAll<ID: Hashable>: View {
    var ids: [ID]
    @Binding var picks: Set<ID>
    var body: some View {
        if !ids.isEmpty {
            let all = picks.isSuperset(of: ids)
            Button(all ? "Select None" : "Select All") { if all { picks.subtract(ids) } else { picks.formUnion(ids) } }.softButton(compact: true)
        }
    }
}

/// Floats at the bottom of a tab while something is picked: how much, and one button for all of it.
struct PickBar: View {
    var count: Int
    var size: Int64
    var clear: () -> Void
    var remove: () -> Void

    var body: some View {
        if count > 0 {
            let t = Theme.current
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 17)).foregroundStyle(t.accent)
                    Text("\(count) selected · \(Fmt.bytes(size))").font(.system(size: 14, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.c)
                    Spacer()
                    Button("Clear", action: clear).softButton()
                    Button("Review and Remove…", action: remove).accentButton()
                }
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 16)).foregroundStyle(t.accent)
                        Text("\(count) selected · \(Fmt.bytes(size))").font(.system(size: 13.5, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.c)
                        Spacer()
                    }
                    HStack(spacing: 10) {
                        Button("Clear", action: clear).softButton(compact: true)
                        Button("Review and Remove…", action: remove).accentButton(compact: true)
                    }
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(t.base.opacity(t.isLight ? 0.6 : 0.55)))   // the list scrolls under it
            .modifier(TileSurface(tint: t.accent, hover: false))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(t.accent.opacity(0.6), lineWidth: 1))
            .padding(.top, 10)
        }
    }
}

extension CleanRequest {
    /// What was picked, ticked and ready to go. The sheet still shows each item.
    static func picked(_ items: [TrashCandidate]) -> CleanRequest? {
        guard !items.isEmpty else { return nil }
        return CleanRequest(title: "Remove \(items.count) item\(items.count == 1 ? "" : "s")", detail: "Untick anything you want to keep. Emptying the Trash frees the space.",
                            items: items.map { var c = $0; c.checked = true; return c }.sorted { $0.size > $1.size })
    }
}

/// A card listing files, each with a checkbox and its own Remove button.
struct CleanList<Accessory: View>: View {
    var title: String
    var symbol: String
    var blurb: String
    var empty: String
    /// nil while still looking.
    var items: [TrashCandidate]?
    var showNotes = true
    @Binding var picks: Set<URL>
    @Binding var review: CleanRequest?
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        ToolCard(title, symbol: symbol, accessory: {
            HStack(spacing: 10) {
                accessory()
                if let items {
                    let ready = items.filter(\.checked).map(\.id)
                    if !ready.isEmpty, ready.count < items.count, !picks.isSuperset(of: ready) {
                        Button("Select Suggested") { picks.formUnion(ready) }.softButton(compact: true).help("The app is already installed, or the file is over a month old")
                    }
                    PickAll(ids: items.map(\.id), picks: $picks)
                }
            }
        }) {
            Text(blurb).font(.system(size: 12)).foregroundStyle(Ink.o(0.55)).fixedSize(horizontal: false, vertical: true)
            if let items {
                if items.isEmpty { Text(empty).font(.system(size: 12.5)).foregroundStyle(Ink.o(0.55)).padding(.vertical, 6) }
                LazyVStack(spacing: 4) { ForEach(items) { row($0) } }
            } else {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(.vertical, 20)
            }
        }
    }

    private func row(_ f: TrashCandidate) -> some View {
        HStack(spacing: 12) {
            PickBox(id: f.id, name: f.url.lastPathComponent, picks: $picks)
            Image(nsImage: NSWorkspace.shared.icon(forFile: f.url.path)).resizable().frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(f.url.lastPathComponent).font(.system(size: 12.5, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                Text((showNotes ? f.note : nil) ?? f.url.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    .font(.system(size: 11)).foregroundStyle(Ink.o(0.5)).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            Text(Fmt.bytes(f.size)).font(.system(size: 12.5, weight: .semibold)).monospacedDigit()
            Button { FilePreview.shared.toggle(f.url) } label: { Image(systemName: "eye") }
                .buttonStyle(.plain).foregroundStyle(Ink.o(0.5)).help("Quick Look (Space)")
            Button { NSWorkspace.shared.activateFileViewerSelecting([f.url]) } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.plain).foregroundStyle(Ink.o(0.5)).help("Show in Finder")
            Button("Remove…") {
                var one = f
                one.checked = true
                review = CleanRequest(title: "Remove \(f.url.lastPathComponent)", detail: "It goes to the Trash, so you can put it back.", items: [one])
            }
            .softButton(compact: true)
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Ink.o(0.035)))
        .onHover { inside in if inside { CleanerStore.shared.point(at: f.url) } }
        .help(f.url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
    }
}

struct OldFilesView: View {
    @State private var store = CleanerStore.shared
    @State private var review: CleanRequest?
    @State private var picks: Set<URL> = []

    var body: some View {
        let picked = ((store.installers ?? []) + store.oldDownloads).filter { picks.contains($0.id) }
        ScrollView(.vertical) {
            VStack(spacing: 18) {
                CleanList(title: "Installers", symbol: "shippingbox",
                          blurb: "Disk images, packages and zipped apps in Downloads and on your Desktop. Once an app is installed, its installer only takes up space.",
                          empty: "No installers lying around.", items: store.installers,
                          picks: $picks, review: $review) {
                    Button { store.findOldFiles() } label: { Label("Scan Again", systemImage: "arrow.clockwise") }.softButton(compact: true)
                }
                CleanList(title: "Downloads you never open", symbol: "clock.arrow.circlepath",
                          blurb: "Anything else in Downloads that hasn't been opened for 90 days.",
                          empty: "Nothing in Downloads has gone unopened for 90 days.", items: store.oldDownloads,
                          picks: $picks, review: $review) { EmptyView() }
            }
            .padding(.bottom, 2)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            PickBar(count: picked.count, size: picked.reduce(0) { $0 + $1.size }, clear: { picks = [] }) { review = .picked(picked) }
        }
        .onAppear { store.openOldFiles() }
        .scrollBounceBehavior(.basedOnSize)
        .sheet(item: $review) { r in
            TrashReviewSheet(title: r.title, detail: r.detail, items: r.items) { moved, failed in
                picks = []
                store.findOldFiles()
                // Apple's installers belong to the system. Removing an app knows how to ask for the password.
                if let name = failed.first(where: { $0.hasSuffix(".app") }), let app = store.apps.apps.first(where: { $0.url.lastPathComponent == name }) {
                    store.apps.select(app)
                    store.tab = .apps
                    Toast.shared.show("\(app.name) needs your password. Remove it here.")
                } else {
                    Toast.shared.show(failed.isEmpty ? "Moved \(moved) item\(moved == 1 ? "" : "s") to the Trash" : "Moved \(moved); \(failed.count) couldn't be moved")
                }
            }
        }
    }
}

struct BigFilesView: View {
    @State private var model = StorageModel.shared
    @State private var models = CleanerStore.shared.models
    @State private var devJunk = CleanerStore.shared.devJunk
    @State private var review: CleanRequest?
    @State private var picks: Set<URL> = []

    /// Everything picked in the lists.
    private var picked: [TrashCandidate] {
        (model.bigFiles
         + devJunk.items.map { $0.candidate() }
         + models.items.map { $0.candidate(checked: true) }
         + model.hidden.filter(\.removable).map(\.candidate))
            .filter { picks.contains($0.id) }
    }

    var body: some View {
        let picked = picked
        ScrollView(.vertical) {
            VStack(spacing: 18) {
            CleanList(title: "Large files", symbol: "doc",
                      blurb: "The biggest files in your home folder. App data in your Library and files inside photo, music and video libraries are left out, because removing those by hand breaks them.",
                      empty: "No files over \(Fmt.bytes(model.bigThreshold)). Try a smaller size.", items: model.findingBig ? nil : model.bigFiles, showNotes: false,
                      picks: $picks, review: $review) {
                BigSizePicker()
            }
            DevJunkCard(picks: $picks, review: $review)
            ModelCacheCard(picks: $picks, review: $review)
            hidden
            }
            .padding(.bottom, 2)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            PickBar(count: picked.count, size: picked.reduce(0) { $0 + $1.size }, clear: { picks = [] }) {
                Task {
                    // Models can share files, so look again at who uses what before offering any.
                    if models.items.contains(where: { picks.contains($0.id) }) { await models.scan() }
                    review = .picked(self.picked)
                }
            }
        }
        .onAppear {
            CleanerStore.shared.openBigFiles()
            if !model.hiddenSearched { model.findHidden() }
        }
        .scrollBounceBehavior(.basedOnSize)
        .sheet(item: $review) { r in
            TrashReviewSheet(title: r.title, detail: r.detail, items: r.items) { moved, failed in
                picks = []
                Toast.shared.show(failed.isEmpty ? "Moved \(moved) item\(moved == 1 ? "" : "s") to the Trash. Empty it to get the space back" : "Moved \(moved); \(failed.count) couldn't be moved")
                model.findBig()
                if r.items.contains(where: { i in devJunk.items.contains { $0.url == i.url } }) { Task { await devJunk.scan() } }
                if r.items.contains(where: { $0.url.path.contains("/huggingface/") }) { Task { await CleanerStore.shared.models.scan() } }
                if r.items.contains(where: { i in model.hidden.contains { $0.url == i.url } }) { model.findHidden() }
            }
        }
    }

    private var hidden: some View {
        ToolCard("Hidden folders", symbol: "eye.slash", accessory: {
            if model.findingHidden { ProgressView().controlSize(.small) }
            Button { model.findHidden() } label: { Label(model.findingHidden ? "Scanning…" : "Scan Again", systemImage: "arrow.clockwise") }
                .softButton(compact: true).disabled(model.findingHidden)
            PickAll(ids: model.hidden.filter { $0.removable && !$0.unknown }.map(\.id), picks: $picks)
        }) {
            Text("Finder doesn't show these. AI and developer tools keep packages and models here, and they can grow very large. You can remove the ones that get downloaded again; quit the app that uses them first. The rest can hold settings or history, so Daybench only shows them.")
                .font(.system(size: 12)).foregroundStyle(Ink.o(0.55)).fixedSize(horizontal: false, vertical: true)
            if model.hidden.isEmpty {
                Text(model.hiddenSearched && !model.findingHidden ? "No hidden folder is over 250 MB." : "Adding them up. This can take a minute.").font(.system(size: 12.5)).foregroundStyle(Ink.o(0.55)).padding(.vertical, 6)
            }
            LazyVStack(spacing: 4) {
                ForEach(model.hidden) { f in
                    HStack(spacing: 12) {
                        PickBox(id: f.id, name: f.url.lastPathComponent, picks: $picks)
                            .opacity(f.removable ? 1 : 0).disabled(!f.removable).accessibilityHidden(!f.removable)
                        Image(systemName: "folder.fill").font(.system(size: 17)).foregroundStyle(f.removable ? Theme.current.accent : Ink.o(0.4)).frame(width: 26, height: 26)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(f.url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")).font(.system(size: 12.5, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                            Text(f.note).font(.system(size: 11)).foregroundStyle(Ink.o(0.5)).lineLimit(1)
                        }
                        Spacer()
                        Text(Fmt.bytes(f.size)).font(.system(size: 12.5, weight: .semibold)).monospacedDigit()
                        Button { FilePreview.shared.toggle(f.url) } label: { Image(systemName: "eye") }
                            .buttonStyle(.plain).foregroundStyle(Ink.o(0.5)).help("Quick Look (Space)")
                        Button { NSWorkspace.shared.activateFileViewerSelecting([f.url]) } label: { Image(systemName: "magnifyingglass") }
                            .buttonStyle(.plain).foregroundStyle(Ink.o(0.5)).help("Show in Finder")
                        Button("Remove…") {
                            review = CleanRequest(title: "Remove \(f.url.lastPathComponent)", detail: "\(f.note). Quit the app that uses it first. Until you empty the Trash, you can put it back.",
                                                  items: [f.candidate])
                        }
                        .softButton(compact: true).opacity(f.removable ? 1 : 0).disabled(!f.removable).accessibilityHidden(!f.removable)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Ink.o(0.035)))
                    .onHover { inside in if inside { CleanerStore.shared.point(at: f.url) } }
                }
            }
        }
    }
}

struct BigSizePicker: View {
    @State private var model = StorageModel.shared
    var body: some View {
        Picker("Show files over", selection: $model.bigThreshold) {
            Text("250 MB").tag(Int64(250_000_000)); Text("500 MB").tag(Int64(500_000_000)); Text("1 GB").tag(Int64(1_000_000_000)); Text("5 GB").tag(Int64(5_000_000_000))
        }
        .labelsHidden().pickerStyle(.menu).frame(width: 96)
        .onChange(of: model.bigThreshold) { model.findBig() }
    }
}

// MARK: - Memory

struct MemoryUser: Identifiable, Hashable {
    var id: String          // the app's path, or a program's name
    var name: String
    var bytes: UInt64
    var pid: pid_t? = nil   // the copy you opened yourself, for apps
    /// Set for apps with windows. Menu bar apps are never in front, so they'd always look unused.
    var bundleID: String? = nil
    /// More copies of the app, started by a script or another app. They have no windows you can get to.
    var copies: [pid_t] = []
    var starter: String? = nil
    var count = 1
}

@MainActor @Observable
final class MemoryModel {
    enum Pressure: Int32 {
        case normal = 1, high = 2, critical = 4
        /// What macOS itself says.
        static func now() -> Pressure {
            var level: Int32 = 0, size = MemoryLayout<Int32>.size
            return sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 ? Pressure(rawValue: level) ?? .normal : .normal
        }
        var text: String { switch self { case .normal: "Normal"; case .high: "High"; case .critical: "Very high" } }
        var color: Color { switch self { case .normal: Category.connect.color; case .high: Category.social.color; case .critical: Category.play.color } }
        var advice: String {
            switch self {
            case .normal: "Your Mac has enough memory. macOS fills spare memory on purpose, so a high number alone isn't a problem."
            case .high: "Memory is getting tight. Quit an app near the top that you aren't using."
            case .critical: "Your Mac is short of memory and will feel slow. Quit an app near the top that you aren't using."
            }
        }
    }
    let total = Int64(ProcessInfo.processInfo.physicalMemory)
    private(set) var used: Int64 = 0
    private(set) var swap: Int64 = 0
    private(set) var pressure = Pressure.normal
    private(set) var apps: [MemoryUser] = []
    private(set) var others: [MemoryUser] = []
    var usedShare: Double { Double(used) / Double(max(total, 1)) }

    func sample() {
        used = PulseModel.memoryUsed()
        swap = PulseModel.swapUsed()
        pressure = .now()
        let running: [MemoryUser] = NSWorkspace.shared.runningApplications.compactMap { a in
            guard a.activationPolicy != .prohibited, let u = a.bundleURL, u.pathExtension == "app" else { return nil }
            return MemoryUser(id: u.path, name: a.localizedName ?? u.deletingPathExtension().lastPathComponent, bytes: 0,
                              bundleID: a.activationPolicy == .regular ? a.bundleIdentifier : nil)
        }.map { (m: MemoryUser) in
            var m = m
            let own = AppCopies.sort(NSWorkspace.shared.runningApplications.filter { $0.bundleURL?.path == m.id })
            m.pid = own.main?.processIdentifier
            m.copies = own.hidden.map(\.processIdentifier)
            m.starter = m.copies.first.flatMap(AppCopies.parent).flatMap { $0 == 1 ? nil : Self.name($0) }
            return m
        }
        Task {
            let r = await Task.detached(priority: .utility) { Self.group(StackStore.processes(), into: running) }.value
            apps = r.apps
            others = r.others
        }
    }

    /// Apps holding over 400 MB that haven't been in front for 45 minutes, with when they last were (nil: not today).
    /// Says nothing without exact sessions for today, because then it can't know.
    nonisolated static func idle(_ apps: [MemoryUser], sessions: [UsageSlice], front: String?, now: Date) -> [(app: MemoryUser, last: Date?)] {
        guard !sessions.isEmpty else { return [] }
        return apps.compactMap { a in
            guard let id = a.bundleID, id != front, a.bytes >= 400 << 20 else { return nil }
            let last = sessions.filter { $0.bundleID == id }.map(\.end).max()
            if let last, now.timeIntervalSince(last) < 45 * 60 { return nil }
            return (a, last)
        }
    }

    nonisolated static func name(_ pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? (String(cString: buffer) as NSString).lastPathComponent : nil
    }

    /// Adds each process to the app it lives in. Programs outside any app are summed by name.
    nonisolated static func group(_ processes: [(path: String, bytes: UInt64)], into running: [MemoryUser]) -> (apps: [MemoryUser], others: [MemoryUser]) {
        // Shortest path first: a helper app inside another app counts toward the outer one.
        var apps: [MemoryUser] = []
        for a in running.sorted(by: { $0.id.count < $1.id.count }) where !apps.contains(where: { a.id == $0.id || a.id.hasPrefix($0.id + "/") }) { apps.append(a) }
        var others: [String: MemoryUser] = [:]
        for p in processes {
            if let i = apps.firstIndex(where: { p.path.hasPrefix($0.id + "/") }) { apps[i].bytes += p.bytes; continue }
            let name = (p.path as NSString).lastPathComponent
            if others[name] != nil { others[name]!.bytes += p.bytes; others[name]!.count += 1 }
            else { others[name] = MemoryUser(id: name, name: name, bytes: p.bytes) }
        }
        func top(_ l: [MemoryUser], over: UInt64) -> [MemoryUser] { l.filter { $0.bytes >= over }.sorted { $0.bytes > $1.bytes } }
        return (top(apps, over: 50 << 20), Array(top(Array(others.values), over: 300 << 20).prefix(8)))
    }
}

struct MemoryView: View {
    @State private var model = CleanerStore.shared.memory
    @State private var hold = false
    @State private var force: MemoryUser?
    @State private var copies: MemoryUser?

    var body: some View {
        ScrollView(.vertical) {
            VStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 14) {
                    FlowRow(spacing: 24) {
                        BigStat(value: Fmt.memory(UInt64(max(0, model.used))), caption: "in use of \(Fmt.memory(UInt64(model.total)))")
                        BigStat(value: model.pressure.text, caption: "memory pressure", tint: model.pressure.color)
                        BigStat(value: Fmt.memory(UInt64(max(0, model.swap))), caption: "moved to disk (swap)")
                    }
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Ink.o(0.08))
                            Capsule().fill(model.pressure.color).frame(width: g.size.width * min(1, model.usedShare))
                        }
                    }
                    .frame(height: 10)
                    Text(model.pressure.advice).font(.system(size: 12)).foregroundStyle(Ink.o(0.6))
                }
                .glassCard(padding: 22)

                let idle = MemoryModel.idle(model.apps, sessions: UsageStore.shared.today.sessions,
                                            front: NSWorkspace.shared.frontmostApplication?.bundleIdentifier, now: Date()).filter { !keep($0.app) }
                if !idle.isEmpty {
                    ToolCard("Open, but not used for a while", symbol: "moon.zzz") {
                        Text("The easiest memory to get back. An app can still be busy in the background, like one playing music.")
                            .font(.system(size: 12)).foregroundStyle(Ink.o(0.55)).fixedSize(horizontal: false, vertical: true)
                        VStack(spacing: 4) {
                            ForEach(idle.prefix(4), id: \.app.id) { i in
                                row(i.app, max(model.apps.first?.bytes ?? 1, 1), note: i.last.map { "last used at \(Fmt.time($0))" } ?? "not used today")
                            }
                        }
                    }
                }

                ToolCard("Apps using the most memory", symbol: "memorychip") {
                    let most = max(model.apps.first?.bytes ?? 1, 1)
                    Text("Each app with its helpers. This counts memory macOS has squeezed or moved to disk, so the numbers can add up to more than what's in use.")
                        .font(.system(size: 12)).foregroundStyle(Ink.o(0.55)).fixedSize(horizontal: false, vertical: true)
                    if model.apps.isEmpty { Text("Measuring…").font(.system(size: 12.5)).foregroundStyle(Ink.o(0.55)) }
                    VStack(spacing: 4) { ForEach(model.apps.prefix(15)) { row($0, most) } }
                    if model.apps.contains(where: { $0.id.hasSuffix("/Safari.app") }) {
                        Text("Safari runs its pages outside the app, so it uses more than shown here.").font(.system(size: 11.5)).foregroundStyle(Ink.o(0.5))
                    }
                }

                if !model.others.isEmpty {
                    ToolCard("Programs outside your apps", symbol: "gearshape.2") {
                        Text("Command-line tools, virtual machines and parts of macOS using over 300 MB. Daybench only shows these; close them from the app or Terminal window that started them.")
                            .font(.system(size: 12)).foregroundStyle(Ink.o(0.55)).fixedSize(horizontal: false, vertical: true)
                        ForEach(model.others) { o in
                            InfoRow(label: o.count > 1 ? "\(o.name) (\(o.count) processes)" : o.name, value: Fmt.memory(o.bytes))
                        }
                    }
                }
            }
            .padding(.bottom, 2)
        }
        .scrollBounceBehavior(.basedOnSize)
        .task {
            while !Task.isCancelled {
                // The list holds still under the pointer, so a row never swaps places just before you click Quit.
                if !hold, !Motion.shared.paused { model.sample() }
                try? await Task.sleep(for: .seconds(4))
            }
        }
        .alert(force.map { "Force quit \($0.name)?" } ?? "", isPresented: Binding(get: { force != nil }, set: { if !$0 { force = nil } }), presenting: force) { a in
            Button("Force Quit", role: .destructive) { running(a)?.forceTerminate() }
            Button("Cancel", role: .cancel) {}
        } message: { _ in Text("Unsaved changes in it will be lost.") }
        .background {
            Color.clear.alert(copies.map { "Quit \($0.copies.count) hidden cop\($0.copies.count == 1 ? "y" : "ies") of \($0.name)?" } ?? "",
                              isPresented: Binding(get: { copies != nil }, set: { if !$0 { copies = nil } }), presenting: copies) { a in
                Button("Quit Copies", role: .destructive) {
                    for pid in a.copies { if let app = NSRunningApplication(processIdentifier: pid), app.bundleURL?.path == a.id { app.terminate() } }
                    Task { try? await Task.sleep(for: .seconds(2)); model.sample() }
                }
                Button("Cancel", role: .cancel) {}
            } message: { a in
                Text("\(a.starter.map { "“\($0)” started them" } ?? "Another program started them"), probably for a script or a test. If that's still working, quitting them stops it.")
            }
        }
    }

    private func running(_ a: MemoryUser) -> NSRunningApplication? {
        // The number could belong to another program by now, so check it's still this app.
        a.pid.flatMap { NSRunningApplication(processIdentifier: $0) }.flatMap { $0.bundleURL?.path == a.id ? $0 : nil }
    }

    /// Not Daybench itself, Finder, or helpers that macOS would start again.
    private func keep(_ a: MemoryUser) -> Bool {
        a.pid == nil || a.id == Bundle.main.bundlePath || a.id.hasPrefix("/System/Library/") || (a.id.hasPrefix("/System/") && running(a)?.activationPolicy != .regular)
    }

    private func row(_ a: MemoryUser, _ most: UInt64, note: String? = nil) -> some View {
        let keep = keep(a)
        return HStack(spacing: 12) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: a.id)).resizable().frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(a.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    if let note { Text(note).font(.system(size: 11.5)).foregroundStyle(Ink.o(0.5)) }
                    Spacer()
                    Text(Fmt.memory(a.bytes)).font(.system(size: 12.5, weight: .semibold)).monospacedDigit()
                }
                GeometryReader { g in
                    Capsule().fill(Theme.current.accent.opacity(0.85)).frame(width: max(3, g.size.width * CGFloat(a.bytes) / CGFloat(most)))
                }
                .frame(height: 5)
                if !a.copies.isEmpty {
                    HStack(spacing: 8) {
                        Text("\(a.copies.count) hidden cop\(a.copies.count == 1 ? "y" : "ies"), started by \(a.starter ?? "another program"). Clicking the app's icon can wake one of these instead of opening a window.")
                            .font(.system(size: 11)).foregroundStyle(Category.social.color).fixedSize(horizontal: false, vertical: true)
                        Button("Quit Copies…") { copies = a }.softButton(compact: true)
                    }
                }
            }
            Button("Quit") {
                guard let app = running(a) else { model.sample(); return }
                app.terminate()
                Toast.shared.show("Asked \(a.name) to quit")
                Task { try? await Task.sleep(for: .seconds(2)); model.sample() }
            }
            .softButton(compact: true)
            .contextMenu { Button("Force Quit…", role: .destructive) { force = a } }
            .opacity(keep ? 0 : 1).disabled(keep).accessibilityHidden(keep)
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Ink.o(0.035)))
        .onHover { hold = $0 }
    }
}
