import AppKit
import SwiftUI

/// Reclaimable build and dependency folders (node_modules, Rust target, Python venv) in projects you haven't touched lately.
/// Deliberately skips Homebrew and Docker, which have their own cleanup commands.
enum DevJunk {
    enum Kind: String, Hashable, Sendable {
        case node = "Node packages"
        case rust = "Rust build"
        case python = "Python environment"

        var symbol: String {
            switch self {
            case .node: "shippingbox.fill"
            case .rust: "gearshape.2.fill"
            case .python: "cube.fill"
            }
        }
    }

    struct Item: Identifiable, Hashable, Sendable {
        var url: URL
        var project: String
        var kind: Kind
        var size: Int64
        var lastTouched: Date
        var id: URL { url }

        func candidate(now: Date = Date()) -> TrashCandidate {
            let days = max(1, Int(now.timeIntervalSince(lastTouched) / 86_400))
            let parent = url.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
            return TrashCandidate(
                url: url,
                size: size,
                note: "\(kind.rawValue) · untouched \(days)d · \(parent)",
                checked: false,
                title: "\(project)/\(url.lastPathComponent)"
            )
        }
    }

    /// Classifies a candidate folder only when its parent clearly identifies it as a Node, Rust or Python project.
    static func classify(_ folder: URL) -> Kind? {
        let fm = FileManager.default
        let name = folder.lastPathComponent
        let parent = folder.deletingLastPathComponent()
        switch name {
        case "node_modules":
            return fm.fileExists(atPath: parent.appendingPathComponent("package.json").path) ? .node : nil
        case "target":
            return fm.fileExists(atPath: parent.appendingPathComponent("Cargo.toml").path) ? .rust : nil
        case ".venv", "venv":
            if fm.fileExists(atPath: folder.appendingPathComponent("pyvenv.cfg").path) { return .python }
            let markers = ["pyproject.toml", "requirements.txt", "setup.py", "Pipfile"]
            return markers.contains { fm.fileExists(atPath: parent.appendingPathComponent($0).path) } ? .python : nil
        default:
            return nil
        }
    }

    /// Best estimate of when the project around `junkFolder` was last worked on, ignoring the junk folder itself.
    /// Checks ancestor `.git` metadata (for monorepos) and walks project files recursively so deep edits count.
    /// Stops at the first change after `cutoff`. Nil when there are more than `limit` files, because the rest might be newer.
    static func lastTouched(project: URL, ignoring junkName: String, cutoff: Date = .distantFuture, limit: Int = 30_000,
                            home: URL = URL(fileURLWithPath: NSHomeDirectory())) -> Date? {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isDirectoryKey, .isSymbolicLinkKey]
        var latest = (try? project.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast

        func consider(_ u: URL) {
            if let d = (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate, d > latest {
                latest = d
            }
        }

        // Check `.git` in the project itself or an enclosing monorepo root (up to 6 levels, stopping before ~ or /).
        let stopPath = home.standardizedFileURL.path
        var dir = project.standardizedFileURL
        for _ in 0..<6 {
            let gitDir = dir.appendingPathComponent(".git")
            if fm.fileExists(atPath: gitDir.path) {
                for rel in ["HEAD", "index", "logs/HEAD", "COMMIT_EDITMSG"] {
                    consider(gitDir.appendingPathComponent(rel))
                }
                break
            }
            let parent = dir.deletingLastPathComponent()
            if parent.path == dir.path || parent.path == stopPath || parent.path == "/" { break }
            dir = parent
        }

        if latest > cutoff { return latest }

        // Walk the project's own files at any depth, skipping dependency and build folders.
        let skipDirs: Set<String> = [junkName, "node_modules", "target", ".venv", "venv", ".git", "Pods", "DerivedData", "dist", "build", ".next", ".nuxt", ".cache"]
        if let e = fm.enumerator(at: project, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles], errorHandler: { _, _ in true }) {
            var inspected = 0
            for case let u as URL in e {
                let name = u.lastPathComponent
                let v = try? u.resourceValues(forKeys: Set(keys))
                if v?.isSymbolicLink == true { e.skipDescendants(); continue }
                if v?.isDirectory == true {
                    if skipDirs.contains(name) { e.skipDescendants(); continue }
                }
                if let d = v?.contentModificationDate, d > latest { latest = d }
                if latest > cutoff { return latest }
                inspected += 1
                if inspected > limit { return nil }
            }
        }
        return latest
    }

    /// Default folders in ~ where code projects live, skipping macOS system and media libraries.
    static func defaultRoots(home: URL = URL(fileURLWithPath: NSHomeDirectory())) -> [URL] {
        let skip: Set<String> = ["Library", "Pictures", "Music", "Movies", "Public", "Applications", "Downloads"]
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(at: home, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey], options: [.skipsHiddenFiles])) ?? []
        return items.filter { u in
            guard !skip.contains(u.lastPathComponent) else { return false }
            let v = try? u.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey])
            return v?.isDirectory == true && v?.isSymbolicLink != true && v?.isPackage != true
        }
    }

    private static func collectCandidates(roots: [URL], cutoff: Date) -> [(URL, Kind, Date)] {
        let fm = FileManager.default
        let packages = Set(StorageModel.packages)
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey]
        var found: [(URL, Kind, Date)] = []
        for root in roots {
            guard let e = fm.enumerator(at: root, includingPropertiesForKeys: Array(keys), options: [], errorHandler: { _, _ in true }) else { continue }
            for case let u as URL in e {
                let name = u.lastPathComponent
                guard let v = try? u.resourceValues(forKeys: keys), v.isDirectory == true, v.isSymbolicLink != true else { continue }
                if v.isPackage == true || packages.contains(u.pathExtension.lowercased()) {
                    e.skipDescendants(); continue
                }
                if name.hasPrefix(".") && name != ".venv" {
                    e.skipDescendants(); continue
                }
                if let kind = classify(u) {
                    e.skipDescendants()
                    let project = u.deletingLastPathComponent()
                    if let touched = lastTouched(project: project, ignoring: name, cutoff: cutoff), touched <= cutoff {
                        found.append((u, kind, touched))
                    }
                    continue
                }
                if ["node_modules", "Pods", "DerivedData", ".git"].contains(name) || e.level >= 5 {
                    e.skipDescendants()
                }
            }
        }
        return found
    }

    /// Finds stale `node_modules`, Rust `target` and Python `.venv`/`venv` folders in untouched projects.
    static func scan(roots: [URL]? = nil, staleDays: Int = 30, minBytes: Int64 = 10_000_000, now: Date = Date(), measure: ((URL) async -> Int64)? = nil) async -> [Item] {
        let searchRoots = roots ?? defaultRoots()
        let cutoff = now.addingTimeInterval(-Double(staleDays) * 86_400)
        let candidates = await Task.detached(priority: .utility) {
            collectCandidates(roots: searchRoots, cutoff: cutoff)
        }.value

        // Measure sizes in parallel (bounded concurrency).
        var waiting = candidates[...]
        var items: [Item] = []
        await withTaskGroup(of: Item?.self) { group in
            func next() {
                guard let (url, kind, touched) = waiting.popFirst() else { return }
                group.addTask(priority: .utility) {
                    let size: Int64
                    if let measure {
                        size = await measure(url)
                    } else {
                        let out = await Shell.run("/usr/bin/du", ["-skx", url.path]).out
                        size = (Int64(out.split(separator: "\t").first.map(String.init) ?? "") ?? 0) * 1024
                    }
                    guard size >= minBytes else { return nil }
                    let project = url.deletingLastPathComponent().lastPathComponent
                    return Item(url: url, project: project, kind: kind, size: size, lastTouched: touched)
                }
            }
            for _ in 0..<4 { next() }
            for await item in group {
                if let item { items.append(item) }
                next()
            }
        }
        return items.sorted { $0.size > $1.size }
    }
}

@MainActor @Observable
final class DevJunkModel {
    var staleDays = 30
    private(set) var items: [DevJunk.Item] = []
    private(set) var scanning = false
    private(set) var scanned = false

    var total: Int64 { items.reduce(0) { $0 + $1.size } }

    func scan() async {
        guard !scanning else { return }
        scanning = true
        let days = staleDays
        items = await DevJunk.scan(staleDays: days)
        scanning = false
        scanned = true
    }
}

struct DevJunkCard: View {
    @State private var model = CleanerStore.shared.devJunk
    @Binding var picks: Set<URL>
    @Binding var review: CleanRequest?

    var body: some View {
        ToolCard("Old project folders", symbol: "hammer", accessory: {
            Picker("Untouched for", selection: $model.staleDays) {
                Text("14+ days").tag(14)
                Text("30+ days").tag(30)
                Text("60+ days").tag(60)
                Text("90+ days").tag(90)
            }
            .labelsHidden().pickerStyle(.menu).frame(width: 96)
            .onChange(of: model.staleDays) { Task { await model.scan() } }
            if model.scanning { ProgressView().controlSize(.small) }
            Button { Task { await model.scan() } } label: {
                Label(model.scanning ? "Scanning…" : "Scan Again", systemImage: "arrow.clockwise")
            }
            .softButton(compact: true).disabled(model.scanning)
            PickAll(ids: model.items.map(\.id), picks: $picks)
        }) {
            Text("node_modules, Rust target and Python virtual environments in projects you haven't touched for at least \(model.staleDays) days. Your package manager can rebuild them when you return.")
                .font(.system(size: 12)).foregroundStyle(Ink.o(0.55)).fixedSize(horizontal: false, vertical: true)
            if model.items.isEmpty {
                Text(model.scanned && !model.scanning ? "No stale project folders over 10 MB." : "Looking for untouched projects…")
                    .font(.system(size: 12.5)).foregroundStyle(Ink.o(0.55)).padding(.vertical, 6)
            }
            LazyVStack(spacing: 4) {
                ForEach(model.items) { item in
                    let candidate = item.candidate()
                    HStack(spacing: 12) {
                        PickBox(id: item.id, name: "\(item.project)/\(item.url.lastPathComponent)", picks: $picks)
                        Image(systemName: item.kind.symbol).font(.system(size: 15)).foregroundStyle(Theme.current.accent).frame(width: 26, height: 26)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(item.project)/\(item.url.lastPathComponent)").font(.system(size: 12.5, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                            Text(candidate.note ?? "").font(.system(size: 11)).foregroundStyle(Ink.o(0.5)).lineLimit(1).truncationMode(.middle)
                        }
                        Spacer()
                        Text(Fmt.bytes(item.size)).font(.system(size: 12.5, weight: .semibold)).monospacedDigit()
                        Button { FilePreview.shared.toggle(item.url) } label: { Image(systemName: "eye") }
                            .buttonStyle(.plain).foregroundStyle(Ink.o(0.5)).help("Quick Look (Space)")
                        Button { NSWorkspace.shared.activateFileViewerSelecting([item.url]) } label: { Image(systemName: "magnifyingglass") }
                            .buttonStyle(.plain).foregroundStyle(Ink.o(0.5)).help("Show in Finder")
                        Button("Remove…") {
                            var one = candidate; one.checked = true
                            review = CleanRequest(title: "Remove \(item.project)/\(item.url.lastPathComponent)",
                                                  detail: "\(item.kind.rawValue). Moves to the Trash so you can put it back.", items: [one])
                        }
                        .softButton(compact: true)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Ink.o(0.035)))
                    .onHover { inside in if inside { CleanerStore.shared.point(at: item.url) } }
                }
            }
        }
    }
}
