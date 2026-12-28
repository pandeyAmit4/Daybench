import SwiftUI
import AppKit

/// Where the sidebar points: one of the main pages, or a tool.
enum Route: Hashable {
    case mode(UsageStore.Mode)
    case tool(ToolID)
}

private struct NarrowLayoutKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// True when the detail pane is narrow (for example, snapped to half of a 13" or 14" MacBook screen).
    var narrowLayout: Bool {
        get { self[NarrowLayoutKey.self] }
        set { self[NarrowLayoutKey.self] = newValue }
    }
}

/// Side-by-side when there is room, stacked when the window is narrow.
struct AdaptiveColumns<Content: View>: View {
    @Environment(\.narrowLayout) private var narrow
    var spacing: CGFloat = 18
    var equalHeight = true
    @ViewBuilder var content: () -> Content

    var body: some View {
        if narrow {
            VStack(spacing: spacing, content: content)
        } else if equalHeight {
            HStack(alignment: .top, spacing: spacing, content: content)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            HStack(alignment: .top, spacing: spacing, content: content)
        }
    }
}

/// The main window: Apple's split view, so the sidebar and toolbar are the system's own Liquid Glass,
/// floating over the animated background.
struct ContentView: View {
    @Environment(UsageStore.self) private var store
    @State private var a11y = AccessibilityDisplay.shared
    @State private var showAccess = false
    @State private var showSetup = !Permissions.shared.setupDone

    var body: some View {
        let theme = Theme.current
        NavigationSplitView {
            Sidebar()
                .navigationSplitViewColumnWidth(min: 210, ideal: 232, max: 300)
        } detail: {
            Detail(showAccess: $showAccess)
        }
        .containerBackground(for: .window) {
            let mood = store.day.total > 0 ? store.day.focusScore / 100 : 0.6
            // Dark themes get the GPU galaxy; the light theme keeps its paper-and-bokeh background.
            if !Theme.current.isLight && GalaxyBackground.available {
                GalaxyBackground(mood: mood, themeID: store.themeID).ignoresSafeArea()
            } else {
                IsolatedCosmos(mood: mood, themeID: store.themeID).ignoresSafeArea()
            }
        }
        .id("\(store.themeID)-\(store.glassSurfaces)-\(a11y.reduceTransparency)-\(a11y.increaseContrast)")
        .preferredColorScheme(theme.isLight ? .light : .dark)
        .tint(theme.accent)
        .overlay {
            if store.showSettings {
                SettingsOverlay(showAccess: $showAccess)
            } else if store.showWrapped {
                WrappedOverlay()
            } else if showSetup {
                SetupOverlay {
                    Permissions.shared.setupDone = true
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) { showSetup = false }
                }
            }
        }
        .onChange(of: store.showSettings || store.showWrapped || showSetup, initial: true) { _, covered in Motion.shared.covered = covered }
        .overlay(alignment: .bottom) { ToastOverlay().padding(.bottom, 24) }
        .sheet(isPresented: $showAccess) { AccessGuide().environment(store) }
        .background(OpenWindowBridge())
    }
}

// MARK: - Detail

struct Detail: View {
    @Environment(UsageStore.self) private var store
    @Binding var showAccess: Bool
    @State private var toolbox = ToolboxStore.shared
    @State private var detailWidth: CGFloat = 1200

    private var narrow: Bool { detailWidth > 0 && detailWidth < 925 }   // AI & Code needs 860 between its margins

    var body: some View {
        let pad: CGFloat = narrow ? 18 : 30
        VStack(spacing: 0) {
            if fillsWindow {
                // Split-view tools manage their own scrolling, so each side scrolls on its own.
                VStack(spacing: 16) {
                    PageHeader()
                    ActiveNowStrip()
                    page.frame(maxHeight: .infinity, alignment: .top)
                }
                .frame(maxWidth: 1360, maxHeight: .infinity, alignment: .top)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, pad)
                .padding(.bottom, 24)
            } else {
                ScrollView(.vertical) {
                    VStack(spacing: 18) {
                        PageHeader()
                        ActiveNowStrip()
                        if store.needsAccess && (store.mode == .day || store.mode == .week) { AccessBanner(showAccess: $showAccess) }
                        page
                    }
                    .frame(maxWidth: 1360)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, pad)
                    .padding(.bottom, 30)
                }
                .scrollIndicators(.automatic)
            }
        }
        .environment(\.narrowLayout, narrow)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { detailWidth = $0 }
        .id(pageID)
        .transition(.opacity)
        .animation(.easeOut(duration: 0.2), value: pageID)
        .navigationTitle(Brand.name)
        .toolbar(removing: .title)
        .toolbar { DetailToolbar() }
    }

    private var fillsWindow: Bool { store.mode == .toolbox && (toolbox.open?.fillsWindow ?? false) }

    private var pageID: String { store.mode.rawValue + (store.mode == .toolbox ? (toolbox.open?.rawValue ?? "") : "") }

    @ViewBuilder private var page: some View {
        switch store.mode {
        case .day: DayScreen()
        case .week: WeekScreen()
        case .stack: StackScreen()
        case .tools: ToolsScreen()
        case .wellness: WellnessScreen()
        case .toolbox: ToolboxScreen()
        }
    }
}

/// Page controls live in the window toolbar, where macOS 26 draws them as Liquid Glass.
struct DetailToolbar: ToolbarContent {
    @Environment(UsageStore.self) private var store
    @State private var toolbox = ToolboxStore.shared

    var body: some ToolbarContent {
        if store.mode == .toolbox, toolbox.open != nil {
            ToolbarItem(placement: .navigation) {
                Button { withAnimation(.smooth) { toolbox.open = nil } } label: {
                    Label("All tools", systemImage: "chevron.backward")
                }
                .help("Back to all tools")
            }
        }
        // Everything after the flexible spacer sits on the trailing side of the toolbar.
        ToolbarSpacer(.flexible)
        if store.mode == .day || store.mode == .week {
            ToolbarItem(placement: .automatic) { DateNavigator() }
            if !store.isToday {
                ToolbarItem(placement: .automatic) {
                    Button("Today") { withAnimation(.smooth) { store.goToday() } }
                        .buttonStyle(.glassProminent)
                        .help("Go to today (⌘T)")
                }
            }
            ToolbarSpacer(.fixed, placement: .automatic)
            if store.mode == .week {
                ToolbarItem(placement: .automatic) {
                    Button { withAnimation(.smooth) { store.showWrapped = true } } label: { Label("Wrapped", systemImage: "gift") }
                        .help("Your week as a card you can share")
                }
            }
            ToolbarItem(placement: .automatic) {
                Button { Task { await store.reload() } } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                        .symbolEffect(.rotate, isActive: store.isLoading)
                }
                .help("Refresh (⌘R)")
            }
        }
        ToolbarItem(placement: .automatic) { SoundButton() }
        if store.mode == .toolbox, let tool = toolbox.open {
            ToolbarItem(placement: .automatic) {
                Button { toolbox.togglePin(tool) } label: {
                    Label(toolbox.isPinned(tool) ? "Pinned" : "Pin to Sidebar", systemImage: toolbox.isPinned(tool) ? "pin.fill" : "pin")
                        .labelStyle(.titleAndIcon)
                }
                .help(toolbox.isPinned(tool) ? "Unpin from the sidebar" : "Keep this tool in the sidebar")
            }
        }
    }
}

// MARK: - Sidebar

/// Tinted normally, white on the filled selection, where a tint close to the accent would vanish.
private struct SidebarIcon: View {
    var symbol: String
    var tint: Color
    @Environment(\.backgroundProminence) private var prominence
    var body: some View {
        Image(systemName: symbol).foregroundStyle(prominence == .increased ? .white : tint)
    }
}

struct Sidebar: View {
    @Environment(UsageStore.self) private var store
    @State private var toolbox = ToolboxStore.shared

    private var route: Binding<Route?> {
        Binding(
            get: {
                if store.mode == .toolbox { return toolbox.open.map(Route.tool) ?? .mode(.toolbox) }
                return .mode(store.mode)
            },
            set: { r in
                switch r {
                case .mode(let m)?: store.mode = m; if m == .toolbox { toolbox.open = nil }
                case .tool(let t)?: toolbox.show(t)
                case nil: break
                }
            })
    }

    var body: some View {
        List(selection: route) {
            Section("Insights") { modeRow(.day); modeRow(.week); modeRow(.stack) }
            Section("Wellbeing") { modeRow(.tools); modeRow(.wellness) }
            Section("Toolbox") {
                modeLabel("All Tools", .toolbox)
                    .badge(ToolID.allCases.count)
                    .tag(Route.mode(.toolbox))
                ForEach(toolbox.pinned, id: \.self) { tool in toolRow(tool, pinned: true) }
                    .onMove { toolbox.movePins(from: $0, to: $1) }
                    .dropDestination(for: String.self) { items, index in
                        for raw in items { if let t = ToolID(rawValue: raw) { toolbox.pin(t, at: index) } }
                    }
                if toolbox.pinned.isEmpty {
                    Text("Drag a tool here, or click the pin on its tile.")
                        .font(.caption).foregroundStyle(.secondary)
                        .selectionDisabled()
                        .dropDestination(for: String.self) { items, _ in
                            guard let raw = items.first, let t = ToolID(rawValue: raw) else { return false }
                            toolbox.pin(t, at: 0); return true
                        }
                }
            }
            if !toolbox.shortcuts.isEmpty {
                Section("Recent") {
                    ForEach(toolbox.shortcuts, id: \.self) { tool in toolRow(tool, pinned: false) }
                }
            }
        }
        .listStyle(.sidebar)

        .safeAreaInset(edge: .top, spacing: 0) {
            DaybenchWordmark()
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 18).padding(.top, 4).padding(.bottom, 8)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
            UpdateNote().padding(.horizontal, 10)
            Button { store.openSettings() } label: {
                HStack(spacing: 9) {
                    Circle().fill(statusColor).frame(width: 8, height: 8)
                        .shadow(color: statusColor.opacity(0.8), radius: 3)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(store.source.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                        Text(statusText).font(.system(size: 10.5)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "gearshape").foregroundStyle(.secondary)
                }
                .padding(.horizontal, 4).padding(.vertical, 3)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.glass)
            .tint(nil)
            .controlSize(.large)
            .help("Settings: data source, notifications, theme (⌘,)")
            .padding(10)
            }
        }
    }

    /// Icons take the theme's accent instead of the system blue.
    private func modeLabel(_ title: String, _ m: UsageStore.Mode) -> some View {
        Label { Text(title) } icon: { SidebarIcon(symbol: m.symbol, tint: Theme.current.accent) }
    }

    private func modeRow(_ m: UsageStore.Mode) -> some View {
        modeLabel(m.rawValue, m).tag(Route.mode(m))
    }

    private func toolRow(_ tool: ToolID, pinned: Bool) -> some View {
        Label {
            Text(tool.name)
        } icon: {
            SidebarIcon(symbol: tool.symbol, tint: tool.tint)
        }
        .badge(toolbox.liveBadge(tool).map { Text($0).monospacedDigit() })
        .tag(Route.tool(tool))
        .contextMenu {
            Button(pinned ? "Unpin from Sidebar" : "Pin to Sidebar", systemImage: pinned ? "pin.slash" : "pin") { toolbox.togglePin(tool) }
            if pinned {
                Divider()
                Button("Move Up", systemImage: "arrow.up") { toolbox.movePin(tool, by: -1) }
                    .disabled(toolbox.pinned.first == tool)
                Button("Move Down", systemImage: "arrow.down") { toolbox.movePin(tool, by: 1) }
                    .disabled(toolbox.pinned.last == tool)
            }
        }
        .draggable(tool.rawValue)
    }

    private var statusColor: Color {
        if store.source == .sample { return Category.ai.color }
        if store.needsAccess { return Category.social.color }
        return Category.connect.color
    }

    private var statusText: String {
        if store.source == .sample { return "Sample data" }
        if store.needsAccess { return "Not connected" }
        return store.source == .live ? "Live" : "Connected"
    }
}

// MARK: - Page header

struct PageHeader: View {
    @Environment(UsageStore.self) private var store
    @Environment(\.narrowLayout) private var narrow
    @State private var toolbox = ToolboxStore.shared

    var body: some View {
        let t = Theme.current
        let showSwitcher = (store.mode == .day || store.mode == .week) && !store.demo
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 14) {
                if store.mode == .toolbox, let tool = toolbox.open {
                    ToolGlyph(tool: tool, size: 40)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: narrow ? 24 : 28, weight: .semibold, design: t.numeralDesign)).foregroundStyle(Ink.c)
                    Text(subtitle).font(.system(size: 12.5)).foregroundStyle(Ink.o(0.5)).lineLimit(2)
                }
                Spacer()
                if showSwitcher && !narrow {
                    SourceSwitcher()
                }
            }
            if showSwitcher && narrow {
                SourceSwitcher()
            }
        }
        .padding(.top, 4)
        .padding(.bottom, 4)
        .transaction { $0.animation = nil }
    }

    private var title: String {
        switch store.mode {
        case .toolbox: toolbox.open?.name ?? "Toolbox"
        case .day: store.isToday ? "Today" : store.selectedDay.formatted(.dateTime.weekday(.wide).day().month(.wide))
        default: store.mode.rawValue
        }
    }

    private var subtitle: String {
        switch store.mode {
        case .day: "Where your time went, and how focused it was."
        case .week: "Seven days at a glance. Click a day to open it."
        case .stack: "Your AI assistants and editors: time, tokens and the loop between them."
        case .tools: "Protect deep work, set limits and track goals."
        case .wellness: "Water, stretches and eye breaks while you work."
        case .toolbox: toolbox.open?.blurb ?? "Small fixes for everyday Mac annoyances. Everything stays on this Mac."
        }
    }
}

/// Previous / next day with the date between, shown as one glass group in the toolbar.
struct DateNavigator: View {
    @Environment(UsageStore.self) private var store
    var body: some View {
        HStack(spacing: 2) {
            Button { withAnimation(.smooth) { store.step(-1) } } label: { Image(systemName: "chevron.left") }
                .help("Previous day (⌘←)")
            VStack(spacing: 0) {
                Text(store.dateTitle).font(.system(size: 13, weight: .semibold, design: Theme.current.numeralDesign))
                Text(store.dateSubtitle).font(.system(size: 9.5, weight: .medium)).foregroundStyle(.secondary)
            }
            .frame(minWidth: 170)
            .contentTransition(.numericText())
            Button { withAnimation(.smooth) { store.step(1) } } label: { Image(systemName: "chevron.right") }
                .disabled(!store.canStepForward)
                .help("Next day (⌘→)")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 6)
    }
}

struct ThemePicker: View {
    @Environment(UsageStore.self) private var store
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !compact {
                Text("THEME").font(.system(size: 10.5, weight: .bold)).tracking(1.4).foregroundStyle(.secondary)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 10)], spacing: 10) {
                ForEach(Theme.all) { th in
                    let on = store.themeID == th.id
                    Button { withAnimation(.smooth) { store.themeID = th.id } } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            ThemeSwatch(theme: th).frame(height: 58)
                            HStack {
                                Text(th.name).font(.system(size: 12.5, weight: .semibold))
                                Spacer()
                                if on { Image(systemName: "checkmark.circle.fill").foregroundStyle(th.accent) }
                            }
                            Text(th.tagline).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                        }
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(on ? th.accent : Color.primary.opacity(0.08), lineWidth: on ? 2 : 1))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

struct ThemeSwatch: View {
    var theme: Theme
    var body: some View {
        ZStack {
            theme.base
            RadialGradient(colors: [theme.glows[0].opacity(0.7), .clear], center: .topTrailing, startRadius: 0, endRadius: 90)
            RadialGradient(colors: [theme.glows[1].opacity(0.5), .clear], center: .bottomLeading, startRadius: 0, endRadius: 80)
            HStack(spacing: 3) {
                ForEach([Category.develop, .work, .create, .ai, .connect, .play], id: \.self) { c in
                    Capsule().fill(theme.color(c)).frame(width: 6, height: CGFloat(10 + (c.rawValue.count * 3) % 22))
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

// MARK: - Access

struct AccessBanner: View {
    @Environment(UsageStore.self) private var store
    @Binding var showAccess: Bool

    var body: some View {
        let t = Theme.current
        HStack(spacing: 14) {
            Image(systemName: "lock.shield")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(t.accent)
                .frame(width: 36, height: 36)
                .background(Circle().fill(t.accent.opacity(0.15)))
            VStack(alignment: .leading, spacing: 2) {
                Text("Connect your Screen Time history")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.c)
                Text("macOS keeps Screen Time behind Full Disk Access. Until it's on, Daybench shows live tracking\(store.liveSince.map { " (since \($0.formatted(.dateTime.month(.abbreviated).day())))" } ?? "").")
                    .font(.system(size: 11.5)).foregroundStyle(Ink.o(0.6))
                    .lineLimit(2)
            }
            Spacer()
            Button("Preview sample data") { store.demo = true }
                .softButton(compact: true)
            Button("Connect…") { showAccess = true }
                .accentButton(compact: true)
        }
        .glassCard(padding: 12)
        .transition(.move(edge: .top).combined(with: .opacity))
    }
}

struct AccessGuide: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(UsageStore.self) private var store
    @State private var poll: Timer?

    var body: some View {
        let t = Theme.current
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 12) {
                DaybenchMark().frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.hasFullDiskAccess ? "Screen Time is connected" : "Connect Screen Time")
                        .font(.system(size: 20, weight: .semibold, design: t.numeralDesign))
                    Text(store.hasFullDiskAccess ? "Full Disk Access is on for Daybench." : "Three steps, about 30 seconds. This window updates by itself.")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }

            if store.hasFullDiskAccess {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach([SourceKind.screenTime, .knowledge, .biome, .live], id: \.self) { k in
                        HStack(spacing: 10) {
                            Image(systemName: (store.status[k]?.isUsable ?? false) ? "checkmark.circle.fill" : "minus.circle")
                                .foregroundStyle((store.status[k]?.isUsable ?? false) ? Category.connect.color : .secondary)
                            Text(k.title).font(.system(size: 13, weight: .medium))
                            Spacer()
                            Text(describe(store.status[k] ?? .notChecked)).font(.system(size: 11.5)).foregroundStyle(.secondary)
                        }
                    }
                    if let hint = store.screenTimeHint {
                        Text(hint).font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color.primary.opacity(0.04)))
            } else {
                step(1, "Open Full Disk Access settings", "System Settings → Privacy & Security → Full Disk Access.") {
                    Button("Open Settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
                    }.accentButton(compact: true)
                }
                step(2, "Remove any old Daybench entry, then add Daybench", "If Daybench is already listed, select it and click − (an older build's entry no longer counts). Then drag Daybench in from the Finder window this button opens (or click +, press ⇧⌘G, type ~/Applications) and switch it on.") {
                    Button("Show Daybench in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                    }.softButton(compact: true)
                }
                step(3, "Relaunch Daybench if it doesn't connect", "Some macOS versions only apply the permission on the next launch.") {
                    Button("Relaunch") { Relauncher.relaunch() }.softButton(compact: true)
                }
            }

            Text("Daybench only reads these stores, on this Mac. Nothing is uploaded anywhere.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Done") { dismiss(); Task { await store.reload() } }
                    .accentButton(compact: true)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(26)
        .frame(width: 540)
        .animation(.smooth, value: store.hasFullDiskAccess)
        .onAppear {
            store.recheckAccess()
            poll = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
                MainActor.assumeIsolated { UsageStore.shared.recheckAccess() }
            }
        }
        .onDisappear { poll?.invalidate() }
    }

    private func describe(_ s: SourceStatus) -> String {
        switch s {
        case .ready(let n): "\(n) records"
        case .denied: "blocked"
        case .missing: "not on this Mac"
        case .empty: "no usage yet"
        case .failed: "unreadable"
        case .locked: "locked by macOS"
        case .notChecked: "checking…"
        }
    }

    private func step<B: View>(_ n: Int, _ title: String, _ detail: String, @ViewBuilder button: () -> B) -> some View {
        HStack(spacing: 14) {
            Text("\(n)")
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .frame(width: 28, height: 28)
                .background(Circle().fill(Theme.current.accent.opacity(0.2)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail).font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            button()
        }
    }
}

enum Relauncher {
    /// Passes the bundle path as a positional argument so special characters in the path are never expanded by the shell.
    nonisolated static func arguments(for path: String) -> [String] {
        ["-c", #"sleep 1; /usr/bin/open "$1""#, "--", path]
    }

    static func relaunch() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = arguments(for: Bundle.main.bundlePath)
        try? task.run()
        NSApp.terminate(nil)
    }
}

// MARK: - Source switcher

/// Switch which data Today and Week show, right where you're looking. Switching is for this session;
/// "Save as default" keeps it for next time.
struct SourceSwitcher: View {
    @Environment(UsageStore.self) private var store

    private static let options: [(SourceKind?, String, String)] = [
        (nil, "Auto", "sparkle.magnifyingglass"),
        (.screenTime, "Screen Time", SourceKind.screenTime.symbol),
        (.knowledge, "Knowledge", SourceKind.knowledge.symbol),
        (.biome, "Biome", SourceKind.biome.symbol),
        (.live, "Live", SourceKind.live.symbol)]

    var body: some View {
        let t = Theme.current
        VStack(alignment: .trailing, spacing: 6) {
            HStack(spacing: 8) {
                if store.preferredSource != store.savedSource {
                    Button { withAnimation(.smooth) { store.saveSourceAsDefault() } } label: {
                        Label("Save as default", systemImage: "pin")
                    }
                    .softButton(compact: true)
                    .help("Open Daybench with \(store.preferredSource?.title ?? "Automatic") from now on")
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
                GlassEffectContainer(spacing: 4) {
                    HStack(spacing: 4) {
                        ForEach(Self.options, id: \.1) { k, label, symbol in
                            let on = store.preferredSource == k
                            let usable = k == nil || store.availableSources.contains(k!)
                            Button { withAnimation(.smooth) { store.preferredSource = k } } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
                                    Text(label).font(.system(size: 11.5, weight: on ? .semibold : .medium))
                                    if store.savedSource == k {
                                        Circle().fill(on ? Color.white.opacity(0.9) : t.accent).frame(width: 4, height: 4)
                                    }
                                }
                            }
                            .softButton(compact: true, selected: on)
                            .disabled(!usable)
                            .opacity(usable ? 1 : 0.45)
                            .help(help(k, usable: usable))
                        }
                    }
                }
            }
            Text(caption)
                .font(.system(size: 10.5)).foregroundStyle(Ink.o(0.5))
                .contentTransition(.opacity)
        }
        .animation(.smooth(duration: 0.25), value: store.preferredSource)
        .animation(.smooth(duration: 0.25), value: store.savedSource)
    }

    private var caption: String {
        let current = store.preferredSource == nil ? "Automatic, using \(store.source.title)" : store.source.title
        let note: String
        switch store.source {
        case .screenTime: note = "Apple's own app-usage log"
        case .knowledge: note = "can have gaps"
        case .biome: note = "counts idle time too, so totals run high"
        case .live: note = "only since Daybench was installed"
        case .sample: note = "made-up week"
        }
        let saved = store.preferredSource == store.savedSource ? " · default" : ""
        return "\(current) · \(note)\(saved)"
    }

    private func help(_ k: SourceKind?, usable: Bool) -> String {
        guard let k else { return "Pick the most complete source automatically" }
        if !usable { return "\(k.title) has no data on this Mac right now" }
        return "Show \(k.title) data"
    }
}
