import SwiftUI
import AppKit
import ServiceManagement

/// Everything Daybench may ask macOS for, what each one unlocks, and one button to grant it.
@MainActor @Observable
final class Permissions {
    static let shared = Permissions()

    enum Item: String, CaseIterable, Identifiable {
        case login, notifications, fullDisk, screen, accessibility, calendar, menuBar
        var id: String { rawValue }

        var title: String {
            switch self {
            case .login: "Open at login"
            case .notifications: "Notifications"
            case .fullDisk: "Full Disk Access"
            case .screen: "Screen Recording"
            case .accessibility: "Accessibility"
            case .calendar: "Calendar"
            case .menuBar: "Menu bar icon"
            }
        }

        var unlocks: String {
            switch self {
            case .login: "Daybench starts when you log in, so tracking, reminders and limits keep working. Turn this off to open it yourself."
            case .notifications: "System banners for reminders, limits and runaway AI sessions. In-app cards work without it."
            case .fullDisk: "Reads your Screen Time history from before Daybench was installed. Live tracking works without it."
            case .screen: "Lets Text Grab read text on screen, Screenshots blur or pin an area, and Color Picker sample colors."
            case .accessibility: "Lets Daybench paste from your clipboard history, move windows, and change how ⌘Q and the scroll wheel behave. Only needed if you use those."
            case .calendar: "Lets Timesheets count your meetings. Daybench never adds or changes events."
            case .menuBar: "Daybench lives in the menu bar when its window is closed. If it's missing: System Settings → Menu Bar → Menu Bar Controls…, and make sure Daybench is on. On a MacBook with a notch, icons that don't fit beside it are hidden."
            }
        }

        var symbol: String {
            switch self {
            case .login: "power"
            case .notifications: "bell.badge.fill"
            case .fullDisk: "externaldrive.fill.badge.checkmark"
            case .screen: "rectangle.dashed.badge.record"
            case .accessibility: "accessibility"
            case .calendar: "calendar"
            case .menuBar: "menubar.rectangle"
            }
        }

        var tint: Color {
            switch self {
            case .login: Theme.hex(0x34C759)
            case .notifications: Theme.hex(0xFF453A)
            case .fullDisk: Theme.hex(0x0A84FF)
            case .screen: Theme.hex(0xBF5AF2)
            case .accessibility: Theme.hex(0x5E5CE6)
            case .calendar: Theme.hex(0xFF9F0A)
            case .menuBar: Theme.hex(0x8E8E93)
            }
        }

        var required: Bool { self == .login || self == .notifications }
    }

    enum State { case granted, missing, unknown, info }

    private(set) var screen = CGPreflightScreenCaptureAccess()
    private(set) var accessibility = AXIsProcessTrusted()
    private(set) var login: SMAppService.Status = SMAppService.mainApp.status

    private init() {
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Permissions.shared.refresh() }
        }
        // Posted when any app is switched on or off under Accessibility; the answer takes a moment to change.
        DistributedNotificationCenter.default().addObserver(forName: Notification.Name("com.apple.accessibility.api"), object: nil, queue: .main) { _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { MainActor.assumeIsolated { Permissions.shared.refresh() } }
        }
    }

    func refresh() {
        screen = CGPreflightScreenCaptureAccess()
        accessibility = AXIsProcessTrusted()
        InputTweaks.shared.sync()
        MeetingStore.shared.refresh()
        login = SMAppService.mainApp.status
        ToolsStore.shared.refreshNotificationStatus()
    }

    func state(_ i: Item) -> State {
        switch i {
        case .login: return login == .enabled ? .granted : .missing
        case .notifications:
            switch ToolsStore.shared.notificationsAllowed {
            case true?: return .granted
            case false?: return .missing
            case nil: return .unknown
            }
        case .fullDisk: return UsageStore.shared.hasFullDiskAccess ? .granted : .missing
        case .screen: return screen ? .granted : .missing
        case .accessibility: return accessibility ? .granted : .missing
        case .calendar: return MeetingStore.shared.allowed ? .granted : .missing
        case .menuBar: return .info
        }
    }

    var missingCount: Int { Item.allCases.filter { state($0) == .missing || state($0) == .unknown }.count }

    func grant(_ i: Item) {
        switch i {
        case .login:
            do { try SMAppService.mainApp.register() } catch { SMAppService.openSystemSettingsLoginItems() }
            if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        case .notifications:
            if ToolsStore.shared.notificationsAllowed == false { NSWorkspace.shared.open(ToolsStore.notificationSettingsURL) }
            else { ToolsStore.shared.enableNotifications() }
        case .fullDisk:
            open("x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles")
        case .screen:
            // macOS shows its prompt only once; after that the switch lives in System Settings.
            if !CGRequestScreenCaptureAccess() {
                open("x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture")
            }
        case .accessibility:
            // macOS shows its own prompt with a button to the right page; it lists Daybench there either way.
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            if !AXIsProcessTrustedWithOptions([key: true] as CFDictionary) {
                open("x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility")
            }
        case .calendar: Task { await MeetingStore.shared.turnOn() }
        case .menuBar:
            open("x-apple.systempreferences:com.apple.ControlCenter-Settings.extension")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.refresh() }
    }

    func revoke(_ i: Item) {
        if i == .login { try? SMAppService.mainApp.unregister(); refresh() }
    }

    private func open(_ s: String) { if let u = URL(string: s) { NSWorkspace.shared.open(u) } }

    /// First launch only: open at login, so tracking, limits and the menu bar icon keep working after a restart.
    /// The setup panel shows it as a switch. Once someone turns it off, Daybench never turns it back on.
    func firstLaunch() {
        let d = UserDefaults.standard
        guard !d.bool(forKey: "login.autoRegistered") else { return }
        d.set(true, forKey: "login.autoRegistered")
        if SMAppService.mainApp.status != .enabled { try? SMAppService.mainApp.register() }
        refresh()
    }

    var setupDone: Bool {
        get { UserDefaults.standard.bool(forKey: "setup.done") }
        set { UserDefaults.standard.set(newValue, forKey: "setup.done") }
    }
}

/// Shown on the page of a tool that needs Accessibility, until it's allowed.
struct AccessibilityCard: View {
    @State private var perms = Permissions.shared
    var why: String
    var body: some View {
        if !perms.accessibility {
            HStack(spacing: 14) {
                Image(systemName: "accessibility").font(.system(size: 22)).foregroundStyle(Permissions.Item.accessibility.tint)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Needs Accessibility permission").font(.system(size: 13.5, weight: .semibold))
                    Text(why).font(.system(size: 12)).foregroundStyle(Ink.o(0.6)).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 12)
                Button("Allow…") { perms.grant(.accessibility) }.accentButton(compact: true)
            }
            .glassCard(padding: 16)
        }
    }
}

// MARK: - Shared row

struct PermissionRow: View {
    var item: Permissions.Item
    @State private var perms = Permissions.shared

    var body: some View {
        let state = perms.state(item)
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: item.symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(item.tint.gradient))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.title).font(.system(size: 13.5, weight: .semibold))
                    if item.required && state != .granted {
                        Text("Recommended").font(.system(size: 9.5, weight: .bold)).foregroundStyle(Theme.current.accent)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Capsule().fill(Theme.current.accent.opacity(0.15)))
                    }
                }
                Text(item.unlocks).font(.system(size: 11.5)).foregroundStyle(Ink.o(0.55))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            trailing(state)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
    }

    @ViewBuilder private func trailing(_ state: Permissions.State) -> some View {
        switch state {
        case _ where item == .login:
            Toggle("Open at login", isOn: Binding(get: { perms.login == .enabled }, set: { $0 ? perms.grant(.login) : perms.revoke(.login) }))
                .labelsHidden().toggleStyle(.switch).tint(Theme.current.accent)
        case .granted:
            Label("On", systemImage: "checkmark.circle.fill").font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Category.connect.color)
        case .info:
            Button("Menu Bar Settings") { perms.grant(item) }.softButton(compact: true)
        case .missing, .unknown:
            Button("Allow…") { perms.grant(item) }.accentButton(compact: true)
        }
    }
}

struct PermissionList: View {
    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(Permissions.Item.allCases.enumerated()), id: \.element) { i, item in
                PermissionRow(item: item)
                if i < Permissions.Item.allCases.count - 1 { Divider().opacity(0.35).padding(.leading, 62) }
            }
        }
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Ink.o(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Ink.o(0.08)))
    }
}

// MARK: - First-run setup

/// Shown once: what Daybench can do and which switches it needs, each with its own button.
struct SetupOverlay: View {
    @State private var perms = Permissions.shared
    var done: () -> Void

    var body: some View {
        let t = Theme.current
        let shape = RoundedRectangle(cornerRadius: 30, style: .continuous)
        ZStack {
            Rectangle().fill(.ultraThinMaterial).opacity(0.6)
                .overlay(Color.black.opacity(t.isLight ? 0.12 : 0.4))
                .ignoresSafeArea()
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    DaybenchMark().frame(width: 52, height: 52)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Set up \(Brand.name)").font(.system(size: 24, weight: .semibold, design: t.numeralDesign))
                        Text("Daybench opens in the Toolbox, where most tools work right away. Turn on any switch below for extra features, or change them later in Settings → Permissions.")
                            .font(.system(size: 12.5)).foregroundStyle(Ink.o(0.6))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                PermissionList()
                HStack {
                    Label("Nothing leaves this Mac.", systemImage: "lock.fill").font(.system(size: 11.5)).foregroundStyle(Ink.o(0.5))
                    Spacer()
                    Button("Done") { done() }.accentButton().keyboardShortcut(.defaultAction)
                }
            }
            .padding(28)
            .frame(maxWidth: 680)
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
            .padding(20)
            .transition(.scale(scale: 0.94).combined(with: .opacity))
        }
        .onAppear { perms.refresh() }
    }
}
