import SwiftUI
import AppKit

/// Settings float over the app as a Liquid Glass panel, with the window dimmed and softly blurred behind it.
/// Open with ⌘, or the status button at the bottom of the sidebar; close with Esc, the × or a click outside.
enum SettingsPage: String, CaseIterable, Identifiable {
    case general, permissions, reminders, shortcuts, appearance, music, about
    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "Data & Access"
        case .permissions: "Permissions"
        case .reminders: "Reminders"
        case .shortcuts: "Shortcuts"
        case .appearance: "Appearance"
        case .music: "Music"
        case .about: "About"
        }
    }

    var subtitle: String {
        switch self {
        case .general: "Where your Screen Time numbers come from"
        case .permissions: "What Daybench can do, and the switch behind each"
        case .reminders: "How Daybench taps you on the shoulder"
        case .shortcuts: "Reach the command bar and tools from any app"
        case .appearance: "Themes and surfaces"
        case .music: "Background sound while you work"
        case .about: "Version and licence"
        }
    }

    var symbol: String {
        switch self {
        case .general: "externaldrive.connected.to.line.below"
        case .permissions: "checkmark.shield"
        case .reminders: "bell.badge"
        case .shortcuts: "keyboard"
        case .appearance: "paintpalette"
        case .music: "music.note"
        case .about: "info.circle"
        }
    }

    var tint: Color {
        switch self {
        case .general: Theme.hex(0x5CA8FF)
        case .permissions: Theme.hex(0x34C759)
        case .reminders: Theme.hex(0xFF6B6B)
        case .shortcuts: Theme.hex(0x5E5CE6)
        case .appearance: Theme.hex(0xB78CFF)
        case .music: Theme.hex(0xFF9F43)
        case .about: Theme.hex(0x9AA3B2)
        }
    }
}

extension UsageStore {
    func openSettings(_ page: SettingsPage? = nil) {
        if let page { settingsPage = page }
        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) { showSettings = true }
    }

    func closeSettings() {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) { showSettings = false }
    }
}

struct SettingsOverlay: View {
    @Environment(UsageStore.self) private var store
    @Binding var showAccess: Bool

    var body: some View {
        ZStack {
            // Dim and soften the app behind; a click outside closes.
            Rectangle().fill(.ultraThinMaterial).opacity(0.55)
                .overlay(Color.black.opacity(Theme.current.isLight ? 0.12 : 0.38))
                .ignoresSafeArea()
                .onTapGesture { store.closeSettings() }
                .transition(.opacity)

            SettingsPanel(showAccess: $showAccess)
                .padding(20)
                .transition(.scale(scale: 0.94).combined(with: .opacity).combined(with: .offset(y: 14)))
        }
        .tint(Theme.current.accent)   // overlays sit outside the window's own tint
    }
}

private struct SettingsPanel: View {
    @Environment(UsageStore.self) private var store
    @Binding var showAccess: Bool

    var body: some View {
        let t = Theme.current
        let shape = RoundedRectangle(cornerRadius: 30, style: .continuous)
        HStack(spacing: 0) {
            SettingsRail()
            Divider().opacity(0.4)
            VStack(spacing: 0) {
                header
                ScrollView {
                    page
                        .padding(.horizontal, 26).padding(.bottom, 26).padding(.top, 4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .id(store.settingsPage)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: 860, maxHeight: 620)
        .background {
            if Surface.glassCards {
                Color.clear.glassEffect(.regular.tint(t.base.opacity(t.isLight ? 0.25 : 0.55)), in: shape)
            } else {
                shape.fill(t.solidFill).background(shape.fill(t.base))
            }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(Surface.highContrast || !Surface.glassCards ? t.borderStroke : Color.white.opacity(0.12), lineWidth: t.borderWidth))
        .shadow(color: .black.opacity(0.45), radius: 50, y: 24)
        .background {
            // Esc closes.
            Button("") { store.closeSettings() }.keyboardShortcut(.cancelAction).opacity(0)
        }
        .animation(.smooth(duration: 0.22), value: store.settingsPage)
    }

    private var header: some View {
        let p = store.settingsPage
        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(p.title).font(.system(size: 24, weight: .semibold, design: Theme.current.numeralDesign))
                Text(p.subtitle).font(.system(size: 12.5)).foregroundStyle(Ink.o(0.55))
            }
            Spacer()
            Button { store.closeSettings() } label: {
                Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).frame(width: 18, height: 18)
            }
            .buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.large).tint(nil)
            .help("Close (Esc)")
        }
        .padding(.horizontal, 26).padding(.top, 24).padding(.bottom, 16)
    }

    @ViewBuilder private var page: some View {
        switch store.settingsPage {
        case .general: GeneralSettings(showAccess: $showAccess)
        case .permissions: PermissionList().onAppear { Permissions.shared.refresh() }
        case .reminders: ReminderSettings()
        case .shortcuts: ShortcutSettings()
        case .appearance: AppearanceSettings()
        case .music: MusicSettings()
        case .about: AboutSettings()
        }
    }
}

private struct SettingsRail: View {
    @Environment(UsageStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                DaybenchMark().frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Settings").font(.system(size: 15, weight: .semibold))
                    Text(Brand.name).font(.system(size: 11)).foregroundStyle(Ink.o(0.5))
                }
            }
            .padding(.horizontal, 10).padding(.top, 26).padding(.bottom, 18)

            ForEach(SettingsPage.allCases) { p in
                RailButton(page: p, on: store.settingsPage == p) { store.settingsPage = p }
            }
            Spacer()
            Text("Esc to close").font(.system(size: 10.5)).foregroundStyle(Ink.o(0.35))
                .padding(.horizontal, 10).padding(.bottom, 18)
        }
        .padding(.horizontal, 10)
        .frame(width: 214)
        .background(Ink.o(0.03))
    }
}

private struct RailButton: View {
    var page: SettingsPage
    var on: Bool
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: page.symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(page.tint.gradient))
                Text(page.title).font(.system(size: 13, weight: on ? .semibold : .regular))
                    .foregroundStyle(on ? Ink.c : Ink.o(0.75))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Ink.o(on ? 0.10 : (hover ? 0.05 : 0)))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Ink.o(on ? 0.08 : 0)))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

// MARK: - Building blocks

struct SettingsSection<Content: View>: View {
    var title: String?
    var footer: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title).font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Ink.o(0.45)).padding(.leading, 4)
            }
            VStack(spacing: 0) { content }
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Ink.o(0.05)))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Ink.o(0.08)))
            if let footer {
                Text(footer).font(.system(size: 11)).foregroundStyle(Ink.o(0.45))
                    .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4)
            }
        }
        .padding(.bottom, 18)
    }
}

struct SettingsRow<Trailing: View>: View {
    var symbol: String
    var tint: Color
    var title: String
    var subtitle: String? = nil
    var divider = true
    @ViewBuilder var trailing: Trailing

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(tint.gradient))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13, weight: .medium))
                    if let subtitle {
                        Text(subtitle).font(.system(size: 11)).foregroundStyle(Ink.o(0.5))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 12)
                trailing
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
            if divider { Divider().opacity(0.35).padding(.leading, 54) }
        }
    }
}

/// A selectable option: icon, title, note, and a check when chosen.
private struct Choice: View {
    var symbol: String
    var title: String
    var note: String
    var selected: Bool
    var enabled = true
    var noteColor: Color? = nil
    var action: () -> Void

    var body: some View {
        let t = Theme.current
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(selected ? t.accent : Ink.o(0.6))
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(selected ? t.accent.opacity(0.16) : Ink.o(0.06)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13, weight: selected ? .semibold : .medium))
                    Text(note).font(.system(size: 11)).foregroundStyle(noteColor ?? Ink.o(0.5))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 17))
                    .foregroundStyle(selected ? t.accent : Ink.o(0.25))
                    .symbolEffect(.bounce, value: selected)
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(selected ? t.accent.opacity(0.08) : .clear))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(selected ? t.accent.opacity(0.45) : .clear, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .padding(4)
    }
}

// MARK: - Data & Access

private struct GeneralSettings: View {
    @Environment(UsageStore.self) private var store
    @Binding var showAccess: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsSection(title: "Default source",
                            footer: "Daybench opens with this. To compare sources without changing it, use the Data source menu at the top of Today and Week.") {
                sourceChoice(nil)
                ForEach([SourceKind.screenTime, .knowledge, .biome, .live], id: \.self) { sourceChoice($0) }
            }
            access
            if store.devices.count > 1 { device }
            more
        }
    }

    private var access: some View {
        SettingsSection(title: "Access") {
            SettingsRow(symbol: "lock.shield", tint: Theme.hex(0x34C759), title: "Full Disk Access",
                        subtitle: store.hasFullDiskAccess ? "Daybench can read your Screen Time history."
                                                          : "Only needed for history from before Daybench was installed.",
                        divider: store.screenTimeHint != nil) {
                if store.hasFullDiskAccess {
                    Label("On", systemImage: "checkmark.circle.fill").font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Category.connect.color)
                } else {
                    Button("Connect…") { showAccess = true }.accentButton(compact: true)
                }
            }
            if let hint = store.screenTimeHint {
                SettingsRow(symbol: "hourglass", tint: Theme.hex(0x5E5CE6), title: "Screen Time", subtitle: hint, divider: false) {
                    Button("Open Settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Screen-Time-Settings.extension")!)
                    }
                    .softButton(compact: true)
                }
            }
        }
    }

    private var device: some View {
        SettingsSection(title: "Device") {
            SettingsRow(symbol: "laptopcomputer.and.iphone", tint: Theme.hex(0x64D2FF), title: "Show usage from", divider: false) {
                Picker("", selection: Binding(get: { store.deviceFilter }, set: { store.userPickedDevice = true; store.deviceFilter = $0 })) {
                    Text("All devices").tag(String?.none)
                    ForEach(store.devices, id: \.self) { Text($0).tag(Optional($0)) }
                }
                .labelsHidden().fixedSize()
            }
        }
    }

    private var more: some View {
        SettingsSection(title: "More") {
            SettingsRow(symbol: "wand.and.stars", tint: Theme.hex(0xBF5AF2), title: "Show sample data",
                        subtitle: "A realistic made-up week, handy for trying the app.") {
                Toggle("", isOn: Binding(get: { store.demo }, set: { store.demo = $0 })).labelsHidden().toggleStyle(.switch)
            }
            SettingsRow(symbol: "square.and.arrow.up.on.square", tint: Theme.hex(0x30B0C7), title: "Settings backup",
                        subtitle: "Themes, shortcuts, limits, Tidy rules and preferences. Clipboard history and usage logs are never included.") {
                HStack(spacing: 6) {
                    Button("Export…") { SettingsBackup.exportWithPanel() }.softButton(compact: true)
                    Button("Import…") { SettingsBackup.importWithPanel() }.softButton(compact: true)
                }
            }
            SettingsRow(symbol: "arrow.clockwise", tint: Theme.hex(0x8E8E93), title: "Last updated",
                        subtitle: store.lastRefresh.formatted(date: .omitted, time: .shortened), divider: false) {
                HStack(spacing: 6) {
                    Button("Diagnostics") {
                        Task {
                            await store.writeDiagnostics()
                            NSWorkspace.shared.activateFileViewerSelecting([Brand.supportDir.appendingPathComponent("diagnostics.json")])
                        }
                    }
                    .softButton(compact: true)
                    Button("Data Folder") { NSWorkspace.shared.open(Brand.supportDir) }
                        .softButton(compact: true)
                }
            }
        }
    }

    private func sourceChoice(_ k: SourceKind?) -> some View {
        let usable = k == nil || store.availableSources.contains(k!)
        let info: (String, Color?) = k.map(statusLabel) ?? ("Picks the most complete source. Using \(store.source.title) now.", nil)
        return Choice(symbol: k?.symbol ?? "sparkle.magnifyingglass",
                      title: k?.title ?? "Automatic",
                      note: info.0, selected: store.savedSource == k, enabled: usable, noteColor: info.1) {
            withAnimation(.smooth) { store.setDefaultSource(k) }
        }
    }

    private func statusLabel(_ k: SourceKind) -> (String, Color?) {
        switch store.status[k] ?? .notChecked {
        case .ready(let n):
            if k == .live { return ("Recording · \(n) sessions · no permission needed", nil) }
            if k == .biome { return ("Counts idle time too, so totals run high", nil) }
            if k == .screenTime { return ("Apple's own app-usage log · \(n) records", nil) }
            return ("\(n) records · can have gaps", nil)
        case .denied: return ("Needs Full Disk Access", Category.social.color)
        case .missing: return ("Not found on this Mac", nil)
        case .empty: return ("No usage recorded", nil)
        case .failed: return ("Couldn't be read", Category.play.color)
        case .locked: return ("Locked by macOS (Apple-only)", nil)
        case .notChecked: return ("Checking…", nil)
        }
    }
}

// MARK: - Reminders

private struct ReminderSettings: View {
    @State private var tools = ToolsStore.shared
    @State private var center = NudgeCenter.shared
    @State private var calls = CallWatch.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsSection(title: "Reminder style") {
                ForEach(NudgeStyle.allCases, id: \.self) { s in
                    Choice(symbol: symbol(s), title: s.title, note: s.blurb, selected: center.style == s) {
                        withAnimation(.smooth) { center.style = s }
                        if s != .inApp { tools.requestNotifications() }
                    }
                }
            }
            SettingsSection(title: "Calls", footer: "Daybench only asks macOS whether another app is using them. It never listens or looks, and needs no permission.") {
                SettingsRow(symbol: "video.fill", tint: Theme.hex(0x30B0C7), title: "Quiet during calls",
                            subtitle: "While your microphone or camera is in use, reminders wait and no app gets hidden. They arrive a minute after you hang up.",
                            divider: false) {
                    Toggle("Quiet during calls", isOn: $calls.enabled).labelsHidden().toggleStyle(.switch)
                }
            }
            SettingsSection(title: "macOS notifications") {
                SettingsRow(symbol: "bell.fill", tint: Theme.hex(0xFF453A), title: "Banners and Notification Center",
                            subtitle: tools.notificationsAllowed == false
                                ? "macOS is blocking Daybench's banners. Turn them on in System Settings."
                                : "Needed for system banners. In-app cards work without it.") {
                    permission
                }
                SettingsRow(symbol: "paperplane.fill", tint: Theme.hex(0x0A84FF), title: "Try it",
                            subtitle: "Sends one reminder in the style chosen above.", divider: false) {
                    Button("Send a Test Reminder") { tools.sendTestNotification() }.softButton(compact: true)
                }
            }
        }
        .onAppear { tools.refreshNotificationStatus() }
    }

    @ViewBuilder private var permission: some View {
        switch tools.notificationsAllowed {
        case true?:
            Label("Allowed", systemImage: "checkmark.circle.fill").font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Category.connect.color)
        case false?:
            Button("Open Settings") { NSWorkspace.shared.open(ToolsStore.notificationSettingsURL) }.softButton(compact: true)
        case nil:
            Button("Allow") { tools.enableNotifications() }.accentButton(compact: true)
        }
    }

    private func symbol(_ s: NudgeStyle) -> String {
        switch s {
        case .inApp: "rectangle.stack"
        case .system: "bell.badge"
        case .both: "square.stack.3d.up"
        }
    }
}

// MARK: - Appearance

private struct AppearanceSettings: View {
    @Environment(UsageStore.self) private var store
    @AppStorage("menubar.showTime") private var menuShowsTime = true

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsSection(title: "Theme") {
                ThemePicker(compact: true).padding(14)
            }
            SettingsSection(title: "Menu bar", footer: "On a MacBook with a notch, macOS hides menu bar icons that don't fit beside it. A shorter label makes Daybench easier to keep visible; you can also ⌘-drag icons to reorder them.") {
                Choice(symbol: "clock", title: "Icon and today's screen time", note: "Shows the AI burn rate too while an AI tool is busy",
                       selected: menuShowsTime) { menuShowsTime = true }
                Choice(symbol: "circle.dotted.circle", title: "Icon only", note: "Smallest, least likely to be hidden",
                       selected: !menuShowsTime) { menuShowsTime = false }
            }
            SettingsSection(title: "Surfaces", footer: AccessibilityDisplay.shared.reduceTransparency
                            ? "macOS Reduce Transparency is on, so Daybench is using solid surfaces automatically."
                            : "In Light and Dark, cards and most buttons are always solid; glass is for the toolbar, main buttons and reminders. Solid is easier on older Macs.") {
                Choice(symbol: "drop.halffull", title: "Liquid Glass", note: "Translucent controls, and cards in Crimson and Eclipse",
                       selected: store.glassSurfaces) { store.glassSurfaces = true }
                Choice(symbol: "square.fill", title: "Solid", note: "Nothing is see-through; lighter on the graphics card",
                       selected: !store.glassSurfaces) { store.glassSurfaces = false }
            }
        }
    }
}

// MARK: - Music

private struct MusicSettings: View {
    @State private var player = SoundPlayer.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsSection(title: "Now playing") {
                SettingsRow(symbol: player.isPlaying ? "waveform" : "music.note", tint: Theme.hex(0xFF9F43),
                            title: player.isPlaying ? player.track.title : "Paused",
                            subtitle: "Made live on your Mac. Also on the ♪ toolbar button and ⌥⌘M.") {
                    Button { player.toggle() } label: {
                        Label(player.isPlaying ? "Pause" : "Play", systemImage: player.isPlaying ? "pause.fill" : "play.fill")
                    }
                    .accentButton(compact: true)
                }
                SettingsRow(symbol: "speaker.wave.2.fill", tint: Theme.hex(0x8E8E93), title: "Volume", divider: false) {
                    Slider(value: Binding(get: { Double(player.volume) }, set: { player.volume = Float($0) }), in: 0...1)
                        .frame(width: 200)
                }
            }
            SettingsSection(title: "Tracks") {
                ForEach(Soundscape.allCases, id: \.self) { s in
                    Choice(symbol: s.symbol, title: s.title, note: s.blurb, selected: player.track == s) { player.play(s) }
                }
            }
        }
    }
}

// MARK: - About

private struct AboutSettings: View {
    var body: some View {
        VStack(spacing: 14) {
            DaybenchMark().frame(width: 110, height: 110).padding(.top, 20)
            Text(Brand.name).font(.system(size: 30, weight: .semibold))
            Text(Brand.tagline).font(.title3).foregroundStyle(Ink.o(0.6))
            Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")")
                .font(.caption).foregroundStyle(Ink.o(0.4))
            Text("Free and open source under the MIT license. Everything stays on this Mac.")
                .font(.callout).foregroundStyle(Ink.o(0.55)).multilineTextAlignment(.center)
                .padding(.horizontal, 60)
            UpdateSettings().padding(.top, 14)
        }
        .frame(maxWidth: .infinity)
    }
}
