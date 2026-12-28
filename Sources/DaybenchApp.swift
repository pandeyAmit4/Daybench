import SwiftUI
import AppKit
import UserNotifications

/// Hands SwiftUI's window opener to code outside the view tree (nudge clicks).
struct OpenWindowBridge: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Color.clear.frame(width: 0, height: 0)
            .onAppear { NudgeCenter.openMain = { NSApp.setActivationPolicy(.regular); openWindow(id: "main"); NSApp.activate() } }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// With the window closed Daybench keeps running from the menu bar, without a Dock icon.
    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated { HotKey.shared.start() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { Self.logStatusItem() }
        let nc = NotificationCenter.default
        nc.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { note in
            guard let w = note.object as? NSWindow, Self.isMain(w) else { return }
            MainActor.assumeIsolated { UsageStore.shared.showSettings = false; UsageStore.shared.showWrapped = false }
            DispatchQueue.main.async {
                if !NSApp.windows.contains(where: { $0 !== w && Self.isMain($0) && $0.isVisible }) {
                    NSApp.setActivationPolicy(.accessory)
                }
            }
        }
        nc.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { note in
            guard let w = note.object as? NSWindow, Self.isMain(w), NSApp.activationPolicy() != .regular else { return }
            NSApp.setActivationPolicy(.regular)
            NSApp.activate()
        }
    }

    /// Opening Daybench again (Spotlight, Finder, Launchpad) brings the window back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { MainActor.assumeIsolated { NudgeCenter.openMain?() } }
        return true
    }

    /// Writes where the menu bar item is (or that it's missing) into the diagnostics folder.
    static func logStatusItem() {
        let lines = NSApp.windows.map { w in
            "\(type(of: w)) frame=\(w.frame) visible=\(w.isVisible) onScreen=\(w.occlusionState.contains(.visible)) level=\(w.level.rawValue)"
        }
        let text = (["menu bar check \(Date())"] + lines).joined(separator: "\n")
        try? text.write(to: Brand.supportDir.appendingPathComponent("statusitem.txt"), atomically: true, encoding: .utf8)
    }

    private static func isMain(_ w: NSWindow) -> Bool {
        (w.identifier?.rawValue ?? "").hasPrefix("main") && w.styleMask.contains(.titled)
    }
    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { UsageStore.shared.live.stop() }
        TokenScanner.flush()
    }
}

@main
struct DaybenchApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var store: UsageStore = { _ = Brand.ready; Theme.matchSystemAccent(); return UsageStore.shared }()

    init() {
        UNUserNotificationCenter.current().delegate = NotificationPresenter.shared
        UsageStore.shared.start()
        ToolsStore.shared.start()
        WellnessStore.shared.start()
        Heartbeat.shared.start()
        // Opened at login there's no window, and so nothing that would tell us it can't be seen.
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { Motion.shared.updateVisible() }
        ClipboardStore.shared.start()
        TokenStore.shared.start()
        AgentWatch.shared.start()
        UpdateStore.shared.start()
        AudioModel.shared.start()
        MeetingStore.shared.start()
        InputTweaks.shared.sync()
        Permissions.shared.firstLaunch()
        DispatchQueue.main.asyncAfter(deadline: .now() + 120) { HealthModel.shared.weeklyIfDue() }
        NudgeCenter.shared.registerCategories()
    }

    /// While you're typing, ⌘← and ⌘→ belong to the text, not to the calendar.
    private static func moveCursor(_ action: Selector) -> Bool {
        guard let text = NSApp.keyWindow?.firstResponder as? NSTextView, text.isEditable else { return false }
        text.doCommand(by: action)
        return true
    }

    var body: some Scene {
        Window(Brand.name, id: "main") {
            ContentView()
                .environment(store)
                .frame(minWidth: 700, minHeight: 600)
        }
        .windowToolbarStyle(.unified)
        .windowBackgroundDragBehavior(.enabled)
        .defaultSize(width: 1480, height: 960)
        .commands {
            SidebarCommands()
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    NudgeCenter.openMain?()
                    NSApp.activate()
                    store.openSettings()
                }
                .keyboardShortcut(",", modifiers: [.command])
            }
            CommandGroup(after: .toolbar) {
                Button("Command Bar") { CommandBar.shared.show() }.keyboardShortcut("k", modifiers: [.command])
                Button("Your Week, Wrapped") { store.mode = .week; store.showWrapped = true }.keyboardShortcut("y", modifiers: [.command, .shift])
                Divider()
                Button("Previous Day") { if !Self.moveCursor(#selector(NSResponder.moveToLeftEndOfLine(_:))) { store.step(-1) } }.keyboardShortcut(.leftArrow, modifiers: [.command])
                Button("Next Day") { if !Self.moveCursor(#selector(NSResponder.moveToRightEndOfLine(_:))) { store.step(1) } }.keyboardShortcut(.rightArrow, modifiers: [.command])
                Button("Go to Today") { store.goToday() }.keyboardShortcut("t", modifiers: [.command])
                Divider()
                Button("Today") { store.mode = .day }.keyboardShortcut("1", modifiers: [.command])
                Button("Week") { store.mode = .week }.keyboardShortcut("2", modifiers: [.command])
                Button("AI & Code") { store.mode = .stack }.keyboardShortcut("3", modifiers: [.command])
                Button("Focus") { store.mode = .tools }.keyboardShortcut("4", modifiers: [.command])
                Button("Wellness") { store.mode = .wellness }.keyboardShortcut("5", modifiers: [.command])
                Button("Toolbox") { store.mode = .toolbox; ToolboxStore.shared.open = nil }.keyboardShortcut("6", modifiers: [.command])
                Divider()
                Button(KeepAwake.shared.isOn ? "Let Mac Sleep" : "Keep Mac Awake") { KeepAwake.shared.toggle() }.keyboardShortcut("a", modifiers: [.command, .shift])
                Button(SoundPlayer.shared.isPlaying ? "Pause Music" : "Play Music") { SoundPlayer.shared.toggle() }.keyboardShortcut("m", modifiers: [.command, .option])
                Button("Clipboard History") { ToolboxStore.shared.show(.clipboard) }.keyboardShortcut("v", modifiers: [.command, .shift])
                Divider()
                Button("Log a Glass of Water") { WellnessStore.shared.logGlass() }.keyboardShortcut("w", modifiers: [.command, .shift])
                Button("Start a Stretch") { WellnessStore.shared.startRoutine(WellnessStore.shared.suggestion().0) }.keyboardShortcut("s", modifiers: [.command, .shift])
                Divider()
                Button("Refresh") { Task { await store.reload() } }.keyboardShortcut("r", modifiers: [.command])
            }
        }


        MenuBarExtra {
            MenuBarPanel().environment(store)
        } label: {
            MenuBarLabel().environment(store)
        }
        .menuBarExtraStyle(.window)
    }
}

/// The menu bar item: kept short so macOS doesn't tuck it behind the notch.
struct MenuBarLabel: View {
    @Environment(UsageStore.self) private var store
    @AppStorage("menubar.showTime") private var showTime = true

    var body: some View {
        // Reading only isOn: the countdown ticks every second, and the icon needn't be drawn again for it.
        let awake = KeepAwake.shared.isOn
        HStack(spacing: 4) {
            if let s = ToolsStore.shared.session {
                icon("scope", awake)
                Text(Fmt.duration(max(0, s.end.timeIntervalSince(ToolsStore.shared.now))))
            } else if showTime, let rate = TokenStore.shared.menuRate {
                icon("flame.fill", awake)
                Text("\(Fmt.tokens(Int(rate)))/m")
            } else {
                icon("circle.dotted.circle", awake)
                if showTime && store.today.total > 0 { Text(Fmt.duration(store.today.total)) }
            }
        }
        .background(OpenWindowBridge())
    }

    /// A small mug in the corner says Keep Awake is on.
    @ViewBuilder private func icon(_ symbol: String, _ awake: Bool) -> some View {
        if awake, let image = AwakeBadge.image(symbol) {
            Image(nsImage: image).accessibilityLabel("Daybench, keeping your Mac awake")
        } else {
            Image(systemName: symbol)
        }
    }
}
