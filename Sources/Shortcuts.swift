import AppKit
import Carbon.HIToolbox
import SwiftUI

// MARK: - A key combination

struct Shortcut: Codable, Equatable {
    var key: UInt32
    var modifiers: UInt32      // Carbon's flags: cmdKey, optionKey, controlKey, shiftKey

    static let commandBarDefault = Shortcut(key: UInt32(kVK_Space), modifiers: UInt32(optionKey))

    init(key: UInt32, modifiers: UInt32) { self.key = key; self.modifiers = modifiers }

    init(_ e: NSEvent) {
        var m = 0
        if e.modifierFlags.contains(.command) { m |= cmdKey }
        if e.modifierFlags.contains(.option) { m |= optionKey }
        if e.modifierFlags.contains(.control) { m |= controlKey }
        if e.modifierFlags.contains(.shift) { m |= shiftKey }
        self.init(key: UInt32(e.keyCode), modifiers: UInt32(m))
    }

    private func has(_ flag: Int) -> Bool { modifiers & UInt32(flag) != 0 }

    /// Each key on its own, in the order macOS writes them: ⌃ ⌥ ⇧ ⌘ and then the key.
    var keys: [String] {
        [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")].filter { has($0.0) }.map(\.1) + [Self.name(of: key)]
    }
    var text: String { keys.joined() }

    /// Why this can't be used everywhere, in words, or nil when it's fine.
    func problem(takenByMacOS: [Shortcut]) -> String? {
        let functionKey = Self.functionKeys[Int(key)] != nil
        if !functionKey && !has(cmdKey) && !has(optionKey) && !has(controlKey) {
            return "Add ⌘, ⌥ or ⌃, so ordinary typing doesn't open it."
        }
        if takenByMacOS.contains(self) { return "macOS already uses \(text). Try another, or free it in System Settings → Keyboard." }
        if !functionKey && modifiers == UInt32(cmdKey) {
            return "\(text) would stop working in every other app. Add ⌥, ⌃ or ⇧."
        }
        return nil
    }

    /// Shortcuts macOS has switched on right now, such as Spotlight's. Registering one of these "succeeds" but fights with it.
    static func takenByMacOS() -> [Shortcut] {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let all = list?.takeRetainedValue() as? [[String: Any]] else { return [] }
        return all.compactMap { d in
            guard d[kHISymbolicHotKeyEnabled as String] as? Bool == true,
                  let k = d[kHISymbolicHotKeyCode as String] as? Int, k != 0xFFFF,
                  let m = d[kHISymbolicHotKeyModifiers as String] as? Int else { return nil }
            return Shortcut(key: UInt32(k), modifiers: UInt32(m))
        }
    }

    /// The key that types this character with ⌘ held, for sending ⌘V on layouts where V has moved.
    static func keyCode(for character: String) -> CGKeyCode? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        return data.withUnsafeBytes { buffer in
            let layout = buffer.bindMemory(to: UCKeyboardLayout.self).baseAddress!
            return (0..<UInt16(50)).first { key in
                var dead: UInt32 = 0, length = 0
                var out = [UniChar](repeating: 0, count: 4)
                return UCKeyTranslate(layout, key, UInt16(kUCKeyActionDown), UInt32(cmdKey >> 8), UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask),
                                      &dead, out.count, &length, &out) == noErr
                    && String(utf16CodeUnits: out, count: length).lowercased() == character
            }
        }
    }

    // MARK: Names

    private static let functionKeys: [Int: String] = [
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10",
        kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20",
    ]
    private static let namedKeys: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_ANSI_KeypadEnter: "⌤", kVK_Tab: "⇥", kVK_Escape: "⎋", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
    ]

    /// What's printed on the key with the keyboard in use: the same key is A on a US layout and Q on a French one.
    private static func name(of key: UInt32) -> String {
        if let n = functionKeys[Int(key)] ?? namedKeys[Int(key)] { return n }
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return "Key \(key)" }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        var dead: UInt32 = 0, length = 0
        var out = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes {
            UCKeyTranslate($0.bindMemory(to: UCKeyboardLayout.self).baseAddress!, UInt16(key), UInt16(kUCKeyActionDisplay), 0,
                           UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, out.count, &length, &out)
        }
        let s = String(utf16CodeUnits: out, count: length).trimmingCharacters(in: .whitespacesAndNewlines)
        return status == noErr && !s.isEmpty ? s.uppercased() : "Key \(key)"
    }
}

// MARK: - The ones that work in every app

/// Everything a system-wide shortcut can do. Add a case here and it gets a recorder, a saved setting and a registration.
enum HotAction: String, CaseIterable, Identifiable {
    case commandBar, clipboard, textGrab, colorPicker, blurScreenshot, pinScreenshot
    case left, right, top, bottom, topLeft, topRight, bottomLeft, bottomRight, maximize, center, nextDisplay, restore

    var id: String { rawValue }
    static let general: [HotAction] = [.commandBar, .clipboard, .textGrab, .colorPicker, .blurScreenshot, .pinScreenshot]
    static let windows = allCases.filter { $0.snap != nil }

    /// Window shortcuts share their names with the moves they make.
    var snap: Snap? { Snap(rawValue: rawValue) }

    var title: String {
        switch self {
        case .commandBar: "Command bar"
        case .clipboard: "Paste from clipboard history"
        case .textGrab: "Grab text from the screen"
        case .colorPicker: "Pick a color"
        case .blurScreenshot: "Blur a screenshot"
        case .pinScreenshot: "Pin a screenshot"
        default: snap?.title ?? rawValue
        }
    }

    /// Nil starts switched off. ⌃⌥ keeps clear of both macOS and most apps.
    var standard: Shortcut? {
        func k(_ key: Int, _ m: Int = controlKey | optionKey) -> Shortcut { Shortcut(key: UInt32(key), modifiers: UInt32(m)) }
        return switch self {
        case .commandBar: .commandBarDefault
        case .clipboard: k(kVK_ANSI_V)
        case .textGrab: k(kVK_ANSI_O)
        case .colorPicker: nil
        case .blurScreenshot: nil
        case .pinScreenshot: nil
        case .left: k(kVK_LeftArrow)
        case .right: k(kVK_RightArrow)
        case .top: k(kVK_UpArrow)
        case .bottom: k(kVK_DownArrow)
        case .topLeft: k(kVK_ANSI_U)
        case .topRight: k(kVK_ANSI_I)
        case .bottomLeft: k(kVK_ANSI_J)
        case .bottomRight: k(kVK_ANSI_K)
        case .maximize: k(kVK_Return)
        case .center: k(kVK_ANSI_C)
        case .nextDisplay: k(kVK_RightArrow, controlKey | optionKey | cmdKey)
        case .restore: k(kVK_Delete)
        }
    }

    fileprivate var store: String { self == .commandBar ? "commandBar.shortcut" : "hotkey.\(rawValue)" }

    @MainActor func run() {
        switch self {
        case .commandBar: CommandBar.shared.toggle()
        case .clipboard: ClipBar.shared.toggle()
        case .textGrab: TextGrabModel.shared.grabFromScreen()
        case .colorPicker: ColorPickerModel.shared.pick()
        case .blurScreenshot: ScreenshotModel.shared.captureForBlur()
        case .pinScreenshot: ScreenshotPinStore.shared.captureAndPin()
        default: if let snap { WindowSnapper.shared.apply(snap) }
        }
    }
}

/// Registers the shortcuts with macOS. The system hot key service needs no Accessibility permission and shows Daybench no other keys.
@MainActor @Observable
final class HotKey {
    static let shared = HotKey()

    /// Missing means turned off.
    private(set) var shortcuts: [HotAction: Shortcut] = [:]
    /// Why macOS refused one, if it did.
    private(set) var errors: [HotAction: String] = [:]
    /// Window shortcuts only exist while Window Snapping is on.
    var windowsOn = UserDefaults.standard.bool(forKey: "windows.shortcuts") {
        didSet { UserDefaults.standard.set(windowsOn, forKey: "windows.shortcuts"); register() }
    }
    @ObservationIgnored private var refs: [EventHotKeyRef] = []
    @ObservationIgnored private var listening = false

    private init() {
        for a in HotAction.allCases {
            guard let saved = UserDefaults.standard.data(forKey: a.store) else { shortcuts[a] = a.standard; continue }
            shortcuts[a] = (try? JSONDecoder().decode(Shortcut?.self, from: saved)) ?? nil
        }
    }

    func start() {
        if !listening {
            listening = true
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                var id = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
                let index = Int(id.id) - 1
                DispatchQueue.main.async { MainActor.assumeIsolated { if HotAction.allCases.indices.contains(index) { HotAction.allCases[index].run() } } }
                return noErr
            }, 1, &spec, nil, nil)
        }
        register()
    }

    func set(_ s: Shortcut?, for a: HotAction) {
        shortcuts[a] = s
        if let data = try? JSONEncoder().encode(s) { UserDefaults.standard.set(data, forKey: a.store) }
        register()
    }

    /// Another of Daybench's own actions that already has these keys.
    func owner(of s: Shortcut, besides a: HotAction) -> HotAction? {
        HotAction.allCases.first { $0 != a && shortcuts[$0] == s && ($0.snap == nil || windowsOn) }
    }

    /// While you record a new one, the old ones mustn't fire.
    func pause() { refs.forEach { UnregisterEventHotKey($0) }; refs = [] }

    func register() {
        pause()
        errors = [:]
        for (i, a) in HotAction.allCases.enumerated() {
            guard let s = shortcuts[a], a.snap == nil || windowsOn else { continue }
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(0x4442_4348), id: UInt32(i + 1))   // "DBCH"
            if RegisterEventHotKey(s.key, s.modifiers, id, GetApplicationEventTarget(), 0, &ref) == noErr, let ref { refs.append(ref) }
            else { errors[a] = "macOS didn't accept \(s.text). Try another." }
        }
    }
}

// MARK: - Recorder

/// Click, press the keys you want. Esc keeps the old ones.
struct ShortcutRecorder: View {
    var action: HotAction
    @State private var hotKey = HotKey.shared
    @State private var recording = false
    @State private var held = ""
    @State private var problem: String?
    @State private var monitor: Any?
    @State private var hover = false

    private var shortcut: Shortcut? { hotKey.shortcuts[action] }

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            HStack(spacing: 8) {
                // Shown on hover only, so a list of shortcuts reads as names and keys.
                if !recording, hover, let standard = action.standard, shortcut != standard {
                    Button("Reset") { problem = nil; hotKey.set(standard, for: action) }.softButton(compact: true).fixedSize().help("Back to \(standard.text)")
                }
                if !recording, hover, shortcut != nil {
                    Button("Turn Off") { problem = nil; hotKey.set(nil, for: action) }.softButton(compact: true).fixedSize()
                }
                Button { recording ? stop() : start() } label: {
                    HStack(spacing: 4) {
                        if recording { Text(held.isEmpty ? "Press the keys…" : held + "…").font(.system(size: 12.5, weight: .medium)) }
                        else if let s = shortcut { KeyCaps(keys: s.keys) }
                        else { Text("Record").font(.system(size: 12.5, weight: .medium)) }
                    }
                    .fixedSize()
                    .frame(minWidth: 100, minHeight: 28)
                    .padding(.horizontal, 8)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(recording ? Theme.current.accent.opacity(0.18) : Ink.o(0.06)))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(recording ? Theme.current.accent : Ink.o(0.12)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(recording ? "Press Esc to keep the current one" : "Click, then press the new shortcut")
                .accessibilityLabel("\(action.title) shortcut")
                .accessibilityValue(recording ? "Recording" : shortcut?.text ?? "Off")
                .contextMenu {
                    if let standard = action.standard, shortcut != standard { Button("Reset to \(standard.text)") { problem = nil; hotKey.set(standard, for: action) } }
                    if shortcut != nil { Button("Turn Off") { problem = nil; hotKey.set(nil, for: action) } }
                }
            }
            if let p = problem ?? hotKey.errors[action] {
                Label(p, systemImage: "exclamationmark.triangle.fill").font(.system(size: 11)).foregroundStyle(Category.social.color)
                    .multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: 330, alignment: .trailing)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onDisappear { stop() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in stop() }
    }

    private func start() {
        problem = nil
        held = ""
        recording = true
        hotKey.pause()
        // Swallows every key while recording, so Esc doesn't also close Settings and ⌘W doesn't close the window.
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { e in
            MainActor.assumeIsolated { handle(e) }
            return nil
        }
    }

    private func handle(_ e: NSEvent) {
        let s = Shortcut(e)
        if e.type == .flagsChanged { held = s.keys.dropLast().joined(); return }
        guard !e.isARepeat else { return }
        if Int(e.keyCode) == kVK_Escape, s.modifiers == 0 { stop(); return }
        if let p = s.problem(takenByMacOS: Shortcut.takenByMacOS()) { problem = p; return }   // keep listening
        if let other = hotKey.owner(of: s, besides: action) { problem = "\(s.text) is already “\(other.title)”. Try another."; return }
        problem = nil
        hotKey.set(s, for: action)
        stop()
    }

    private func stop() {
        guard recording else { return }
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        hotKey.register()
    }
}

struct KeyCaps: View {
    var keys: [String]
    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(keys.enumerated()), id: \.offset) { _, k in
                Text(k).font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 6).frame(minWidth: 22, minHeight: 20)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Ink.o(0.10)))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Ink.o(0.14)))
            }
        }
    }
}

// MARK: - Settings page

struct ShortcutSettings: View {
    @State private var hotKey = HotKey.shared
    /// The menu commands, for reference. They match DaybenchApp's menus.
    private static let inApp: [(String, [String])] = [
        ("Command bar", ["⌘", "K"]), ("Settings", ["⌘", ","]),
        ("Today, Week, AI & Code, Focus, Wellness, Toolbox", ["⌘", "1–6"]),
        ("Previous or next day", ["⌘", "← →"]), ("Go to today", ["⌘", "T"]),
        ("Keep the Mac awake", ["⇧", "⌘", "A"]), ("Clipboard history", ["⇧", "⌘", "V"]),
        ("Log a glass of water", ["⇧", "⌘", "W"]), ("Start a stretch", ["⇧", "⌘", "S"]),
        ("Your week, wrapped", ["⇧", "⌘", "Y"]), ("Play or pause music", ["⌥", "⌘", "M"]), ("Refresh", ["⌘", "R"]),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsSection(title: "From any app", footer: "Click the keys, then press the ones you want. Esc keeps the current ones. If another launcher opens as well, it's using the same keys.") {
                SettingsRow(symbol: "command", tint: Theme.hex(0x5E5CE6), title: "Command bar",
                            subtitle: "Run anything, wherever you are.") { ShortcutRecorder(action: .commandBar) }
                SettingsRow(symbol: "list.clipboard.fill", tint: ToolID.clipboard.tint, title: "Clipboard history",
                            subtitle: "Pick something you copied and paste it.") { ShortcutRecorder(action: .clipboard) }
                SettingsRow(symbol: "text.viewfinder", tint: ToolID.textGrab.tint, title: "Text Grab",
                            subtitle: "Copy text from any part of the screen.") { ShortcutRecorder(action: .textGrab) }
                SettingsRow(symbol: "eyedropper.halffull", tint: ToolID.colorPicker.tint, title: "Color Picker",
                            subtitle: "Pick a color anywhere on screen.") { ShortcutRecorder(action: .colorPicker) }
                SettingsRow(symbol: "drop.halffull", tint: ToolID.screenshots.tint, title: "Blur a screenshot",
                            subtitle: "Capture an area and redact sensitive details.") { ShortcutRecorder(action: .blurScreenshot) }
                SettingsRow(symbol: "pin.fill", tint: ToolID.screenshots.tint, title: "Pin a screenshot",
                            subtitle: "Capture an area and keep it floating on screen.") { ShortcutRecorder(action: .pinScreenshot) }
                SettingsRow(symbol: "macwindow.on.rectangle", tint: ToolID.windows.tint, title: "Windows",
                            subtitle: hotKey.windowsOn ? "On. Change each one in Toolbox → Windows." : "Off. Turn them on in Toolbox → Windows.", divider: false) {
                    Button("Open") { UsageStore.shared.showSettings = false; ToolboxStore.shared.show(.windows) }.softButton(compact: true)
                }
            }
            SettingsSection(title: "While Daybench is in front") {
                ForEach(Array(Self.inApp.enumerated()), id: \.offset) { i, item in
                    HStack {
                        Text(item.0).font(.system(size: 12.5))
                        Spacer()
                        KeyCaps(keys: item.1)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 7)
                    if i < Self.inApp.count - 1 { Divider().opacity(0.3).padding(.leading, 14) }
                }
            }
            SettingsSection(title: "Apple Shortcuts",
                            footer: "Automate Keep Awake, Focus sessions, ambient music, water logging, Tidy Folders, meeting joins, link cleaning and Screen Time summaries from macOS Shortcuts.") {
                SettingsRow(symbol: "square.2.layers.3d.top.filled", tint: Theme.hex(0x30B0C7), title: "Shortcuts app",
                            subtitle: "Daybench actions appear automatically in Apple's Shortcuts app.", divider: false) {
                    Button("Open Shortcuts") {
                        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.shortcuts") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .softButton(compact: true)
                }
            }
        }
    }
}
