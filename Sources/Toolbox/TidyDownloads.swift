import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Sorts loose files in a folder into subfolders by kind. Shows what will move first, and can put it all back.
enum Tidy {
    enum Kind: String, CaseIterable, Identifiable, Codable {
        case images = "Images", documents = "Documents", media = "Audio & Video", installers = "Installers & Archives", other = "Other"
        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .images: "photo"
            case .documents: "doc.text"
            case .media: "play.rectangle"
            case .installers: "shippingbox"
            case .other: "doc"
            }
        }
    }
    struct File: Hashable { var url: URL; var size: Int64; var added: Date; var kind: Kind }
    struct Move: Codable, Hashable { var from: URL; var to: URL }

    static func kind(_ ext: String) -> Kind {
        let e = ext.lowercased()
        if ["dmg", "pkg", "mpkg", "iso", "zip", "rar", "7z", "tar", "gz", "tgz", "bz2", "xz", "xip"].contains(e) { return .installers }
        guard let t = UTType(filenameExtension: e) else { return .other }
        if t.conforms(to: .image) { return .images }
        if t.conforms(to: .audiovisualContent) { return .media }
        if t.conforms(to: .archive) || t.conforms(to: .diskImage) { return .installers }
        if [UTType.pdf, .text, .presentation, .spreadsheet, .epub].contains(where: { t.conforms(to: $0) }) || ["doc", "docx", "pages", "odt", "xls", "xlsx", "ppt", "pptx", "key", "numbers"].contains(e) { return .documents }
        return .other
    }

    /// Loose files only. Folders, hidden files, and downloads still on their way are left alone.
    static func scan(_ folder: URL, olderThan days: Int, now: Date = Date()) -> [File] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isPackageKey, .isSymbolicLinkKey, .addedToDirectoryDateKey, .contentModificationDateKey]
        let partial: Set<String> = ["crdownload", "download", "part", "partial", "opdownload", "aria2", "tmp"]
        return ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])) ?? []).compactMap { u in
            guard let v = try? u.resourceValues(forKeys: keys), v.isRegularFile == true, v.isSymbolicLink != true, !partial.contains(u.pathExtension.lowercased()) else { return nil }
            let added = v.addedToDirectoryDate ?? v.contentModificationDate ?? now
            guard now.timeIntervalSince(added) >= Double(days) * 86_400 else { return nil }
            return File(url: u, size: FileSize.of(u), added: added, kind: kind(u.pathExtension))
        }
    }

    static func move(_ files: [File], in folder: URL) -> [Move] {
        let fm = FileManager.default
        return files.compactMap { f in
            let dir = folder.appendingPathComponent(f.kind.rawValue, isDirectory: true)
            guard (try? fm.createDirectory(at: dir, withIntermediateDirectories: true)) != nil else { return nil }
            var to = dir.appendingPathComponent(f.url.lastPathComponent)
            if fm.fileExists(atPath: to.path) {
                let ext = f.url.pathExtension, base = f.url.deletingPathExtension().lastPathComponent
                to = ext.isEmpty ? dir.appendingPathComponent("\(base) \(UUID().uuidString.prefix(4))") : Convert.freeName(dir, base, ext)
            }
            return (try? fm.moveItem(at: f.url, to: to)) == nil ? nil : Move(from: f.url, to: to)
        }
    }

    /// Puts files back, unless something else has taken the place since. Returns what couldn't go back.
    static func undo(_ moves: [Move]) -> [Move] {
        let fm = FileManager.default
        let left = moves.filter { m in
            guard fm.fileExists(atPath: m.to.path) else { return false }       // deleted or moved on by hand: nothing to undo
            return fm.fileExists(atPath: m.from.path) || (try? fm.moveItem(at: m.to, to: m.from)) == nil
        }
        // Take away folders this emptied. rmdir refuses any that still hold something.
        for d in Set(moves.map { $0.to.deletingLastPathComponent() }) {
            try? fm.removeItem(at: d.appendingPathComponent(".DS_Store"))
            rmdir(d.path)
        }
        return left
    }
}

@MainActor @Observable
final class TidyModel {
    static let shared = TidyModel()
    private static let undoKey = "tidy.undo"

    var folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0] { didSet { scan() } }
    var days = 7 { didSet { scan() } }
    var skipped: Set<Tidy.Kind> = []
    private(set) var files: [Tidy.File]?
    private(set) var working = false
    /// Kept across launches, so a tidy from yesterday can still be undone.
    private(set) var last: [Tidy.Move] = (UserDefaults.standard.data(forKey: undoKey)).flatMap { try? JSONDecoder().decode([Tidy.Move].self, from: $0) } ?? [] {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(last), forKey: Self.undoKey) }
    }
    var chosen: [Tidy.File] { (files ?? []).filter { !skipped.contains($0.kind) } }

    func scan() {
        let f = folder, d = days
        Task {
            let found = await Task.detached { Tidy.scan(f, olderThan: d) }.value
            if f == folder, d == days { files = found }
        }
    }
    func tidy() {
        let list = chosen, f = folder
        working = true
        Task {
            let moved = await Task.detached { Tidy.move(list, in: f) }.value
            working = false
            if !moved.isEmpty { last = moved }
            Toast.shared.show(moved.count == list.count ? "Sorted \(moved.count) file\(moved.count == 1 ? "" : "s")" : "Sorted \(moved.count) of \(list.count). The rest couldn't be moved.")
            scan()
        }
    }
    func undo() {
        let m = last
        working = true
        Task {
            let left = await Task.detached { Tidy.undo(m) }.value
            working = false
            last = left
            Toast.shared.show(left.isEmpty ? "Everything is back where it was" : "\(left.count) couldn't go back: another file has that name")
            scan()
        }
    }
}

struct TidyView: View {
    @State private var model = TidyModel.shared

    var body: some View {
        VStack(spacing: 18) {
            HStack(spacing: 14) {
                Picker("Folder", selection: $model.folder) {
                    Text("Downloads").tag(FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0])
                    Text("Desktop").tag(FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0])
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                Text("Files there for").font(.system(size: 12.5)).foregroundStyle(Ink.o(0.65)).fixedSize()
                Picker("Files there for", selection: $model.days) { Text("Any time").tag(0); Text("7 days or more").tag(7); Text("30 days or more").tag(30); Text("90 days or more").tag(90) }
                    .labelsHidden().fixedSize()
                Spacer()
                if !model.last.isEmpty {
                    Button("Undo Last Tidy (\(model.last.count))") { model.undo() }.softButton().disabled(model.working)
                }
            }
            .glassCard(padding: 16)

            ToolCard("What will move", symbol: "folder", accessory: {
                if model.working { ProgressView().controlSize(.small) }
                Button(model.chosen.isEmpty ? "Tidy" : "Tidy \(model.chosen.count) File\(model.chosen.count == 1 ? "" : "s")") { model.tidy() }
                    .accentButton(compact: true).disabled(model.chosen.isEmpty || model.working)
            }) {
                if let files = model.files {
                    if files.isEmpty {
                        Text("Nothing to sort. Loose files here are all newer than that, or there are none.").font(.system(size: 13)).foregroundStyle(Ink.o(0.55)).padding(.vertical, 24)
                    }
                    VStack(spacing: 0) {
                        ForEach(Tidy.Kind.allCases) { k in
                            let own = files.filter { $0.kind == k }
                            if !own.isEmpty { row(k, own) }
                        }
                    }
                    Text("Each kind gets its own folder inside \(model.folder.lastPathComponent). Folders and unfinished downloads stay where they are, and nothing is deleted.")
                        .font(.system(size: 11.5)).foregroundStyle(Ink.o(0.55))
                } else { ProgressView().controlSize(.small).padding(.vertical, 24) }
            }
        }
        .onAppear { model.scan() }
    }

    private func row(_ k: Tidy.Kind, _ own: [Tidy.File]) -> some View {
        HStack(spacing: 12) {
            Toggle(k.rawValue, isOn: Binding(get: { !model.skipped.contains(k) }, set: { if $0 { model.skipped.remove(k) } else { model.skipped.insert(k) } }))
                .labelsHidden().toggleStyle(.checkbox)
            Image(systemName: k.symbol).font(.system(size: 14)).foregroundStyle(ToolID.tidy.tint).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(k.rawValue).font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.c)
                Text(own.sorted { $0.size > $1.size }.prefix(4).map(\.url.lastPathComponent).joined(separator: ", ")).font(.system(size: 11)).foregroundStyle(Ink.o(0.5)).lineLimit(1).truncationMode(.tail)
            }
            Spacer(minLength: 16)
            Text("\(own.count) file\(own.count == 1 ? "" : "s") · \(Fmt.bytes(own.reduce(0) { $0 + $1.size }))").font(.system(size: 12)).monospacedDigit().foregroundStyle(Ink.o(0.6)).fixedSize()
        }
        .padding(.vertical, 9)
        .help(own.map(\.url.lastPathComponent).prefix(30).joined(separator: "\n"))
    }
}
