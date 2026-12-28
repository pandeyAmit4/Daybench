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
        c.append(BarCommand(id: "settings.export", title: "Export settings", subtitle: "Backup themes, shortcuts, limits and rules", symbol: "square.and.arrow.up", tint: .gray, keywords: "backup json preferences") {
            SettingsBackup.exportWithPanel()
        })
        c.append(BarCommand(id: "settings.import", title: "Import settings", subtitle: "Restore Daybench settings from a backup file", symbol: "square.and.arrow.down", tint: .gray, keywords: "restore json preferences") {
            SettingsBackup.importWithPanel()
        })

        // Next meeting with a call link
        if let m = MeetingStore.shared.nextMeeting, m.joinURL != nil,
           m.start.timeIntervalSinceNow <= 2 * 3600 {
            let name = m.title.isEmpty ? "next meeting" : m.title
            c.append(BarCommand(id: "meeting.join", title: "Join \(name)",
                                subtitle: "Next meeting · \(MeetingRules.countdown(for: m, now: Date()))",
                                symbol: "video.fill", tint: Category.connect.color,
                                keywords: "join call meeting zoom meet teams webex facetime next") {
                MeetingStore.shared.join(m)
            })
        }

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
        c.append(BarCommand(id: "shot.blur", title: "Blur a screenshot", subtitle: "Capture an area to redact sensitive details", symbol: "drop.halffull", tint: ToolID.screenshots.tint, keywords: "screenshot redact pixelate hide") {
            ScreenshotModel.shared.captureForBlur()
        })
        c.append(BarCommand(id: "shot.pin", title: "Pin a screenshot", subtitle: "Capture an area and keep it floating on screen", symbol: "pin.fill", tint: ToolID.screenshots.tint, keywords: "screenshot float overlay cleanshot") {
            ScreenshotPinStore.shared.captureAndPin()
        })
        c.append(BarCommand(id: "shot.pinClipboard", title: "Pin copied screenshot", subtitle: "Float the image currently on your clipboard", symbol: "pin", tint: ToolID.screenshots.tint, keywords: "screenshot clipboard float") {
            ScreenshotPinStore.shared.pinFromClipboard()
        })
        if !ScreenshotPinStore.shared.pins.isEmpty {
            c.append(BarCommand(id: "shot.closePins", title: "Close all pinned screenshots", subtitle: "\(ScreenshotPinStore.shared.pins.count) open", symbol: "xmark.circle", tint: ToolID.screenshots.tint, keywords: "unpin close float") {
                ScreenshotPinStore.shared.closeAll()
            })
        }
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
        c.append(BarCommand(id: "clip.cleanLink", title: "Clean link on clipboard", subtitle: "Removes tracking parameters from a copied URL", symbol: "link.badge.plus", tint: ToolID.clipboard.tint, keywords: "url strip tracking utm fbclid gclid share") {
            let raw = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard let res = LinkCleaner.clean(raw) else { Toast.shared.show("No link on the clipboard"); return }
            if res.removed == 0 { Toast.shared.show("That link has no tracking parameters"); return }
            Pasteboard.copy(res.url, toast: "Removed \(res.removed) tracking parameter\(res.removed == 1 ? "" : "s") and copied")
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
        if let u = UnitConvert.evaluate(q) {
            out.append(BarCommand(id: "unit", title: "= \(u.display)", subtitle: "↩ copies it", symbol: "arrow.left.arrow.right", tint: Theme.current.accent) {
                Pasteboard.copy(u.copy, toast: "\(u.display) copied")
            })
        }
        if let cleaned = LinkCleaner.clean(q.trimmingCharacters(in: .whitespacesAndNewlines)), cleaned.removed > 0 {
            out.append(BarCommand(id: "clean.url", title: "Clean link (remove \(cleaned.removed) tracker\(cleaned.removed == 1 ? "" : "s"))",
                                  subtitle: cleaned.url, symbol: "link", tint: ToolID.clipboard.tint) {
                Pasteboard.copy(cleaned.url, toast: "Clean link copied")
            })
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
        p.hasShadow = !Surface.glassCards   // glass brings its own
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
        .background {
            if Surface.glassCards {
                Color.clear.glassEffect(.regular.tint(t.base.opacity(t.isLight ? 0.2 : 0.5)), in: shape)
            } else {
                shape.fill(t.solidFill).background(shape.fill(t.base))
            }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(Surface.highContrast || !Surface.glassCards ? t.borderStroke : Color.white.opacity(0.14), lineWidth: t.borderWidth))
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

// MARK: - Unit conversion

/// Offline unit conversions in the command bar: "120 lb to kg", "72 f in c", "24 px to rem", "500 mb to gb".
enum UnitConvert {
    private enum Dim { case temp, length, weight, volume, data, speed, css }
    private struct Unit { var dim: Dim; var scale: Double; var label: String }

    private static let units: [String: [Unit]] = {
        var m: [String: [Unit]] = [:]
        func add(_ names: [String], _ dim: Dim, _ scale: Double, _ label: String) {
            let u = Unit(dim: dim, scale: scale, label: label)
            for n in names { m[n, default: []].append(u) }
        }
        // Temperature (scale unused; handled explicitly)
        add(["c", "°c", "celsius", "centigrade"], .temp, 1, "°C")
        add(["f", "°f", "fahrenheit"], .temp, 2, "°F")
        add(["k", "kelvin"], .temp, 3, "K")
        // Length (base: meters)
        add(["mm", "millimeter", "millimeters", "millimetre", "millimetres"], .length, 0.001, "mm")
        add(["cm", "centimeter", "centimeters", "centimetre", "centimetres"], .length, 0.01, "cm")
        add(["m", "meter", "meters", "metre", "metres"], .length, 1, "m")
        add(["km", "kilometer", "kilometers", "kilometre", "kilometres"], .length, 1000, "km")
        add(["in", "inch", "inches"], .length, 0.0254, "in")
        add(["ft", "foot", "feet"], .length, 0.3048, "ft")
        add(["yd", "yard", "yards"], .length, 0.9144, "yd")
        add(["mi", "mile", "miles"], .length, 1609.344, "mi")
        // Weight (base: grams)
        add(["mg", "milligram", "milligrams"], .weight, 0.001, "mg")
        add(["g", "gram", "grams"], .weight, 1, "g")
        add(["kg", "kilogram", "kilograms", "kilo", "kilos"], .weight, 1000, "kg")
        add(["oz", "ounce", "ounces"], .weight, 28.349523125, "oz")
        add(["lb", "lbs", "pound", "pounds"], .weight, 453.59237, "lb")
        add(["st", "stone", "stones"], .weight, 6350.29318, "st")
        // Volume (base: milliliters)
        add(["ml", "milliliter", "milliliters", "millilitre", "millilitres"], .volume, 1, "ml")
        add(["cl", "centiliter", "centiliters"], .volume, 10, "cl")
        add(["l", "liter", "liters", "litre", "litres"], .volume, 1000, "L")
        add(["tsp", "teaspoon", "teaspoons"], .volume, 4.92892159375, "tsp")
        add(["tbsp", "tablespoon", "tablespoons"], .volume, 14.78676478125, "tbsp")
        add(["floz", "fl oz"], .volume, 29.5735295625, "fl oz")
        add(["cup", "cups"], .volume, 236.5882365, "cups")
        add(["pt", "pint", "pints"], .volume, 473.176473, "pt")
        add(["qt", "quart", "quarts"], .volume, 946.352946, "qt")
        add(["gal", "gallon", "gallons"], .volume, 3785.411784, "gal")
        // Data (base: bytes)
        add(["b", "byte", "bytes"], .data, 1, "B")
        add(["kb"], .data, 1_000, "KB")
        add(["mb"], .data, 1_000_000, "MB")
        add(["gb"], .data, 1_000_000_000, "GB")
        add(["tb"], .data, 1_000_000_000_000, "TB")
        add(["kib"], .data, 1024, "KiB")
        add(["mib"], .data, 1_048_576, "MiB")
        add(["gib"], .data, 1_073_741_824, "GiB")
        add(["tib"], .data, 1_099_511_627_776, "TiB")
        // Speed (base: m/s)
        add(["m/s", "mps"], .speed, 1, "m/s")
        add(["km/h", "kmh", "kph"], .speed, 1000.0 / 3600.0, "km/h")
        add(["mph"], .speed, 1609.344 / 3600.0, "mph")
        add(["kt", "kts", "knot", "knots"], .speed, 1852.0 / 3600.0, "kt")
        // CSS (base: px at 16px root)
        add(["px"], .css, 1, "px")
        add(["rem", "em"], .css, 16, "rem")
        add(["pt"], .css, 4.0 / 3.0, "pt")
        return m
    }()

    private static let regex = try? NSRegularExpression(pattern: #"^(-?\d[\d.,]*)\s*([a-z°/]+(?:\s+oz)?)\s+(?:to|in|->|→)\s+([a-z°/]+(?:\s+oz)?)$"#)
    private static let commaThousands = try? NSRegularExpression(pattern: #"^-?\d{1,3}(?:,\d{3})+$"#)
    private static let dotThousands = try? NSRegularExpression(pattern: #"^-?\d{1,3}(?:\.\d{3})+$"#)

    /// Parses numbers with either English thousands separators (`1,000` / `1,234.5`) or European decimal commas (`12,5`).
    /// `1,000` can be either, so where you live decides, as in `Calc`. `0,125` is always a decimal.
    static func parseNumber(_ raw: String, commaIsDecimal: Bool = Locale.current.decimalSeparator == ",") -> Double? {
        let s = raw.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty else { return nil }
        let hasComma = s.contains(","), hasDot = s.contains(".")
        let normalized: String
        if hasComma && hasDot {
            if (s.lastIndex(of: ",") ?? s.startIndex) > (s.lastIndex(of: ".") ?? s.startIndex) {
                normalized = s.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
            } else {
                normalized = s.replacingOccurrences(of: ",", with: "")
            }
        } else if hasComma {
            let ns = s as NSString
            let single = s.filter { $0 == "," }.count == 1
            let decimal = single && (commaIsDecimal || s.hasPrefix("0,") || s.hasPrefix("-0,"))
            if !decimal, commaThousands?.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) != nil {
                normalized = s.replacingOccurrences(of: ",", with: "")
            } else if single {
                normalized = s.replacingOccurrences(of: ",", with: ".")
            } else {
                return nil
            }
        } else if hasDot {
            let ns = s as NSString
            if s.filter({ $0 == "." }).count > 1 {
                guard dotThousands?.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) != nil else { return nil }
                normalized = s.replacingOccurrences(of: ".", with: "")
            } else {
                normalized = s
            }
        } else {
            normalized = s
        }
        guard let v = Double(normalized), v.isFinite else { return nil }
        return v
    }

    static func evaluate(_ query: String, locale: Locale = .current) -> (display: String, copy: String)? {
        let s = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        // "<number> <from> (to|in|->|→) <to>"
        let ns = s as NSString
        guard let m = regex?.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)), m.numberOfRanges == 4 else { return nil }
        guard let v = parseNumber(ns.substring(with: m.range(at: 1)), commaIsDecimal: locale.decimalSeparator == ",") else { return nil }
        let fromKey = ns.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespaces)
        let toKey = ns.substring(with: m.range(at: 3)).trimmingCharacters(in: .whitespaces)
        guard let fromList = units[fromKey], let toList = units[toKey] else { return nil }
        var matched: (Unit, Unit)?
        outer: for f in fromList {
            for t in toList where f.dim == t.dim && f.label != t.label {
                matched = (f, t); break outer
            }
        }
        guard let (from, to) = matched else { return nil }
        let result: Double
        if from.dim == .temp {
            let celsius: Double = switch from.scale {
            case 1: v
            case 2: (v - 32) * 5 / 9
            default: v - 273.15
            }
            result = switch to.scale {
            case 1: celsius
            case 2: celsius * 9 / 5 + 32
            default: celsius + 273.15
            }
        } else {
            result = v * from.scale / to.scale
        }
        guard result.isFinite else { return nil }
        let formatted = result.formatted(.number.locale(locale).precision(.fractionLength(0...2)))
        let plain = result.formatted(.number.locale(locale).precision(.fractionLength(0...4)).grouping(.never))
        let display = "\(formatted) \(to.label)"
        return (display, "\(plain) \(to.label)")
    }
}

// MARK: - Link cleaner

/// Strips common tracking query parameters (utm_*, fbclid, gclid, si, etc.) from an HTTP(S) URL.
enum LinkCleaner {
    private static let exact: Set<String> = [
        "fbclid", "gclid", "gbraid", "wbraid", "dclid", "msclkid", "yclid",
        "mc_cid", "mc_eid", "igshid", "igsh", "si", "ref_src", "ref_url",
        "spm", "mkt_tok", "vero_id", "oly_enc_id", "oly_anon_id", "trk",
        "trackingid", "ncid", "sr_share", "share_id", "rb_clickid", "wickedid",
    ]
    private static let prefixes = ["utm_", "mtm_", "pk_", "hsa_", "_hs", "icid"]

    static func clean(_ raw: String) -> (url: String, removed: Int)? {
        guard var comp = URLComponents(string: raw),
              let scheme = comp.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = comp.host?.lowercased(), !host.isEmpty else { return nil }
        guard let items = comp.percentEncodedQueryItems, !items.isEmpty else { return (raw, 0) }
        var kept: [URLQueryItem] = []
        var removed = 0
        let isX = host == "x.com" || host.hasSuffix(".x.com") || host == "twitter.com" || host.hasSuffix(".twitter.com")
        let isYT = host == "youtube.com" || host.hasSuffix(".youtube.com") || host == "youtu.be"
        for item in items {
            let k = (item.name.removingPercentEncoding ?? item.name).lowercased()
            let strip = exact.contains(k)
                || prefixes.contains { k.hasPrefix($0) }
                || (isX && (k == "s" || k == "t"))
                || (isYT && (k == "feature" || k == "pp"))
            if strip { removed += 1 } else { kept.append(item) }
        }
        guard removed > 0 else { return (raw, 0) }
        comp.percentEncodedQueryItems = kept.isEmpty ? nil : kept
        guard let out = comp.string else { return nil }
        return (out, removed)
    }
}
