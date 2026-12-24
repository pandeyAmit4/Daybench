import SwiftUI
import AppKit

// MARK: - Model

/// Data left in ~/Library by apps that are no longer installed, and caches of installed apps.
/// Conservative on purpose: only folders and files named by an app's bundle ID (com.vendor.app) are
/// considered, Apple's own are never touched, and anything that belongs to an installed app, one of its helpers
/// or another app from the same maker stays. Everything goes to the Trash through the review sheet.
struct LeftoverGroup: Identifiable, Hashable {
    var id: String            // the bundle ID
    var name: String          // best guess at the app's name
    var items: [TrashCandidate]
    /// You still have an app from the same maker. Makers share data between apps under names of their own, so these are only shown.
    var sameMaker: String? = nil
    var size: Int64 { items.reduce(0) { $0 + $1.size } }
}

@MainActor @Observable
final class LeftoversModel {
    private(set) var orphans: [LeftoverGroup] = []
    private(set) var unsure: [LeftoverGroup] = []
    private(set) var caches: [LeftoverGroup] = []
    private(set) var scanning = false
    private(set) var scanned = false

    var orphanTotal: Int64 { orphans.reduce(0) { $0 + $1.size } }
    var cacheTotal: Int64 { caches.reduce(0) { $0 + $1.size } }

    func scan() async {
        guard !scanning else { return }
        scanning = true
        let result = await Task.detached(priority: .userInitiated) { LeftoverScanner.run() }.value
        orphans = result.0.filter { $0.sameMaker == nil }
        unsure = result.0.filter { $0.sameMaker != nil }
        caches = result.1
        scanning = false
        scanned = true
    }
}

enum LeftoverScanner {
    static let folders = ["Application Support", "Caches", "Containers", "Group Containers", "Preferences",
                          "Saved Application State", "Logs", "HTTPStorages", "WebKit", "Cookies", "Application Scripts", "LaunchAgents"]

    static func run() -> ([LeftoverGroup], [LeftoverGroup]) {
        let fm = FileManager.default
        let lib = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library")
        let installed = installedBundleIDs()
        // Compared by com.vendor.product, so a running app's helpers count as running too.
        let running = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier.map { productKey($0.lowercased()) } })

        var orphanItems: [String: [URL]] = [:]
        var cacheItems: [String: [URL]] = [:]
        var inUse = Set<String>()
        for folder in folders {
            let dir = lib.appendingPathComponent(folder)
            for entry in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] {
                guard let id = bundleID(from: entry, folder: folder) else { continue }
                let url = dir.appendingPathComponent(entry)
                // A background job whose program still exists is in use, even when no app matches it
                // (command-line tools, scripts people set up themselves).
                if folder == "LaunchAgents", agentStillWorks(url) { inUse.insert(productKey(id)); continue }
                if belongsToInstalled(id, installed) {
                    if folder == "Caches", !running.contains(productKey(id)) { cacheItems[id, default: []].append(url) }
                } else {
                    orphanItems[id, default: []].append(url)
                }
            }
        }

        orphanItems = orphanItems.filter { !inUse.contains(productKey($0.key)) && !onlySettings($0.value) }

        let makers = Set(installed.map { $0.split(separator: ".").prefix(2).joined(separator: ".") })
        func groups(_ map: [String: [URL]], minSize: Int64, flagMakers: Bool) -> [LeftoverGroup] {
            map.compactMap { id, urls in
                let maker = id.split(separator: ".").prefix(2).joined(separator: ".")
                let shared = flagMakers && makers.contains(maker)
                let items = urls.map { u in
                    TrashCandidate(url: u, size: FileSize.of(u), note: u.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~"),
                                   checked: !shared)
                }
                var g = LeftoverGroup(id: id, name: prettyName(id), items: items.sorted { $0.size > $1.size })
                if shared { g.sameMaker = String(maker.split(separator: ".").last ?? "") }
                return g.size >= minSize ? g : nil
            }
            .sorted { $0.size > $1.size }
        }
        return (groups(orphanItems, minSize: 1, flagMakers: true), groups(cacheItems, minSize: 20 * 1_048_576, flagMakers: false))
    }

    /// A lone settings file takes no space, and is often from a command-line tool or part of macOS that has no app to find.
    static func onlySettings(_ urls: [URL]) -> Bool { urls.allSatisfy { $0.deletingLastPathComponent().lastPathComponent == "Preferences" } }

    /// com.vendor.product.helper → com.vendor.product
    static func productKey(_ id: String) -> String { id.split(separator: ".").prefix(3).joined(separator: ".") }

    /// True unless we can read the job and see that its program is gone. Anything unclear counts as in use.
    static func agentStillWorks(_ plist: URL) -> Bool {
        guard let d = NSDictionary(contentsOf: plist) else { return true }
        guard let program = (d["Program"] as? String) ?? (d["ProgramArguments"] as? [String])?.first else { return true }
        guard program.hasPrefix("/") else { return true }
        return FileManager.default.fileExists(atPath: program)
    }

    /// "com.vendor.App", "com.vendor.App.plist", "com.vendor.App.savedState", "TEAMID.com.vendor.group" → the bundle ID.
    static func bundleID(from entry: String, folder: String) -> String? {
        var s = entry
        for suffix in [".plist", ".savedState", ".binarycookies"] where s.hasSuffix(suffix) { s.removeLast(suffix.count) }
        var parts = s.split(separator: ".").map(String.init)
        // Group containers start with a 10-character team ID, or "group.".
        if folder == "Group Containers" {
            if let f = parts.first, f.count == 10, f == f.uppercased() { parts.removeFirst() }
            if parts.first == "group" { parts.removeFirst() }
        }
        guard parts.count >= 3, let tld = parts.first?.lowercased(),
              ["com", "org", "net", "io", "app", "dev", "co", "me", "us", "de", "uk", "info", "tv", "so", "ai"].contains(tld) else { return nil }
        let id = parts.joined(separator: ".").lowercased()
        // Never Apple's, and never Daybench's own.
        if id.hasPrefix("com.apple.") || id.hasPrefix("org.cups.") || id.hasPrefix("app.daybench.") || id.hasPrefix("app.orbit.") { return nil }
        return id
    }

    /// Every bundle ID of an installed app, plus the IDs of the apps and helpers inside them.
    static func installedBundleIDs() -> Set<String> {
        let fm = FileManager.default
        var ids = Set<String>()
        // Apps two levels deep too: vendors often install into a folder (/Applications/Cisco/…, ~/Library/Application Support/Figma/…).
        let roots = ["/Applications", NSHomeDirectory() + "/Applications", "/System/Applications", "/Library/Application Support",
                     NSHomeDirectory() + "/Library/Application Support", "/Library/Google", NSHomeDirectory() + "/Library/Google"]
        var bundles: [URL] = []
        for root in roots {
            let base = URL(fileURLWithPath: root)
            for name in (try? fm.contentsOfDirectory(atPath: root)) ?? [] {
                let u = base.appendingPathComponent(name)
                if name.hasSuffix(".app") { bundles.append(u); continue }
                for inner in (try? fm.contentsOfDirectory(atPath: u.path)) ?? [] {
                    let v = u.appendingPathComponent(inner)
                    if inner.hasSuffix(".app") || inner.hasSuffix(".bundle") { bundles.append(v); continue }
                    for deeper in (try? fm.contentsOfDirectory(atPath: v.path)) ?? [] where deeper.hasSuffix(".app") || deeper.hasSuffix(".bundle") {
                        bundles.append(v.appendingPathComponent(deeper))
                    }
                }
            }
        }
        for url in bundles {
            if let id = Bundle(url: url)?.bundleIdentifier { ids.insert(id.lowercased()) }
            // Helpers, login items and extensions inside the bundle.
            for sub in ["Contents/Library/LoginItems", "Contents/PlugIns", "Contents/Frameworks", "Contents/Helpers", "Contents/Library/LaunchServices"] {
                for inner in (try? fm.contentsOfDirectory(atPath: url.appendingPathComponent(sub).path)) ?? [] {
                    if let id = Bundle(url: url.appendingPathComponent(sub).appendingPathComponent(inner))?.bundleIdentifier { ids.insert(id.lowercased()) }
                }
            }
        }
        ids.formUnion(nestedBundleIDs())
        for app in NSWorkspace.shared.runningApplications { if let id = app.bundleIdentifier { ids.insert(id.lowercased()) } }
        return ids
    }

    /// Apps, extensions and services at any depth. Some sit far inside another app, such as the sign-in service in
    /// Microsoft's Company Portal, and keep their data under an ID of their own.
    static func nestedBundleIDs(_ roots: [String] = ["/Applications", NSHomeDirectory() + "/Applications", "/Library", NSHomeDirectory() + "/Library/Application Support",
                                                     NSHomeDirectory() + "/Library/Google", "/opt/homebrew/Cellar", "/opt/homebrew/Caskroom", "/usr/local"]) -> Set<String> {
        let kinds = ["app", "appex", "xpc", "systemextension", "prefPane", "saver", "qlgenerator", "component", "plugin"].flatMap { ["-o", "-name", "*." + $0] }.dropFirst()
        // Folders that are large and never hold an app.
        let skipped = ["-path", "/Library/Developer"] + ["node_modules", "*.lproj", "Headers", "_CodeSignature"].flatMap { ["-o", "-name", $0] }
        let places = roots.filter { FileManager.default.fileExists(atPath: $0) }
        nonisolated(unsafe) var found = [Set<String>](repeating: [], count: places.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: places.count) { i in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/find")
            p.arguments = [places[i], "("] + skipped + [")", "-prune", "-o", "-type", "d", "("] + kinds + [")", "-print0"]
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { return }
            let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            p.waitUntilExit()
            let ids = Set(out.split(separator: "\0").compactMap {
                (NSDictionary(contentsOfFile: $0 + "/Contents/Info.plist")?["CFBundleIdentifier"] as? String)?.lowercased()
            })
            lock.withLock { found[i] = ids }
        }
        return found.reduce(into: Set()) { $0.formUnion($1) }
    }

    /// Kept when any installed app's ID and this one share the first three parts (com.vendor.product),
    /// so helpers, extensions and shared groups of installed apps are never offered.
    static func belongsToInstalled(_ id: String, _ installed: Set<String>) -> Bool {
        if installed.contains(id) { return true }
        if NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) != nil { return true }
        let key = productKey(id)
        return installed.contains { $0 == key || $0.hasPrefix(key + ".") || id.hasPrefix($0 + ".") }
    }

    static func prettyName(_ id: String) -> String {
        let parts = id.split(separator: ".").map(String.init)
        let product = parts.count >= 3 ? parts[2...].joined(separator: " ") : id
        let vendor = parts.count >= 2 ? parts[1] : ""
        let name = product.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
        func cap(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
        // "com.raycast.macos" is Raycast, not "Macos".
        if ["macos", "mac", "app", "desktop", "client", "osx"].contains(name) { return cap(vendor) }
        return "\(cap(name)) (\(cap(vendor)))"
    }
}

// MARK: - View

struct LeftoversView: View {
    @State private var model = CleanerStore.shared.leftovers
    @State private var review: (String, [TrashCandidate])?
    @State private var picks: Set<String> = []

    var body: some View {
        let picked = (model.orphans.map { ("left " + $0.id, $0) } + model.caches.map { ("cache " + $0.id, $0) }).filter { picks.contains($0.0) }.map(\.1)
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 28) {
                    BigStat(value: Fmt.bytes(model.orphanTotal), caption: "Left by removed apps")
                    BigStat(value: Fmt.bytes(model.cacheTotal), caption: "Caches of installed apps")
                    Spacer()
                    Button { Task { await model.scan() } } label: {
                        Label(model.scanning ? "Scanning…" : "Scan Again", systemImage: "arrow.clockwise")
                    }
                    .softButton(compact: true).disabled(model.scanning)
                }
                .glassCard()

                section(title: "Left behind by apps you've removed",
                        blurb: "Settings, data and caches named after an app Daybench can't find on this Mac. This can include documents saved inside an app, so look before you remove. Apple's own files are never listed.",
                        kind: "left", groups: model.orphans, empty: "Nothing left behind. Nice and tidy.")

                if !model.unsure.isEmpty {
                    section(title: "Possibly still in use",
                            blurb: "Daybench can't find an app with these exact names, but you still have another app from the same maker, and it may need them. So they can't be removed here.",
                            kind: "unsure", groups: model.unsure, empty: "", removable: false)
                }

                section(title: "Caches of installed apps",
                        blurb: "Apps rebuild these when needed, so clearing them is safe, though the app may be slower the first time. Apps that are running are skipped.",
                        kind: "cache", groups: model.caches, empty: "No caches over 20 MB.")
            }
            .padding(.bottom, 2)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            PickBar(count: picked.count, size: picked.reduce(0) { $0 + $1.size }, clear: { picks = [] }) {
                review = ("Remove \(picked.count) item\(picked.count == 1 ? "" : "s")", picked.flatMap(\.items))
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .sheet(isPresented: Binding(get: { review != nil }, set: { if !$0 { review = nil } })) {
            if let review {
                TrashReviewSheet(title: review.0,
                                 detail: "Everything here goes to the Trash, so you can put it back. Untick anything you want to keep.",
                                 items: review.1) { moved, failed in
                    picks = []
                    Toast.shared.show(failed.isEmpty ? "Moved \(moved) items to the Trash" : "Moved \(moved); \(failed.count) couldn't be moved")
                    Task { await model.scan() }
                }
            }
        }
    }

    private func section(title: String, blurb: String, kind: String, groups: [LeftoverGroup], empty: String, removable: Bool = true) -> some View {
        ToolCard(title, symbol: "shippingbox", accessory: {
            HStack(spacing: 10) {
                if removable { PickAll(ids: groups.map { "\(kind) \($0.id)" }, picks: $picks) }
            }
        }) {
            Text(blurb).font(.system(size: 11.5)).foregroundStyle(Ink.o(0.5)).fixedSize(horizontal: false, vertical: true)
            if model.scanning && !model.scanned {
                ProgressView().frame(maxWidth: .infinity).padding(20)
            } else if groups.isEmpty {
                Text(empty).font(.system(size: 12.5)).foregroundStyle(Ink.o(0.55)).padding(.vertical, 6)
            }
            VStack(spacing: 4) {
                ForEach(groups) { g in
                    HStack(spacing: 12) {
                        if removable { PickBox(id: "\(kind) \(g.id)", name: g.name, picks: $picks) }
                        Image(systemName: "app.dashed").font(.system(size: 16)).foregroundStyle(Ink.o(0.45)).frame(width: 26)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(g.name).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                            Text("\(g.id) · \(g.items.count) item\(g.items.count == 1 ? "" : "s")")
                                .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(Ink.o(0.45)).lineLimit(1)
                        }
                        Spacer()
                        Text(Fmt.bytes(g.size)).font(.system(size: 12, weight: .medium)).monospacedDigit().foregroundStyle(Ink.o(0.7))
                        Button { NSWorkspace.shared.activateFileViewerSelecting(g.items.map(\.url)) } label: { Image(systemName: "magnifyingglass") }
                            .buttonStyle(.plain).foregroundStyle(Ink.o(0.5)).help("Show in Finder")
                        if removable {
                            Button("Remove…") { review = ("Remove \(g.name)", g.items) }.softButton(compact: true)
                        }
                    }
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Ink.o(0.035)))
                }
            }
        }
    }
}
