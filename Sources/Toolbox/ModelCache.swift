import AppKit
import SwiftUI

/// The models and datasets that Python tools download from Hugging Face into ~/.cache/huggingface.
/// Newer ones keep their files in one common folder and link to them, so a file goes only when no other model links to it.
enum ModelCache {
    struct Item: Identifiable, Hashable {
        var url: URL
        var name: String
        var kind: String
        var size: Int64
        /// The latest sign of use on disk. macOS skips some of these, so it can be later than this but not earlier.
        var used: Date?
        /// Files in the common folder that nothing else links to. They go with it.
        var also: [URL] = []
        /// Others that use some of the same files, which stay.
        var sharedWith: [String] = []
        var id: URL { url }
    }

    static var home: URL { URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".cache/huggingface") }

    static func scan(_ root: URL = home, now: Date = Date()) -> [Item] {
        let fm = FileManager.default
        // The cache can itself be a link, to another disk for example.
        let root = root.resolvingSymlinksInPath(), hub = root.appendingPathComponent("hub"), common = plain(hub.appendingPathComponent("blobs").path) + "/"
        var items: [Item] = []
        var links: [Set<String>] = []       // the common files each item uses
        var sizes: [String: Int64] = [:], dates: [String: Date] = [:]
        for f in files(hub.appendingPathComponent("blobs")) where f.link == nil && isPayload(f.path) { sizes[f.path] = f.size; dates[f.path] = f.used }

        for name in ((try? fm.contentsOfDirectory(atPath: hub.path)) ?? []).sorted() {
            let parts = name.components(separatedBy: "--")
            guard parts.count >= 2, let kind = ["models": "Model", "datasets": "Dataset", "spaces": "Space"][parts[0]] else { continue }
            let url = hub.appendingPathComponent(name), own = files(url)
            let used = Set(own.compactMap(\.link).filter { $0.hasPrefix(common) })
            links.append(used)
            items.append(Item(url: url, name: parts.dropFirst().joined(separator: "/"), kind: kind, size: own.reduce(0) { $0 + $1.size },
                              used: (own.map(\.used) + used.compactMap { dates[$0] }).max()))
        }
        var users: [String: [Int]] = [:]
        for (i, l) in links.enumerated() { for p in l { users[p, default: []].append(i) } }
        for i in items.indices {
            for p in links[i].sorted() where sizes[p] != nil {
                if users[p] == [i] { items[i].also.append(URL(fileURLWithPath: p)); items[i].size += sizes[p] ?? 0 }
                else { items[i].sharedWith += (users[p] ?? []).filter { $0 != i }.map { items[$0].name } }
            }
            items[i].sharedWith = Array(Set(items[i].sharedWith)).sorted()
        }

        // Common files nothing links to any more, the same ones "hf cache prune" clears. A new one may belong to a download that's still running.
        let loose = sizes.keys.filter { users[$0] == nil && now.timeIntervalSince(dates[$0] ?? now) > 86_400 }.sorted()
        if let first = loose.first {
            items.append(Item(url: URL(fileURLWithPath: first), name: "Files no model uses", kind: "Left behind by removed models", size: loose.reduce(0) { $0 + (sizes[$1] ?? 0) },
                              also: loose.dropFirst().map { URL(fileURLWithPath: $0) }))
        }
        for (folder, name, kind) in [("xet", "Download cache", "Speeds up downloads. No model needs it"), ("datasets", "Prepared datasets", "Made again when a script needs them")] {
            let url = root.appendingPathComponent(folder), size = FileSize.of(url)
            if size > 50_000_000 { items.append(Item(url: url, name: name, kind: kind, size: size)) }
        }
        return items.sorted { $0.size > $1.size }
    }

    /// blobs/ab/ab12… is a model's file. Next to it are small notes and locks Hugging Face keeps for itself, and those stay.
    static func isPayload(_ path: String) -> Bool {
        let name = (path as NSString).lastPathComponent
        return name.count == 64 && name.allSatisfy { $0.isHexDigit && !$0.isUppercase } && (path as NSString).deletingLastPathComponent.hasSuffix("/" + name.prefix(2))
    }

    private struct File { var path: String; var size: Int64; var used: Date; var link: String? }

    /// One spelling for each path, so they can be compared: no "..", and /var rather than /private/var.
    private static func plain(_ path: String) -> String {
        let p = URL(fileURLWithPath: path).standardized.path
        return p.hasPrefix("/private/") ? String(p.dropFirst(8)) : p
    }

    private static func files(_ dir: URL) -> [File] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .contentAccessDateKey, .creationDateKey]
        guard let e = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: Array(keys), options: [], errorHandler: { _, _ in true }) else { return [] }
        return e.compactMap { x in
            guard let u = x as? URL, let v = try? u.resourceValues(forKeys: keys), v.isDirectory != true || v.isSymbolicLink == true else { return nil }
            var link: String?
            if v.isSymbolicLink == true, let to = try? FileManager.default.destinationOfSymbolicLink(atPath: u.path) {
                link = plain(to.hasPrefix("/") ? to : u.deletingLastPathComponent().path + "/" + to)
            }
            return File(path: plain(u.path), size: v.isSymbolicLink == true ? 0 : Int64(v.totalFileAllocatedSize ?? 0),
                        used: v.isSymbolicLink == true ? .distantPast : max(v.contentAccessDate ?? .distantPast, v.creationDate ?? .distantPast), link: link)
        }
    }
}

extension ModelCache.Item {
    var detail: String {
        [kind, used.map { "last known use \($0.formatted(date: .abbreviated, time: .omitted))" },
         sharedWith.isEmpty ? nil : "shares files with \(sharedWith.joined(separator: ", "))"].compactMap { $0 }.joined(separator: " · ")
    }
    func candidate(checked: Bool) -> TrashCandidate { TrashCandidate(url: url, size: size, note: detail, checked: checked, title: name, also: also) }
}

@MainActor @Observable
final class ModelCacheModel {
    enum Order: String, CaseIterable { case size = "Largest first", used = "Oldest use first" }
    private(set) var items: [ModelCache.Item] = []
    private(set) var scanned = false
    private(set) var scanning = false
    var order = Order.size
    var total: Int64 { items.reduce(0) { $0 + $1.size } }
    var shown: [ModelCache.Item] { order == .size ? items : items.sorted { ($0.used ?? .distantFuture) < ($1.used ?? .distantFuture) } }

    func scan() async {
        scanning = true
        items = await Task.detached(priority: .userInitiated) { ModelCache.scan() }.value
        scanning = false
        scanned = true
    }
}

struct ModelCacheCard: View {
    @State private var model = CleanerStore.shared.models
    @State private var all = false
    @Binding var picks: Set<URL>
    @Binding var review: CleanRequest?

    var body: some View {
        if !model.items.isEmpty {
            ToolCard("AI models from Hugging Face", symbol: "cube.transparent", accessory: {
                HStack(spacing: 10) {
                    Text("\(Fmt.bytes(model.total)) in all").font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.o(0.6)).fixedSize()
                    Picker("Order", selection: $model.order) { ForEach(ModelCacheModel.Order.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                        .labelsHidden().pickerStyle(.menu).fixedSize()
                    PickAll(ids: model.items.map(\.id), picks: $picks)
                }
            }) {
                Text("Python tools and scripts download these and never clean up. A model you remove is downloaded again the next time something needs it. macOS doesn't record every use, so one may have been used later than the date shown.")
                    .font(.system(size: 12)).foregroundStyle(Ink.o(0.55)).fixedSize(horizontal: false, vertical: true)
                // Never leave a picked model out of sight.
                let all = all || model.shown.dropFirst(8).contains { picks.contains($0.id) }
                LazyVStack(spacing: 4) { ForEach(all ? model.shown : Array(model.shown.prefix(8))) { row($0) } }
                if model.items.count > 8 {
                    Button(all ? "Show Fewer" : "Show All \(model.items.count)") { self.all = !all }.softButton(compact: true)
                }
            }
        }
    }

    /// Looks again first: a file only one model used a while ago may have a second user by now.
    private func ask(_ one: ModelCache.Item) {
        Task {
            await model.scan()
            guard let now = model.items.first(where: { $0.id == one.id }) else { return }
            review = CleanRequest(title: "Remove \(now.name)", detail: "Quit anything that's using it first. Until you empty the Trash, you can put it back.", items: [now.candidate(checked: true)])
        }
    }

    private func row(_ m: ModelCache.Item) -> some View {
        HStack(spacing: 12) {
            PickBox(id: m.id, name: m.name, picks: $picks)
            Image(systemName: m.kind == "Dataset" ? "tablecells" : (m.used == nil ? "archivebox" : "cube.fill")).font(.system(size: 15)).foregroundStyle(Theme.current.accent).frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(m.name).font(.system(size: 12.5, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                Text(m.detail).font(.system(size: 11)).foregroundStyle(Ink.o(0.5)).lineLimit(1)
            }
            Spacer()
            Text(Fmt.bytes(m.size)).font(.system(size: 12.5, weight: .semibold)).monospacedDigit()
            Button { FilePreview.shared.toggle(m.url) } label: { Image(systemName: "eye") }
                .buttonStyle(.plain).foregroundStyle(Ink.o(0.5)).help("Quick Look (Space)")
            Button { NSWorkspace.shared.activateFileViewerSelecting([m.url]) } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.plain).foregroundStyle(Ink.o(0.5)).help("Show in Finder")
            Button("Remove…") { ask(m) }.softButton(compact: true)
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Ink.o(0.035)))
        .onHover { inside in if inside { CleanerStore.shared.point(at: m.url) } }
    }
}
