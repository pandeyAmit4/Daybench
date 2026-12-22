import AppKit
import SwiftUI

/// Asks GitHub once a day whether there's a newer Daybench. This is the only connection the app opens by itself.
/// The request says "Daybench" and nothing else: no version, no language, no identifier. It never downloads or installs anything.
@MainActor @Observable
final class UpdateStore {
    static let shared = UpdateStore()
    static let page = URL(string: "https://github.com/pandeyAmit4/Daybench/releases/latest")!
    private static let feed = URL(string: "https://api.github.com/repos/pandeyAmit4/Daybench/releases/latest")!

    enum Result { case none, checking, current, failed }

    var enabled = UserDefaults.standard.object(forKey: "updates.on") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(enabled, forKey: "updates.on")
            enabled ? start() : stop()
        }
    }
    /// The newer version, when there is one.
    private(set) var available: String?
    private(set) var result = Result.none
    private var timer: Timer?

    static var installed: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }

    func start() {
        guard enabled, timer == nil else { return }
        // What the last check found, so the note is still there after a restart.
        if let v = UserDefaults.standard.string(forKey: "updates.latest"), Self.isNewer(v, than: Self.installed) { available = v }
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { _ in
            MainActor.assumeIsolated { UpdateStore.shared.checkIfDue() }
        }
        timer?.tolerance = 600
        DispatchQueue.main.asyncAfter(deadline: .now() + 45) { self.checkIfDue() }
    }

    private func stop() { timer?.invalidate(); timer = nil; available = nil; result = .none }

    private func checkIfDue() {
        let last = UserDefaults.standard.object(forKey: "updates.checked") as? Date ?? .distantPast
        guard enabled, abs(Date().timeIntervalSince(last)) > 86_400 else { return }
        Task { await check(asked: false) }
    }

    func check(asked: Bool = true) async {
        guard result != .checking else { return }
        result = .checking
        let found = await Self.latest()
        // Switched off while it was asking.
        guard asked || enabled else { result = .none; return }
        guard let found else { result = .failed; return }
        let d = UserDefaults.standard
        d.set(Date(), forKey: "updates.checked")
        d.set(found, forKey: "updates.latest")
        result = .current
        available = Self.isNewer(found, than: Self.installed) ? found : nil
        // One card per version. The note in the sidebar stays.
        if let v = available, enabled, d.string(forKey: "updates.told") != v {
            d.set(v, forKey: "updates.told")
            NudgeCenter.shared.post(Nudge(kind: .info, title: "Daybench \(v) is out", body: "You have \(Self.installed). See what's new and download it from GitHub.",
                                          actions: [.init(id: "open.update", title: "See what's new", primary: true)]), systemID: "update")
        }
    }

    func openPage() { NSWorkspace.shared.open(Self.page) }

    private static func latest() async -> String? {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.waitsForConnectivity = false
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        var r = URLRequest(url: feed)
        r.setValue("Daybench", forHTTPHeaderField: "User-Agent")
        r.setValue("en", forHTTPHeaderField: "Accept-Language")
        guard let (data, response) = try? await session.data(for: r), (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return version(in: data)
    }

    /// Takes only a plain version number from the answer, so nothing else in it can reach the screen.
    nonisolated static func version(in data: Data) -> String? {
        guard let tag = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["tag_name"] as? String,
              tag.range(of: #"^v?\d{1,4}(\.\d{1,4}){0,3}$"#, options: .regularExpression) != nil else { return nil }
        return tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
    }

    nonisolated static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }
}

/// A quiet line in the sidebar while a newer version is waiting.
struct UpdateNote: View {
    @State private var updates = UpdateStore.shared
    var body: some View {
        if let v = updates.available {
            Button { updates.openPage() } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.down.circle.fill").foregroundStyle(Theme.current.accent)
                    Text("Version \(v) is out").font(.system(size: 12, weight: .medium))
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12).padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pillSurface()
            .help("Opens the download page on GitHub")
        }
    }
}

struct UpdateSettings: View {
    @State private var updates = UpdateStore.shared
    var body: some View {
        SettingsSection(title: "Updates", footer: "Asks GitHub for the newest version number once a day. Nothing about you or your Mac is sent, and Daybench never installs anything by itself.") {
            SettingsRow(symbol: "arrow.down.circle.fill", tint: Theme.hex(0x0A84FF), title: "Tell me about new versions", subtitle: status, divider: false) {
                HStack(spacing: 10) {
                    if updates.available != nil {
                        Button("Download…") { updates.openPage() }.accentButton(compact: true)
                    } else {
                        Button("Check Now") { Task { await updates.check() } }.softButton(compact: true).disabled(updates.result == .checking)
                    }
                    Toggle("Tell me about new versions", isOn: $updates.enabled).labelsHidden().toggleStyle(.switch)
                }
            }
        }
    }

    private var status: String {
        if let v = updates.available { return "Version \(v) is out. You have \(UpdateStore.installed)." }
        switch updates.result {
        case .checking: return "Checking…"
        case .current: return "You have the newest version."
        case .failed: return "Couldn't reach GitHub. Try again later."
        case .none: return "You have version \(UpdateStore.installed)."
        }
    }
}
