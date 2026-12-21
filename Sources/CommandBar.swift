import SwiftUI
import AppKit
import Carbon.HIToolbox

// MARK: - Commands

struct BarCommand: Identifiable {
    var id: String
    var title: String
    var subtitle: String
    var symbol: String
    var tint: Color
    var keywords: String = ""
    var run: @MainActor () -> Void
}

@MainActor
enum CommandCatalog {
    static func all() -> [BarCommand] {
        var c: [BarCommand] = []
        let store = UsageStore.shared
        let accent = Theme.current.accent

        func page(_ title: String, _ mode: UsageStore.Mode, _ symbol: String) {
            c.append(BarCommand(id: "page.\(title)", title: "Open \(title)", subtitle: "Daybench", symbol: symbol, tint: accent, keywords: "go show view") {
                NudgeCenter.openMain?(); store.mode = mode
            })
        }
        page("Today", .day, "sun.max")
        page("Week", .week, "chart.bar")
        page("AI & Code", .stack, "sparkles")
        page("Focus", .tools, "scope")
        page("Wellness", .wellness, "figure.cooldown")
        c.append(BarCommand(id: "settings", title: "Settings", subtitle: "Daybench", symbol: "gearshape", tint: .gray, keywords: "preferences options permissions") {
            NudgeCenter.openMain?(); store.openSettings()
        })

        // Keep awake
        for (label, secs) in KeepAwake.durations {
            c.append(BarCommand(id: "awake.\(Int(secs))", title: "Keep awake for \(label)", subtitle: "Keep Awake", symbol: "cup.and.heat.waves.fill",
                                tint: ToolID.keepAwake.tint, keywords: "caffeinate sleep") {
                KeepAwake.shared.stopForRestart(); KeepAwake.shared.start(seconds: secs)
                Toast.shared.show("Staying awake for \(label)")
            })
        }
        c.append(BarCommand(id: "awake.on", title: "Keep awake until I turn it off", subtitle: "Keep Awake", symbol: "cup.and.heat.waves.fill",
                            tint: ToolID.keepAwake.tint, keywords: "caffeinate sleep forever") {
            KeepAwake.shared.start(seconds: nil); Toast.shared.show("Staying awake")
        })
        if KeepAwake.shared.isOn {
            c.append(BarCommand(id: "awake.off", title: "Let Mac sleep", subtitle: "Keep Awake", symbol: "moon.zzz", tint: ToolID.keepAwake.tint, keywords: "stop awake") {
                KeepAwake.shared.stop(); Toast.shared.show("Mac sleeps normally again")
            })
        }

        // Focus and wellness
        for m in [25, 50, 90] {
            c.append(BarCommand(id: "focus.\(m)", title: "Start a \(m)-minute focus session", subtitle: "Focus", symbol: "scope", tint: accent, keywords: "pomodoro deep work") {
                ToolsStore.shared.startSession(minutes: m)
            })
        }
        if ToolsStore.shared.session != nil {
            c.append(BarCommand(id: "focus.end", title: "End focus session", subtitle: "Focus", symbol: "stop.circle", tint: accent) {
                ToolsStore.shared.finishSession(completed: false)
            })
        }
        c.append(BarCommand(id: "water", title: "Log a glass of water", subtitle: "Wellness", symbol: "drop.fill", tint: Theme.current.water, keywords: "drink hydrate") {
            WellnessStore.shared.logGlass()
        })
        c.append(BarCommand(id: "stretch", title: "Start a stretch break", subtitle: "Wellness", symbol: "figure.flexibility", tint: Category.connect.color, keywords: "move break") {
            WellnessStore.shared.startRoutine(WellnessStore.shared.suggestion().0)
        })

        // Screen and clipboard
        c.append(BarCommand(id: "grab", title: "Grab text from screen", subtitle: "Text Grab", symbol: "text.viewfinder", tint: ToolID.textGrab.tint, keywords: "ocr copy") {
            TextGrabModel.shared.grabFromScreen()
        })
        c.append(BarCommand(id: "color", title: "Pick a color on screen", subtitle: "Color Picker", symbol: "eyedropper.halffull", tint: ToolID.colorPicker.tint, keywords: "hex eyedropper") {
            ColorPickerModel.shared.pick()
        })
        c.append(BarCommand(id: "eject", title: "Eject all disks", subtitle: "Disks", symbol: "eject.fill", tint: ToolID.disks.tint, keywords: "unmount usb drive") {
            Task {
                var ok = 0, busy: [String] = []
                for d in MountedDisk.list() {
                    // Off the main thread: a slow network share can take a long time to answer.
                    do { try await FileManager.default.unmountVolume(at: d.url, options: [.allPartitionsAndEjectDisk, .withoutUI]); ok += 1 }
                    catch { busy.append(d.name) }
                }
                Toast.shared.show(!busy.isEmpty ? "\(busy.joined(separator: ", ")) in use. Open Disks to see by what." : ok == 0 ? "No disks to eject" : "Ejected \(ok) disk\(ok == 1 ? "" : "s")")
            }
        })

        c.append(BarCommand(id: "clip.paste", title: "Paste from clipboard history", subtitle: "Clipboard", symbol: "list.clipboard.fill", tint: ToolID.clipboard.tint, keywords: "copied old maccy") {
            ClipBar.shared.show()
        })

        // Windows and sound
        for s in Snap.allCases {
            c.append(BarCommand(id: "win.\(s.rawValue)", title: s.command, subtitle: "Windows", symbol: s.symbol, tint: ToolID.windows.tint, keywords: "window snap tile move resize half") {
                WindowSnapper.shared.apply(s)
            })
        }
        for d in AudioDevices.list() {
            for side in AudioDevices.Side.allCases where d.has(side) {
                c.append(BarCommand(id: "sound.\(side.rawValue).\(d.uid)", title: "\(side == .output ? "Play sound through" : "Use the microphone of") \(d.name)", subtitle: "Sound",
                                    symbol: d.symbol(side), tint: ToolID.sound.tint, keywords: "audio speaker headphones mic \(side.rawValue) switch") {
                    AudioModel.shared.choose(d, side)
                    Toast.shared.show(side == .output ? "Sound plays through \(d.name)" : "Using \(d.name)")
                })
            }
        }

        // Fixes
        c.append(BarCommand(id: "fix.finder", title: "Restart Finder", subtitle: "Quick Fixes", symbol: "folder", tint: ToolID.quickFixes.tint, keywords: "frozen") {
            Task { _ = await Shell.run("/usr/bin/killall", ["Finder"]); Toast.shared.show("Finder restarted") }
        })
        c.append(BarCommand(id: "fix.dock", title: "Restart the Dock", subtitle: "Quick Fixes", symbol: "dock.rectangle", tint: ToolID.quickFixes.tint, keywords: "stuck") {
            Task { _ = await Shell.run("/usr/bin/killall", ["Dock"]); Toast.shared.show("Dock restarted") }
        })
        c.append(BarCommand(id: "fix.dns", title: "Flush DNS", subtitle: "Quick Fixes · asks for your password", symbol: "network", tint: ToolID.quickFixes.tint, keywords: "internet sites not loading") {
            Task { let ok = await Shell.runAsAdmin("dscacheutil -flushcache; killall -HUP mDNSResponder"); Toast.shared.show(ok ? "DNS cache cleared" : "DNS flush cancelled") }
        })

        // Music
        c.append(BarCommand(id: "music", title: SoundPlayer.shared.isPlaying ? "Pause music" : "Play music", subtitle: SoundPlayer.shared.track.title,
                            symbol: SoundPlayer.shared.isPlaying ? "pause.fill" : "music.note", tint: Theme.hex(0xFF9F43), keywords: "sound ambient focus") {
            SoundPlayer.shared.toggle()
        })
        for s in Soundscape.allCases {
            c.append(BarCommand(id: "music.\(s.rawValue)", title: "Play \(s.title)", subtitle: "Music", symbol: s.symbol, tint: Theme.hex(0xFF9F43), keywords: "sound") {
                SoundPlayer.shared.play(s)
            })
        }

        // Week wrapped
        c.append(BarCommand(id: "wrapped", title: "Show my week, wrapped", subtitle: "Shareable card", symbol: "gift", tint: Theme.hex(0xFF7A9A), keywords: "share summary recap") {
            NudgeCenter.openMain?(); store.mode = .week; store.showWrapped = true
        })

        // Every tool
        for t in ToolID.allCases {
            c.append(BarCommand(id: "tool.\(t.rawValue)", title: t.name, subtitle: t.blurb, symbol: t.symbol, tint: t.tint, keywords: t.keywords) {
                NudgeCenter.openMain?(); ToolboxStore.shared.show(t)
            })
        }
        return c
    }

    /// Commands that take a value straight from what you typed: "kill port 3000", "awake 45m", "focus 40".
    static func parsed(_ q: String) -> [BarCommand] {
        let words = q.lowercased().split(separator: " ").map(String.init)
        guard let last = words.last else { return [] }
        var out: [BarCommand] = []
        if let v = Calc.evaluate(q) {
            let text = Calc.text(v)
            out.append(BarCommand(id: "calc", title: "= \(text)", subtitle: "↩ copies it", symbol: "equal", tint: .gray) { Pasteboard.copy(Calc.plain(v), toast: "\(text) copied") })
        }
        if words.contains("port") || words.first == "kill", let port = Int(last), (1...65_535).contains(port) {
            out.append(BarCommand(id: "port.\(port)", title: "Stop what's running on port \(port)", subtitle: "Ports", symbol: "xmark.octagon",
                                  tint: ToolID.ports.tint) {
                Task {
                    let pids = await Shell.run("/usr/sbin/lsof", ["-nP", "-t", "-iTCP:\(port)", "-sTCP:LISTEN"]).out
                        .split(separator: "\n").compactMap { pid_t($0) }
                    if pids.isEmpty { Toast.shared.show("Nothing is listening on port \(port)"); return }
                    let names = pids.map { NSRunningApplication(processIdentifier: $0)?.localizedName ?? "process \($0)" }.joined(separator: ", ")
                    for p in pids { kill(p, SIGTERM) }
                    // Look again rather than assume: it may ignore the request or belong to the system.
                    try? await Task.sleep(for: .seconds(1))
                    let left = await Shell.run("/usr/sbin/lsof", ["-nP", "-t", "-iTCP:\(port)", "-sTCP:LISTEN"]).out
                    Toast.shared.show(left.isEmpty ? "Stopped \(names). Port \(port) is free." : "Port \(port) is still in use. Open Ports to force it.")
                }
            })
        }
        if let mins = minutes(last), words.contains(where: { ["awake", "caffeinate", "keep"].contains($0) }) {
            out.append(BarCommand(id: "awake.custom", title: "Keep awake for \(Fmt.duration(TimeInterval(mins * 60)))", subtitle: "Keep Awake",
                                  symbol: "cup.and.heat.waves.fill", tint: ToolID.keepAwake.tint) {
                KeepAwake.shared.stopForRestart(); KeepAwake.shared.start(seconds: TimeInterval(mins * 60))
                Toast.shared.show("Staying awake for \(Fmt.duration(TimeInterval(mins * 60)))")
            })
        }
        if let mins = minutes(last), words.contains(where: { ["focus", "pomodoro"].contains($0) }) {
            out.append(BarCommand(id: "focus.custom", title: "Start a \(mins)-minute focus session", subtitle: "Focus", symbol: "scope",
                                  tint: Theme.current.accent) { ToolsStore.shared.startSession(minutes: mins) })
        }
        return out
    }

    /// "45", "45m", "2h", "1h30" → minutes.
    private static func minutes(_ s: String) -> Int? {
        if let n = Int(s) { return n > 0 && n <= 24 * 60 ? n : nil }
        let h = s.split(separator: "h", omittingEmptySubsequences: false)
        if h.count == 2, let hours = Int(h[0]) {
            let rest = h[1].replacingOccurrences(of: "m", with: "")
            return hours * 60 + (Int(rest) ?? 0)
        }
        if s.hasSuffix("m"), let m = Int(s.dropLast()) { return m }
        return nil
    }

    private static let recentKey = "commandBar.recent"
    private static let starters = ["clip.paste", "grab", "awake.3600", "focus.25", "color", "page.AI & Code", "music", "win.left", "settings"]
    static var recentIDs: [String] { UserDefaults.standard.stringArray(forKey: recentKey) ?? [] }
    static func ran(_ c: BarCommand) {
        UserDefaults.standard.set(Array(([c.id] + recentIDs.filter { $0 != c.id }).prefix(5)), forKey: recentKey)
    }

    /// Simple ranking: all words must appear; earlier and title matches score higher.
    static func search(_ q: String, in all: [BarCommand]) -> [BarCommand] {
        let query = q.trimmingCharacters(in: .whitespaces).lowercased()
        let extra = parsed(query)
        guard !query.isEmpty else {
            // What you ran lately, then a few places to start.
            let recent = recentIDs.compactMap { id in all.first { $0.id == id } }
            let start = starters.compactMap { id in all.first { $0.id == id } }.filter { c in !recent.contains { $0.id == c.id } }
            return Array((recent + start).prefix(9))
        }
        let words = query.split(separator: " ").map(String.init)
        let scored: [(BarCommand, Int)] = all.compactMap { c in
            let title = c.title.lowercased()
            let hay = "\(title) \(c.subtitle.lowercased()) \(c.keywords)"
            guard words.allSatisfy({ hay.contains($0) }) else { return nil }
            var s = 0
            if title.hasPrefix(query) { s += 100 }
            if title.contains(query) { s += 50 }
            s += words.filter { title.contains($0) }.count * 10
            s -= title.count / 10
            return (c, s)
        }
        return extra + scored.sorted { $0.1 > $1.1 }.map(\.0)
    }
}

// MARK: - Panel

/// A bar that floats over whatever app you're in, like Spotlight. The command bar and the clipboard picker are both one of these.
@MainActor
class FloatingBar {
    private var panel: KeyPanel?
    private let size: NSSize
    init(size: NSSize) { self.size = size }

    var isOpen: Bool { panel?.isVisible == true }
    func content() -> AnyView { AnyView(EmptyView()) }
    /// ⌘1 to ⌘9, by where the key sits, so it works on keyboards that need ⇧ for digits.
    func pressed(digit: Int) -> Bool { false }

    func toggle() { isOpen ? close() : show() }

    func show() {
        let p = panel ?? makePanel()
        panel = p
        p.contentView = NSHostingView(rootView: content()
            .environment(UsageStore.shared)
            .preferredColorScheme(Theme.current.isLight ? .light : .dark))
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let vf = screen?.visibleFrame {
            p.setFrame(NSRect(x: vf.midX - size.width / 2, y: vf.maxY - vf.height * 0.22 - size.height, width: size.width, height: size.height), display: true)
        }
        // A non-activating panel takes the keyboard while the app you're in stays in front, like Spotlight.
        // Don't activate Daybench here: focus would then have to be handed back afterwards.
        p.orderFrontRegardless()
        p.makeKey()
    }

    func close() { panel?.orderOut(nil) }

    private func makePanel() -> KeyPanel {
        let p = KeyPanel(contentRect: .zero, styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView], backing: .buffered, defer: false)
        p.titleVisibility = .hidden
        p.titlebarAppearsTransparent = true
        p.isMovableByWindowBackground = true
        p.level = .floating
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.standardWindowButton(.closeButton)?.isHidden = true
        p.standardWindowButton(.miniaturizeButton)?.isHidden = true
        p.standardWindowButton(.zoomButton)?.isHidden = true
        p.onDigit = { [weak self] in self?.pressed(digit: $0) ?? false }
        NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: p, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
        return p
    }
}

private final class KeyPanel: NSPanel {
    var onDigit: ((Int) -> Bool)?
    private static let digits = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
    override var canBecomeKey: Bool { true }
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        if e.modifierFlags.intersection([.command, .option, .control, .shift]) == .command,
           let i = Self.digits.firstIndex(of: Int(e.keyCode)), onDigit?(i + 1) == true { return true }
        return super.performKeyEquivalent(with: e)
    }
}

final class CommandBar: FloatingBar {
    static let shared = CommandBar(size: NSSize(width: 660, height: 420))
    override func content() -> AnyView { AnyView(CommandBarView { self.close() }) }
}

struct CommandBarView: View {
    var close: () -> Void
    @State private var query = ""
    @State private var selection = 0
    /// Set by the arrow keys only: scrolling for the mouse would slide new rows under the pointer.
    @State private var scrollTo = 0
    @State private var lastMouse = NSEvent.mouseLocation
    @State private var all = CommandCatalog.all()
    @FocusState private var focused: Bool

    var body: some View {
        let t = Theme.current
        let results = Array(CommandCatalog.search(query, in: all).prefix(9))
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "command").font(.system(size: 18, weight: .semibold)).foregroundStyle(t.accent)
                TextField("Type a command: keep awake 2h, 18% of 240, kill port 3000…", text: $query)
                    .textFieldStyle(.plain).font(.system(size: 19))
                    .focused($focused)
                    .onSubmit { run(results) }
                    .onChange(of: query) { selection = 0; scrollTo = 0 }
                    .onKeyPress(.downArrow) { selection = min(max(0, results.count - 1), selection + 1); scrollTo = selection; return .handled }
                    .onKeyPress(.upArrow) { selection = max(0, selection - 1); scrollTo = selection; return .handled }
                Text("esc").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Ink.o(0.4))
                    .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().strokeBorder(Ink.o(0.15)))
            }
            .padding(.horizontal, 20).padding(.vertical, 16)
            Divider().opacity(0.4)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(Array(results.enumerated()), id: \.element.id) { i, c in
                            row(c, on: i == selection).id(i)
                                .onTapGesture { selection = i; run(results) }
                                .onHover { inside in
                                    // Rows appearing under a resting pointer don't count; the mouse has to move.
                                    let now = NSEvent.mouseLocation
                                    if inside && now != lastMouse { selection = i }
                                    lastMouse = now
                                }
                        }
                        if results.isEmpty {
                            Text("No command matches “\(query)”").font(.system(size: 13)).foregroundStyle(Ink.o(0.5)).padding(30)
                        }
                    }
                    .padding(8)
                }
                .onChange(of: scrollTo) { proxy.scrollTo(scrollTo) }
            }
            // As tall as what it found, so one answer isn't followed by an empty box.
            .frame(height: results.isEmpty ? 90 : min(358, CGFloat(results.count) * 47.5 + 14))
        }
        .frame(width: 660)
        .glassEffect(.regular.tint(t.base.opacity(t.isLight ? 0.2 : 0.5)), in: shape)
        .overlay(shape.strokeBorder(Color.white.opacity(t.isLight ? 0.5 : 0.14)))
        .onKeyPress(.escape) { close(); return .handled }
        .onAppear { focused = true }
        .tint(t.accent)
        .frame(width: 660, height: 420, alignment: .top)
    }

    private func run(_ results: [BarCommand]) {
        guard results.indices.contains(selection) else { return }
        let c = results[selection]
        close()
        CommandCatalog.ran(c)
        c.run()
    }

    private func row(_ c: BarCommand, on: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: c.symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(c.tint.gradient))
            VStack(alignment: .leading, spacing: 1) {
                Text(c.title).font(.system(size: 13.5, weight: .medium)).lineLimit(1)
                Text(c.subtitle).font(.system(size: 11)).foregroundStyle(Ink.o(0.5)).lineLimit(1)
            }
            Spacer()
            if on { Image(systemName: "return").font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.o(0.5)) }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(on ? Theme.current.accent.opacity(0.18) : .clear))
        .contentShape(Rectangle())
    }
}

// MARK: - Calculator

/// Arithmetic typed into the command bar: "12*1.21", "(3+4)/2", "18% of 240". Plain numbers aren't sums, so they give nil.
enum Calc {
    /// A comma is a decimal point or a thousands separator depending on where you live.
    static func evaluate(_ text: String, commaIsDecimal: Bool = Locale.current.decimalSeparator == ",") -> Double? {
        var s = text.lowercased().replacingOccurrences(of: " of ", with: "*").replacingOccurrences(of: " ", with: "")
        for (a, b) in [("×", "*"), ("÷", "/"), ("−", "-"), (",", commaIsDecimal ? "." : "")] { s = s.replacingOccurrences(of: a, with: b) }
        if s.hasSuffix("=") { s.removeLast() }
        guard s.contains(where: \.isNumber), s.dropFirst().contains(where: { "+-*/^%".contains($0) }), s.allSatisfy({ $0.isASCII && ($0.isNumber || ".+-*/^%()".contains($0)) }) else { return nil }
        var p = Parser(s: Array(s))
        guard let v = p.sum(), p.i == p.s.count, v.isFinite else { return nil }
        return v
    }
    /// For reading: "1,234.5"
    static func text(_ v: Double) -> String { v.formatted(.number.precision(.significantDigits(1...10))) }
    /// For pasting: no separators.
    static func plain(_ v: Double) -> String { v.formatted(.number.precision(.significantDigits(1...10)).grouping(.never)) }

    private struct Parser {
        var s: [Character], i = 0, depth = 0
        mutating func take(_ c: Character) -> Bool { if i < s.count, s[i] == c { i += 1; return true }; return false }
        mutating func sum() -> Double? {
            guard var v = product() else { return nil }
            while i < s.count, s[i] == "+" || s[i] == "-" {
                let sign: Double = s[i] == "+" ? 1 : -1
                i += 1
                let start = i
                guard var r = product() else { return nil }
                // "200 + 10%" means 10% of the 200, as on any calculator.
                if s[i - 1] == "%", s[start..<i].allSatisfy({ $0.isNumber || ".%".contains($0) }) { r *= v }
                v += sign * r
            }
            return v
        }
        mutating func product() -> Double? {
            guard var v = power() else { return nil }
            while true {
                if take("*") { guard let r = power() else { return nil }; v *= r }
                else if take("/") { guard let r = power() else { return nil }; v /= r }
                else { return v }
            }
        }
        mutating func power() -> Double? {
            depth += 1; defer { depth -= 1 }
            guard depth < 100 else { return nil }
            if take("-") { return power().map { -$0 } }
            guard var v = atom() else { return nil }
            while take("%") { v /= 100 }
            if take("^") { guard let e = power() else { return nil }; v = pow(v, e) }
            return v
        }
        mutating func atom() -> Double? {
            if take("(") { guard let v = sum(), take(")") else { return nil }; return v }
            let start = i
            while i < s.count, s[i].isNumber || s[i] == "." { i += 1 }
            return Double(String(s[start..<i]))
        }
    }
}
