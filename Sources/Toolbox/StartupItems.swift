import AppKit
import SwiftUI

/// Something that starts by itself: a launch agent (when you log in) or a daemon (when the Mac starts).
struct StartupItem: Identifiable, Hashable {
    enum Kind: Hashable { case mine, everyone, daemon }
    var label: String
    var file: URL
    var kind: Kind
    var program: String?
    var app: URL?              // the app it belongs to, when that can be told
    var missing: Bool          // the program it should start is gone
    var on: Bool
    var automatic = true       // starts by itself, rather than on a schedule or when something asks for it
    var id: URL { file }

    var name: String { app.map { $0.deletingPathExtension().lastPathComponent } ?? StartupScanner.guessName(label) }
}

enum StartupScanner {
    static let folders: [(URL, StartupItem.Kind)] = [
        (URL(fileURLWithPath: NSHomeDirectory() + "/Library/LaunchAgents"), .mine),
        (URL(fileURLWithPath: "/Library/LaunchAgents"), .everyone),
        (URL(fileURLWithPath: "/Library/LaunchDaemons"), .daemon),
    ]

    static func scan() async -> [StartupItem] {
        async let user = Shell.run("/bin/launchctl", ["print-disabled", "gui/\(getuid())"])
        async let system = Shell.run("/bin/launchctl", ["print-disabled", "system"])
        let off = (user: disabled(await user.out), system: disabled(await system.out))
        return folders.flatMap { folder, kind in
            ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.pathExtension == "plist" && !$0.lastPathComponent.hasPrefix("com.apple.") }
                .compactMap { read($0, kind, off: kind == .daemon ? off.system : off.user) }
        }
        .sorted { ($0.missing ? 0 : 1, $0.name.lowercased()) < ($1.missing ? 0 : 1, $1.name.lowercased()) }
    }

    /// Lines look like `"com.example.helper" => disabled` (older systems wrote `=> true`).
    static func disabled(_ out: String) -> Set<String> {
        Set(out.split(separator: "\n").compactMap { line in
            let p = line.components(separatedBy: "=>")
            guard p.count == 2, ["disabled", "true"].contains(p[1].trimmingCharacters(in: .whitespaces)) else { return nil }
            return p[0].trimmingCharacters(in: CharacterSet(charactersIn: " \t\""))
        })
    }

    static func read(_ file: URL, _ kind: StartupItem.Kind, off: Set<String>) -> StartupItem? {
        guard let data = try? Data(contentsOf: file), let d = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let label = d["Label"] as? String else { return nil }
        let program = d["Program"] as? String ?? (d["ProgramArguments"] as? [String])?.first
        let bundled = d["BundleProgram"] != nil
        let missing = !bundled && program.map { $0.hasPrefix("/") && !FileManager.default.fileExists(atPath: $0) } ?? false
        return StartupItem(label: label, file: file, kind: kind, program: program, app: app(program: program, plist: d), missing: missing,
                           on: !off.contains(label) && d["Disabled"] as? Bool != true, automatic: startsByItself(d))
    }

    /// KeepAlive can also be a list of conditions; then macOS starts it whenever they hold.
    static func startsByItself(_ d: [String: Any]) -> Bool {
        d["RunAtLoad"] as? Bool == true || d["KeepAlive"] as? Bool == true || d["KeepAlive"] is [String: Any]
    }

    private static func app(program: String?, plist: [String: Any]) -> URL? {
        if let p = program, let r = p.range(of: ".app/") {
            let u = URL(fileURLWithPath: String(p[..<r.lowerBound]) + ".app")
            if FileManager.default.fileExists(atPath: u.path) { return u }
        }
        let ids = (plist["AssociatedBundleIdentifiers"] as? [String]) ?? (plist["AssociatedBundleIdentifiers"] as? String).map { [$0] } ?? []
        return ids.lazy.compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }.first
    }

    /// "com.google.keystone.agent" → "Google keystone": the maker and the thing, without the reversed-domain noise.
    static func guessName(_ label: String) -> String {
        if label.hasPrefix("homebrew.mxcl.") { return label.dropFirst(14) + " (Homebrew)" }
        // com.github.<owner>.<project>: the project is the useful part.
        let path = label.split(separator: ".")
        if path.count > 3, path[1] == "github" { return path[3].prefix(1).uppercased() + path[3].dropFirst() }
        let noise: Set<String> = ["com", "org", "net", "io", "app", "co", "de", "agent", "daemon", "helper", "plist", "xpc", "launchd"]
        let parts = label.split(separator: ".").map(String.init).filter { !noise.contains($0.lowercased()) && !$0.allSatisfy(\.isNumber) }
        guard let first = parts.first else { return label }
        return ([first.prefix(1).uppercased() + first.dropFirst()] + parts.dropFirst().prefix(1)).joined(separator: " ")
    }

    /// Switches it for good (it survives restarts) and right away. Nothing is deleted.
    static func set(_ i: StartupItem, on: Bool) async -> Bool {
        let domain = i.kind == .daemon ? "system" : "gui/\(getuid())"
        if i.kind == .daemon {
            func q(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
            let target = q("system/\(i.label)")
            return await Shell.runAsAdmin(on ? "launchctl enable \(target); launchctl bootstrap system \(q(i.file.path)) 2>/dev/null; true"
                                             : "launchctl disable \(target); launchctl bootout \(target) 2>/dev/null; true")
        }
        let ok = await Shell.run("/bin/launchctl", [on ? "enable" : "disable", "\(domain)/\(i.label)"]).status == 0
        guard ok else { return false }
        // These two fail harmlessly when it's already running, or already stopped.
        _ = on ? await Shell.run("/bin/launchctl", ["bootstrap", domain, i.file.path]) : await Shell.run("/bin/launchctl", ["bootout", "\(domain)/\(i.label)"])
        return true
    }
}

@MainActor @Observable
final class StartupModel {
    static let shared = StartupModel()
    private(set) var items: [StartupItem]?
    private(set) var busy: Set<URL> = []

    func load() async { items = await StartupScanner.scan() }

    func toggle(_ i: StartupItem, _ on: Bool) {
        busy.insert(i.id)
        Task {
            let ok = await StartupScanner.set(i, on: on)
            await load()
            busy.remove(i.id)
            let now = items?.first { $0.id == i.id }?.on
            if !ok || now != on { Toast.shared.show("\(i.name) wasn't changed") }
            else { Toast.shared.show(on ? "\(i.name) starts by itself again" : "\(i.name) no longer starts by itself") }
        }
    }
}

struct StartupView: View {
    @State private var model = StartupModel.shared

    var body: some View {
        VStack(spacing: 18) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Apps that open when you log in").font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.c)
                    Text("macOS keeps that list itself and only lets you change it there.").font(.system(size: 11.5)).foregroundStyle(Ink.o(0.55))
                }
                Spacer()
                Button("Open Login Items") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")!) }.softButton()
            }
            .glassCard(padding: 18)
            if let items = model.items {
                let gone = items.filter(\.missing)
                if !gone.isEmpty { list("Left behind", "exclamationmark.triangle", gone, "The program these start no longer exists, so they do nothing useful. Switching them off is safe.") }
                list("When you log in", "person.crop.circle", items.filter { !$0.missing && $0.kind != .daemon }, "Small helpers for updates, sync and menu bar items. Switched off, the app itself still works, but it may not update or sync until you open it.")
                list("When the Mac starts", "power", items.filter { !$0.missing && $0.kind == .daemon }, "These run for everyone on this Mac, so changing one asks for an administrator password. VPN, backup and security tools need theirs.")
            } else {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(.vertical, 60)
            }
        }
        .task { await model.load() }
    }

    @ViewBuilder private func list(_ title: String, _ symbol: String, _ items: [StartupItem], _ note: String) -> some View {
        ToolCard(title, symbol: symbol) {
            Text(note).font(.system(size: 12)).foregroundStyle(Ink.o(0.6)).fixedSize(horizontal: false, vertical: true)
            if items.isEmpty { Text("Nothing here.").font(.system(size: 12.5)).foregroundStyle(Ink.o(0.5)) }
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                    HStack(spacing: 12) {
                        Group {
                            if let app = item.app { Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable() }
                            else { Image(systemName: item.missing ? "questionmark.app.dashed" : "gearshape.2").font(.system(size: 16)).foregroundStyle(Ink.o(0.5)) }
                        }
                        .frame(width: 26, height: 26)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.name).font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.c)
                            Text(item.automatic || item.missing ? item.label : "Only runs when needed · " + item.label).font(.system(size: 11)).foregroundStyle(Ink.o(0.5)).lineLimit(1).truncationMode(.middle)
                        }
                        Spacer()
                        if model.busy.contains(item.id) { ProgressView().controlSize(.small) }
                        Toggle(item.name, isOn: Binding(get: { item.on }, set: { model.toggle(item, $0) }))
                            .labelsHidden().toggleStyle(.switch).controlSize(.small).disabled(model.busy.contains(item.id))
                    }
                    .padding(.vertical, 8)
                    .help(item.program ?? item.file.path)
                    .contextMenu { Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.file]) } }
                    if i < items.count - 1 { Divider().opacity(0.3) }
                }
            }
        }
    }
}
