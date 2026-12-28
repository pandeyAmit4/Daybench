import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Sorts loose files in a folder into subfolders by your rules first, then by kind.
/// Shows what will move first, and can put it all back.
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

    /// A user-defined rule evaluated before the built-in kinds.
    /// Matches when every non-empty criterion matches (comma-separated terms within each field match any).
    struct Rule: Codable, Identifiable, Hashable {
        var id = UUID()
        var name: String
        var enabled = true
        /// Comma-separated case-insensitive substrings to look for in the file name (e.g. "invoice, receipt").
        var nameContains = ""
        /// Lowercased file extensions without a leading dot (e.g. ["pdf", "csv"]).
        var extensions: [String] = []
        /// Subfolder name inside the tidied folder (e.g. "Invoices"), or an absolute / "~/" folder path.
        var destination: String

        var parsedNameTerms: [String] {
            nameContains.split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }

        var parsedExtensions: [String] {
            extensions
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")) }
                .filter { !$0.isEmpty }
        }

        var isValid: Bool {
            !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !destination.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && (!parsedNameTerms.isEmpty || !parsedExtensions.isEmpty)
        }

        func matches(fileName: String, ext: String) -> Bool {
            guard enabled, isValid else { return false }
            let terms = parsedNameTerms
            if !terms.isEmpty {
                guard terms.contains(where: { fileName.localizedCaseInsensitiveContains($0) }) else { return false }
            }
            let exts = parsedExtensions
            if !exts.isEmpty {
                let normalized = ext.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
                guard exts.contains(normalized) else { return false }
            }
            return true
        }

        func destinationURL(in folder: URL) -> URL {
            let trimmed = destination.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("/") || trimmed.hasPrefix("~") {
                let expanded = (trimmed as NSString).expandingTildeInPath
                return URL(fileURLWithPath: expanded, isDirectory: true)
            }
            let parts = trimmed.split(separator: "/").filter { $0 != "." && $0 != ".." }.map(String.init)
            return parts.reduce(folder) { $0.appendingPathComponent($1, isDirectory: true) }
        }

        var displayDestination: String {
            let trimmed = destination.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("/") {
                return trimmed.replacingOccurrences(of: NSHomeDirectory(), with: "~")
            }
            return trimmed
        }

        var summary: String {
            var parts: [String] = []
            let terms = parsedNameTerms
            if !terms.isEmpty { parts.append("name has “\(terms.joined(separator: "” or “"))”") }
            let exts = parsedExtensions
            if !exts.isEmpty { parts.append(exts.map { ".\($0)" }.joined(separator: ", ")) }
            return parts.joined(separator: " · ") + " → " + displayDestination
        }

        static func parseExtensions(_ raw: String) -> [String] {
            raw.split(whereSeparator: { $0 == "," || $0 == " " || $0 == ";" })
                .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines).lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")) }
                .filter { !$0.isEmpty }
        }
    }

    enum Bucket: Hashable {
        case rule(UUID)
        case kind(Kind)
    }

    struct File: Hashable {
        var url: URL
        var size: Int64
        var added: Date
        var kind: Kind
        var ruleID: UUID? = nil

        var bucket: Bucket { ruleID.map(Bucket.rule) ?? .kind(kind) }
    }

    struct Move: Codable, Hashable {
        var from: URL
        var to: URL
        /// True only when Tidy itself created the destination folder during this move.
        var createdFolder: Bool? = nil
    }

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
    static func scan(_ folder: URL, olderThan days: Int, rules: [Rule] = [], now: Date = Date()) -> [File] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isPackageKey, .isSymbolicLinkKey, .addedToDirectoryDateKey, .contentModificationDateKey]
        let partial: Set<String> = ["crdownload", "download", "part", "partial", "opdownload", "aria2", "tmp"]
        return ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])) ?? []).compactMap { u in
            guard let v = try? u.resourceValues(forKeys: keys), v.isRegularFile == true, v.isSymbolicLink != true, !partial.contains(u.pathExtension.lowercased()) else { return nil }
            let added = v.addedToDirectoryDate ?? v.contentModificationDate ?? now
            guard now.timeIntervalSince(added) >= Double(days) * 86_400 else { return nil }
            let matched = rules.first { $0.matches(fileName: u.lastPathComponent, ext: u.pathExtension) }
            return File(url: u, size: FileSize.of(u), added: added, kind: kind(u.pathExtension), ruleID: matched?.id)
        }
    }

    static func move(_ files: [File], in folder: URL, rules: [Rule] = []) -> [Move] {
        let fm = FileManager.default
        let byID = Dictionary(uniqueKeysWithValues: rules.map { ($0.id, $0) })
        var createdDirs: Set<URL> = []
        return files.compactMap { f in
            let dir: URL
            if let rid = f.ruleID, let rule = byID[rid] {
                dir = rule.destinationURL(in: folder)
            } else {
                dir = folder.appendingPathComponent(f.kind.rawValue, isDirectory: true)
            }
            let stdDir = dir.standardizedFileURL
            if stdDir == f.url.deletingLastPathComponent().standardizedFileURL { return nil }
            let existed = fm.fileExists(atPath: dir.path)
            if !existed {
                guard (try? fm.createDirectory(at: dir, withIntermediateDirectories: true)) != nil else { return nil }
                createdDirs.insert(stdDir)
            }
            var to = dir.appendingPathComponent(f.url.lastPathComponent)
            if fm.fileExists(atPath: to.path) {
                let ext = f.url.pathExtension, base = f.url.deletingPathExtension().lastPathComponent
                to = ext.isEmpty ? dir.appendingPathComponent("\(base) \(UUID().uuidString.prefix(4))") : Convert.freeName(dir, base, ext)
            }
            return (try? fm.moveItem(at: f.url, to: to)) == nil ? nil : Move(from: f.url, to: to, createdFolder: createdDirs.contains(stdDir))
        }
    }

    /// Puts files back, unless something else has taken the place since. Returns what couldn't go back.
    static func undo(_ moves: [Move]) -> [Move] {
        let fm = FileManager.default
        let left = moves.filter { m in
            guard fm.fileExists(atPath: m.to.path) else { return false }       // deleted or moved on by hand: nothing to undo
            return fm.fileExists(atPath: m.from.path) || (try? fm.moveItem(at: m.to, to: m.from)) == nil
        }
        // Only remove folders that Tidy itself created (never an existing empty folder chosen by a rule).
        let home = URL(fileURLWithPath: NSHomeDirectory()).standardizedFileURL
        let protected: Set<URL> = [
            home,
            home.appendingPathComponent("Desktop").standardizedFileURL,
            home.appendingPathComponent("Downloads").standardizedFileURL,
            home.appendingPathComponent("Documents").standardizedFileURL,
        ]
        let removableDirs: Set<URL> = Set(moves.compactMap { m in
            let dir = m.to.deletingLastPathComponent().standardizedFileURL
            if let created = m.createdFolder {
                return created ? dir : nil
            }
            // Legacy undo records (before createdFolder existed): only clean subfolders directly inside the source folder.
            return dir.deletingLastPathComponent().standardizedFileURL == m.from.deletingLastPathComponent().standardizedFileURL ? dir : nil
        })
        for d in removableDirs where !protected.contains(d) {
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
    private static let rulesKey = "tidy.rules"

    var folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0] { didSet { scan() } }
    var days = 7 { didSet { scan() } }
    var skipped: Set<Tidy.Bucket> = []
    var rules: [Tidy.Rule] = (UserDefaults.standard.data(forKey: rulesKey)).flatMap { try? JSONDecoder().decode([Tidy.Rule].self, from: $0) } ?? [] {
        didSet {
            UserDefaults.standard.set(try? JSONEncoder().encode(rules), forKey: Self.rulesKey)
            scan()
        }
    }
    private(set) var files: [Tidy.File]?
    private(set) var working = false
    /// Kept across launches, so a tidy from yesterday can still be undone.
    private(set) var last: [Tidy.Move] = (UserDefaults.standard.data(forKey: undoKey)).flatMap { try? JSONDecoder().decode([Tidy.Move].self, from: $0) } ?? [] {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(last), forKey: Self.undoKey) }
    }
    var chosen: [Tidy.File] { (files ?? []).filter { !skipped.contains($0.bucket) } }

    func scan() {
        let f = folder, d = days, r = rules
        Task {
            let found = await Task.detached { Tidy.scan(f, olderThan: d, rules: r) }.value
            if f == folder, d == days, r == rules { files = found }
        }
    }

    func tidy() {
        let list = chosen, f = folder, r = rules
        working = true
        Task {
            let moved = await Task.detached { Tidy.move(list, in: f, rules: r) }.value
            working = false
            if !moved.isEmpty { last = moved }
            Toast.shared.show(moved.count == list.count ? "Sorted \(moved.count) file\(moved.count == 1 ? "" : "s")" : "Sorted \(moved.count) of \(list.count). The rest couldn't be moved.")
            scan()
        }
    }

    /// Runs a tidy immediately (used by Shortcuts / App Intents) and returns how many files were moved.
    func tidyNow(folder target: URL, olderThan days: Int) async -> Int {
        let r = rules
        let moved = await Task.detached {
            let found = Tidy.scan(target, olderThan: days, rules: r)
            return Tidy.move(found, in: target, rules: r)
        }.value
        if !moved.isEmpty { last = moved }
        if target == folder { scan() }
        return moved.count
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

    func saveRule(_ rule: Tidy.Rule) {
        if let i = rules.firstIndex(where: { $0.id == rule.id }) {
            rules[i] = rule
        } else {
            rules.append(rule)
        }
    }

    func deleteRule(_ id: UUID) {
        rules.removeAll { $0.id == id }
        skipped.remove(.rule(id))
    }

    func moveRule(_ id: UUID, by offset: Int) {
        guard let i = rules.firstIndex(where: { $0.id == id }) else { return }
        let j = max(0, min(rules.count - 1, i + offset))
        guard i != j else { return }
        rules.swapAt(i, j)
    }

    func toggleRule(_ id: UUID) {
        guard let i = rules.firstIndex(where: { $0.id == id }) else { return }
        rules[i].enabled.toggle()
    }
}

struct TidyView: View {
    @State private var model = TidyModel.shared
    @State private var editingRule: Tidy.Rule?
    @State private var addingRule = false

    var body: some View {
        VStack(spacing: 18) {
            FlowRow(spacing: 12) {
                Picker("Folder", selection: $model.folder) {
                    Text("Downloads").tag(FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0])
                    Text("Desktop").tag(FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0])
                }
                .pickerStyle(.segmented).tint(Theme.current.accentFill).labelsHidden().fixedSize()
                HStack(spacing: 8) {
                    Text("Files there for").font(.system(size: 12.5)).foregroundStyle(Ink.o(0.65)).fixedSize()
                    Picker("Files there for", selection: $model.days) {
                        Text("Any time").tag(0)
                        Text("7 days or more").tag(7)
                        Text("30 days or more").tag(30)
                        Text("90 days or more").tag(90)
                    }
                    .labelsHidden().fixedSize()
                }
                if !model.last.isEmpty {
                    Button("Undo Last Tidy (\(model.last.count))") { model.undo() }.softButton().disabled(model.working)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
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
                        ForEach(model.rules) { r in
                            let own = files.filter { $0.ruleID == r.id }
                            if !own.isEmpty {
                                bucketRow(bucket: .rule(r.id), title: r.name, subtitleTag: "→ \(r.displayDestination)", symbol: "tag.fill", tint: Theme.current.accent, own: own)
                            }
                        }
                        ForEach(Tidy.Kind.allCases) { k in
                            let own = files.filter { $0.ruleID == nil && $0.kind == k }
                            if !own.isEmpty {
                                bucketRow(bucket: .kind(k), title: k.rawValue, subtitleTag: nil, symbol: k.symbol, tint: ToolID.tidy.tint, own: own)
                            }
                        }
                    }
                    Text("Your rules run first, in order; anything else goes into a folder by kind inside \(model.folder.lastPathComponent). Folders and unfinished downloads stay where they are, and nothing is deleted.")
                        .font(.system(size: 11.5)).foregroundStyle(Ink.o(0.55))
                } else { ProgressView().controlSize(.small).padding(.vertical, 24) }
            }

            ToolCard("Your rules", symbol: "slider.horizontal.3", accessory: {
                Button { addingRule = true } label: { Label("Add Rule", systemImage: "plus") }
                    .softButton(compact: true)
            }) {
                if model.rules.isEmpty {
                    Text("Send files matching a name or extension to their own folder — for example, PDFs with “invoice” in the name straight to ~/Documents/Invoices.")
                        .font(.system(size: 12.5)).foregroundStyle(Ink.o(0.55)).fixedSize(horizontal: false, vertical: true)
                } else {
                    VStack(spacing: 6) {
                        ForEach(Array(model.rules.enumerated()), id: \.element.id) { idx, r in
                            ruleRow(r, index: idx)
                        }
                    }
                }
            }
        }
        .onAppear { model.scan() }
        .sheet(isPresented: $addingRule) {
            TidyRuleSheet(rule: nil, folder: model.folder, currentFiles: model.files ?? []) { created in
                model.saveRule(created)
            }
        }
        .sheet(item: $editingRule) { r in
            TidyRuleSheet(rule: r, folder: model.folder, currentFiles: model.files ?? []) { updated in
                model.saveRule(updated)
            }
        }
    }

    private func bucketRow(bucket: Tidy.Bucket, title: String, subtitleTag: String?, symbol: String, tint: Color, own: [Tidy.File]) -> some View {
        HStack(spacing: 12) {
            Toggle(title, isOn: Binding(get: { !model.skipped.contains(bucket) }, set: { if $0 { model.skipped.remove(bucket) } else { model.skipped.insert(bucket) } }))
                .labelsHidden().toggleStyle(.checkbox)
            Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(tint).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.c)
                    if let tag = subtitleTag {
                        Text(tag).font(.system(size: 10.5, weight: .medium)).foregroundStyle(tint)
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(Capsule().fill(tint.opacity(0.14)))
                            .lineLimit(1).truncationMode(.middle)
                    }
                }
                Text(own.sorted { $0.size > $1.size }.prefix(4).map(\.url.lastPathComponent).joined(separator: ", ")).font(.system(size: 11)).foregroundStyle(Ink.o(0.5)).lineLimit(1).truncationMode(.tail)
            }
            Spacer(minLength: 16)
            Text("\(own.count) file\(own.count == 1 ? "" : "s") · \(Fmt.bytes(own.reduce(0) { $0 + $1.size }))").font(.system(size: 12)).monospacedDigit().foregroundStyle(Ink.o(0.6)).fixedSize()
        }
        .padding(.vertical, 9)
        .help(own.map(\.url.lastPathComponent).prefix(30).joined(separator: "\n"))
    }

    private func ruleRow(_ r: Tidy.Rule, index: Int) -> some View {
        HStack(spacing: 12) {
            Toggle("", isOn: Binding(get: { r.enabled }, set: { _ in model.toggleRule(r.id) }))
                .labelsHidden().toggleStyle(.switch).controlSize(.small)
            VStack(alignment: .leading, spacing: 2) {
                Text(r.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(r.enabled ? Ink.c : Ink.o(0.45))
                Text(r.summary).font(.system(size: 11.5)).foregroundStyle(Ink.o(r.enabled ? 0.55 : 0.35)).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 8)
            HStack(spacing: 4) {
                Button { model.moveRule(r.id, by: -1) } label: { Image(systemName: "chevron.up") }
                    .softButton(compact: true).disabled(index == 0).help("Check this rule earlier")
                Button { model.moveRule(r.id, by: 1) } label: { Image(systemName: "chevron.down") }
                    .softButton(compact: true).disabled(index == model.rules.count - 1).help("Check this rule later")
                Button("Edit") { editingRule = r }.softButton(compact: true)
                Button { model.deleteRule(r.id) } label: { Image(systemName: "trash") }
                    .softButton(compact: true).help("Delete rule")
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Ink.o(0.04)))
    }
}

private struct TidyRuleSheet: View {
    var existing: Tidy.Rule?
    var folder: URL
    var currentFiles: [Tidy.File]
    var onSave: (Tidy.Rule) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var nameContains: String
    @State private var extensionsText: String
    @State private var destination: String

    init(rule: Tidy.Rule?, folder: URL, currentFiles: [Tidy.File], onSave: @escaping (Tidy.Rule) -> Void) {
        self.existing = rule
        self.folder = folder
        self.currentFiles = currentFiles
        self.onSave = onSave
        _name = State(initialValue: rule?.name ?? "")
        _nameContains = State(initialValue: rule?.nameContains ?? "")
        _extensionsText = State(initialValue: rule?.extensions.joined(separator: ", ") ?? "")
        _destination = State(initialValue: rule?.destination ?? "")
    }

    private var draft: Tidy.Rule {
        Tidy.Rule(
            id: existing?.id ?? UUID(),
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            enabled: existing?.enabled ?? true,
            nameContains: nameContains.trimmingCharacters(in: .whitespacesAndNewlines),
            extensions: Tidy.Rule.parseExtensions(extensionsText),
            destination: destination.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    private var matchingCount: Int {
        guard draft.isValid else { return 0 }
        return currentFiles.filter { draft.matches(fileName: $0.url.lastPathComponent, ext: $0.url.pathExtension) }.count
    }

    var body: some View {
        let t = Theme.current
        VStack(alignment: .leading, spacing: 16) {
            Text(existing == nil ? "New Tidy Rule" : "Edit Tidy Rule")
                .font(.system(size: 18, weight: .semibold, design: t.numeralDesign))

            VStack(alignment: .leading, spacing: 12) {
                field("Rule name", placeholder: "e.g. Invoices", text: $name)
                field("File name contains (optional, comma-separated)", placeholder: "e.g. invoice, receipt", text: $nameContains)
                field("Extensions (optional, comma-separated)", placeholder: "e.g. pdf, csv", text: $extensionsText)

                VStack(alignment: .leading, spacing: 5) {
                    Text("Move to folder").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        TextField("Subfolder name (e.g. Invoices) or ~/Documents/Invoices", text: $destination)
                            .textFieldStyle(.roundedBorder)
                        Button("Choose…") { pickFolder() }.softButton(compact: true)
                    }
                    Text("Enter a name to create a subfolder inside \(folder.lastPathComponent), or choose any folder on your Mac.")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }

            if draft.isValid {
                Label(
                    matchingCount == 0
                        ? "Matches 0 files in \(folder.lastPathComponent) right now"
                        : "Matches \(matchingCount) file\(matchingCount == 1 ? "" : "s") in \(folder.lastPathComponent) right now",
                    systemImage: matchingCount > 0 ? "checkmark.circle.fill" : "info.circle"
                )
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(matchingCount > 0 ? Category.connect.color : .secondary)
            } else {
                Text("Give the rule a name, a destination folder, and at least a name match or file extension.")
                    .font(.system(size: 11.5)).foregroundStyle(.secondary)
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.softButton(compact: true).keyboardShortcut(.cancelAction)
                Button(existing == nil ? "Add Rule" : "Save") {
                    onSave(draft)
                    dismiss()
                }
                .accentButton(compact: true)
                .disabled(!draft.isValid)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 480)
        .tint(t.accent)
    }

    private func field(_ label: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
            TextField(placeholder, text: text).textFieldStyle(.roundedBorder)
        }
    }

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        destination = url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
    }
}
