import SwiftUI
import AppKit

// MARK: - Registry
//
// To add a tool: add a case to `ToolID` and its entry in `info`. The compiler won't let you forget the second.
// The Toolbox, sidebar, search, command bar and menu bar all read from here.

enum ToolSection: String, CaseIterable {
    case everyday = "Everyday"
    case desk = "Your desk"
    case files = "Files & storage"
    case care = "Health & fixes"
    case dev = "System & projects"

    var symbol: String {
        switch self {
        case .everyday: "sun.max"
        case .desk: "macwindow.on.rectangle"
        case .files: "externaldrive"
        case .care: "stethoscope"
        case .dev: "network"
        }
    }
    var tint: Color {
        switch self {
        case .everyday: Theme.hex(0x7C8CFF)
        case .desk: Theme.hex(0xF5A524)
        case .files: Theme.hex(0x2FBF9B)
        case .care: Theme.hex(0xFF7A9A)
        case .dev: Theme.hex(0x4FA8FF)
        }
    }
}

struct ToolInfo {
    var name: String
    var symbol: String
    var section: ToolSection
    /// One sentence, as a person would say it.
    var blurb: String
    /// Words people might search for, including the apps they'd otherwise use.
    var keywords: String
    /// Tools with a list beside a detail pane take the full window height and scroll each side on its own.
    var fillsWindow = false
    /// Does its job on the spot from the menu bar, instead of opening its page.
    var quick: (@MainActor () -> Void)? = nil
    var view: @MainActor () -> AnyView
}

enum ToolID: String, CaseIterable, Identifiable, Codable {
    case keepAwake, clipboard, screenshots, textGrab, colorPicker
    case windows, sound, input, worldClock
    case storage, tidy, disks, converter
    case cleaner = "uninstaller"   // its first name, kept so pins from before still work
    case health, startup, battery, quickFixes
    case pulse, network, ports, timesheets

    var id: String { rawValue }

    var info: ToolInfo {
        switch self {
        case .keepAwake:
            ToolInfo(name: "Keep Awake", symbol: "cup.and.heat.waves.fill", section: .everyday,
                     blurb: "Stop your Mac from sleeping during downloads, talks or long builds.",
                     keywords: "caffeinate amphetamine sleep awake display", quick: { KeepAwake.shared.toggle() }) { AnyView(KeepAwakeView()) }
        case .clipboard:
            ToolInfo(name: "Clipboard", symbol: "list.clipboard.fill", section: .everyday,
                     blurb: "Everything you copied, searchable, and pasted into any app.",
                     keywords: "paste history copy maccy", quick: { ClipBar.shared.show() }) { AnyView(ClipboardView()) }
        case .screenshots:
            ToolInfo(name: "Screenshots", symbol: "camera.viewfinder", section: .everyday,
                     blurb: "Blur sensitive details in a screenshot, or pin one on screen while you work.",
                     keywords: "screenshot capture blur redact pixelate hide pin float overlay cleanshot") { AnyView(ScreenshotsView()) }
        case .textGrab:
            ToolInfo(name: "Text Grab", symbol: "text.viewfinder", section: .everyday,
                     blurb: "Copy the text out of anything on screen or in an image.",
                     keywords: "ocr screenshot text recognize image", quick: { TextGrabModel.shared.grabFromScreen() }) { AnyView(TextGrabView()) }
        case .colorPicker:
            ToolInfo(name: "Color Picker", symbol: "eyedropper.halffull", section: .everyday,
                     blurb: "Pick any color on screen and copy it as HEX, RGB or code.",
                     keywords: "eyedropper hex rgb colour design", quick: { ColorPickerModel.shared.pick() }) { AnyView(ColorPickerView()) }
        case .worldClock:
            ToolInfo(name: "World Clock", symbol: "globe", section: .desk,
                     blurb: "Times in other cities, and the best moment to call.",
                     keywords: "time zone timezone meeting city hours utc") { AnyView(WorldClockView()) }
        case .windows:
            ToolInfo(name: "Windows", symbol: "macwindow.on.rectangle", section: .desk,
                     blurb: "Move windows to halves, thirds and corners from the keyboard.",
                     keywords: "snap tile rectangle magnet resize arrange split screen") { AnyView(WindowsView()) }
        case .sound:
            ToolInfo(name: "Sound", symbol: "hifispeaker.fill", section: .desk,
                     blurb: "Switch speakers and microphone, and keep the good mic on calls.",
                     keywords: "audio output input airpods headphones volume switch microphone") { AnyView(SoundView()) }
        case .input:
            ToolInfo(name: "Keyboard & Mouse", symbol: "computermouse.fill", section: .desk,
                     blurb: "Stop accidental ⌘Q, and flip the mouse wheel but not the trackpad.",
                     keywords: "quit accidental command q scroll reverse natural direction wheel") { AnyView(InputView()) }
        case .storage:
            ToolInfo(name: "Storage", symbol: "internaldrive.fill", section: .files,
                     blurb: "See what's filling your disk and clear it safely.",
                     keywords: "disk space full large files cleanup system data") { AnyView(StorageView()) }
        case .cleaner:
            ToolInfo(name: "Cleaner", symbol: "bubbles.and.sparkles.fill", section: .files,
                     blurb: "Remove apps, leftovers, old installers and large files, and see what's using your memory.",
                     keywords: "uninstaller uninstall remove delete app leftovers appcleaner orphan cache cleanup clean junk library installer dmg pkg large big files memory ram free", fillsWindow: true) { AnyView(CleanerView()) }
        case .tidy:
            ToolInfo(name: "Tidy Folders", symbol: "folder.fill.badge.gearshape", section: .files,
                     blurb: "Sort loose files in Downloads or on the Desktop, with undo.",
                     keywords: "downloads desktop clean organize sort mess declutter") { AnyView(TidyView()) }
        case .converter:
            ToolInfo(name: "Converter", symbol: "arrow.triangle.2.circlepath", section: .files,
                     blurb: "Turn HEIC into JPEG, and shrink images, PDFs and videos.",
                     keywords: "heic jpg jpeg png compress resize pdf smaller video mov mp4 exif location") { AnyView(ConverterView()) }
        case .disks:
            ToolInfo(name: "Disks", symbol: "eject.fill", section: .files,
                     blurb: "Eject drives, and see which app is blocking an eject.",
                     keywords: "eject usb drive unmount in use") { AnyView(DisksView()) }
        case .health:
            ToolInfo(name: "Health Check", symbol: "stethoscope", section: .care,
                     blurb: "One score for how your Mac is doing, with a fix for each problem.",
                     keywords: "score checkup maintenance cleanup startup login items battery storage cpu slow") { AnyView(HealthCheckView()) }
        case .startup:
            ToolInfo(name: "Startup Items", symbol: "power", section: .care,
                     blurb: "See what starts by itself and switch off what you don't need.",
                     keywords: "login launch agents daemons background boot autostart") { AnyView(StartupView()) }
        case .battery:
            ToolInfo(name: "Battery", symbol: "battery.75percent", section: .care,
                     blurb: "Health, cycle count, charger and what's keeping your Mac awake.",
                     keywords: "health cycles charge power sleep pmset assertions") { AnyView(BatteryView()) }
        case .pulse:
            ToolInfo(name: "System Pulse", symbol: "waveform.path.ecg", section: .dev,
                     blurb: "CPU, memory and network right now, and what's using them.",
                     keywords: "cpu memory ram activity monitor processes stats") { AnyView(PulseView()) }
        case .quickFixes:
            ToolInfo(name: "Quick Fixes", symbol: "wand.and.stars", section: .care,
                     blurb: "One-click fixes, and hidden Finder and Dock settings.",
                     keywords: "finder dock hidden files dns restart screenshots defaults tweaks") { AnyView(QuickFixesView()) }
        case .network:
            ToolInfo(name: "Network", symbol: "wifi", section: .dev,
                     blurb: "Test your connection speed and check your Wi-Fi.",
                     keywords: "internet speed test wifi ip") { AnyView(NetworkView()) }
        case .ports:
            ToolInfo(name: "Ports", symbol: "point.3.connected.trianglepath.dotted", section: .dev,
                     blurb: "See what's running on each port and stop it.",
                     keywords: "lsof localhost kill process developer server") { AnyView(PortsView()) }
        case .timesheets:
            ToolInfo(name: "Timesheets", symbol: "clock.badge.checkmark", section: .dev,
                     blurb: "Hours, AI tokens and commits per project, ready to invoice.",
                     keywords: "invoice hours billing project git commits csv time tracking client") { AnyView(TimesheetView()) }
        }
    }

    var name: String { info.name }
    var symbol: String { info.symbol }
    var section: ToolSection { info.section }
    var blurb: String { info.blurb }
    var keywords: String { info.keywords }
    var fillsWindow: Bool { info.fillsWindow }
    var tint: Color { info.section.tint }

    /// From the menu bar: do the job right away if that makes sense, otherwise open its page.
    @MainActor func act() {
        if let quick = info.quick { quick() } else { NudgeCenter.openMain?(); ToolboxStore.shared.show(self) }
    }
}

// MARK: - Store

@MainActor @Observable
final class ToolboxStore {
    static let shared = ToolboxStore()

    var open: ToolID?
    var query = ""
    // Sample data has pins and recent tools of its own, so trying it out never touches yours.
    private var demo: Bool { UsageStore.shared.demo }
    private var demoRecents: [ToolID] = [.clipboard, .timesheets, .battery]
    private var demoPins: [ToolID] = [.cleaner, .textGrab]
    private var savedRecents: [ToolID] = (UserDefaults.standard.stringArray(forKey: "toolbox.recents") ?? []).compactMap(ToolID.init)

    private(set) var recents: [ToolID] {
        get { demo ? demoRecents : savedRecents }
        set { if demo { demoRecents = newValue } else { savedRecents = newValue } }
    }

    func show(_ tool: ToolID) {
        UsageStore.shared.mode = .toolbox
        open = tool
        // Keep the sidebar steady: only a tool that isn't listed yet moves in at the top.
        guard !recents.contains(tool) else { return }
        recents.insert(tool, at: 0)
        recents = Array(recents.prefix(4))
        if !demo { UserDefaults.standard.set(recents.map(\.rawValue), forKey: "toolbox.recents") }
    }

    /// Tools the person pinned to the sidebar, in their chosen order.
    private(set) var pinned: [ToolID] {
        get { demo ? demoPins : savedPins }
        set { if demo { demoPins = newValue } else { savedPins = newValue } }
    }
    private var savedPins: [ToolID] = startingPins(UserDefaults.standard.stringArray(forKey: "toolbox.pinned"))

    /// The Cleaner is pinned until someone changes their pins. An empty list means they took it off, so it stays off.
    nonisolated static func startingPins(_ saved: [String]?) -> [ToolID] { saved.map { $0.compactMap(ToolID.init) } ?? [.cleaner] }

    func isPinned(_ t: ToolID) -> Bool { pinned.contains(t) }

    func togglePin(_ t: ToolID) {
        withAnimation(.smooth(duration: 0.25)) {
            if let i = pinned.firstIndex(of: t) { pinned.remove(at: i) } else { pinned.append(t) }
        }
        savePins()
        Toast.shared.show(isPinned(t) ? "\(t.name) pinned to the sidebar" : "\(t.name) unpinned")
    }

    func movePin(_ t: ToolID, by offset: Int) {
        guard let i = pinned.firstIndex(of: t) else { return }
        let j = max(0, min(pinned.count - 1, i + offset))
        guard i != j else { return }
        withAnimation(.smooth(duration: 0.25)) { pinned.swapAt(i, j) }
        savePins()
    }

    /// Moves a dragged pin to sit where another pin is.
    func movePin(_ t: ToolID, to target: ToolID) {
        guard let from = pinned.firstIndex(of: t), let to = pinned.firstIndex(of: target), from != to else { return }
        withAnimation(.smooth(duration: 0.25)) {
            pinned.remove(at: from)
            pinned.insert(t, at: to)
        }
        savePins()
    }

    /// Pins a tool at a position (dropping onto the sidebar list), or moves it there if already pinned.
    func pin(_ t: ToolID, at index: Int) {
        withAnimation(.smooth(duration: 0.25)) {
            if let from = pinned.firstIndex(of: t) {
                pinned.remove(at: from)
                pinned.insert(t, at: min(from < index ? index - 1 : index, pinned.count))
            } else {
                pinned.insert(t, at: min(index, pinned.count))
            }
        }
        savePins()
    }

    func movePins(from offsets: IndexSet, to index: Int) {
        pinned.move(fromOffsets: offsets, toOffset: index)
        savePins()
    }

    func replacePins(_ tools: [ToolID]) {
        pinned = tools
        savePins()
    }

    private func savePins() { if demo { return }; UserDefaults.standard.set(pinned.map(\.rawValue), forKey: "toolbox.pinned") }

    /// Unpinned tools shown under "Recent": anything running, then the last ones opened.
    var shortcuts: [ToolID] {
        var list: [ToolID] = []
        if KeepAwake.shared.isOn && !isPinned(.keepAwake) { list.append(.keepAwake) }
        for t in recents where !list.contains(t) && !isPinned(t) { list.append(t) }
        return Array(list.prefix(3))
    }

    func liveBadge(_ tool: ToolID) -> String? {
        switch tool {
        case .keepAwake where KeepAwake.shared.isOn:
            return KeepAwake.shared.remaining.map { Fmt.clock($0) } ?? "On"
        default: return nil
        }
    }

    /// One short line of live state for a tile, when there's something worth saying.
    func status(_ tool: ToolID) -> String? {
        let demo = UsageStore.shared.demo
        switch tool {
        case .battery where demo: return "82% · health 96%"   // sample data shows nothing about the real Mac
        case .storage where demo: return "\(Fmt.bytes(512_000_000_000)) free"
        case .keepAwake:
            return KeepAwake.shared.isOn ? (KeepAwake.shared.remaining.map { "On · \(Fmt.clock($0)) left" } ?? "On until you turn it off") : nil
        case .battery:
            guard let b = BatteryInfo.read() else { return nil }
            return b.health.map { "\(b.percent)% · health \(Int(($0 * 100).rounded()))%" } ?? "\(b.percent)%"
        case .clipboard:
            let c = ClipboardStore.shared
            return c.enabled ? "\(c.items.count) items" : nil
        case .screenshots:
            let n = ScreenshotPinStore.shared.pins.count
            return n > 0 ? "\(n) pinned" : nil
        case .windows: return HotKey.shared.windowsOn ? "Shortcuts on" : nil
        case .input: return InputTweaks.shared.running ? "On" : nil
        case .storage:
            guard let free = DiskSpace.root()?.free else { return nil }
            return "\(Fmt.bytes(free)) free"
        default: return nil
        }
    }
}

// MARK: - Toolbox home

struct ToolboxScreen: View {
    @State private var box = ToolboxStore.shared

    var body: some View {
        if let tool = box.open {
            ToolDetail(tool: tool)
        } else {
            let q = box.query.trimmingCharacters(in: .whitespaces).lowercased()
            let matches = ToolID.allCases.filter { q.isEmpty || "\($0.name) \($0.blurb) \($0.keywords)".lowercased().contains(q) }
            VStack(alignment: .leading, spacing: 26) {
                ForEach(ToolSection.allCases, id: \.self) { section in
                    let tools = matches.filter { $0.section == section }
                    if !tools.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Label(section.rawValue.uppercased(), systemImage: section.symbol)
                                .font(.system(size: 11, weight: .semibold)).tracking(1.6)
                                .foregroundStyle(Ink.o(0.5))
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 270), spacing: 12)], spacing: 12) {
                                ForEach(tools) { ToolTile(tool: $0) }
                            }
                        }
                    }
                }
                if matches.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "magnifyingglass").font(.system(size: 26)).foregroundStyle(Ink.o(0.3))
                        Text("No tool matches “\(box.query)”").font(.system(size: 13)).foregroundStyle(Ink.o(0.5))
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 60)
                }
            }
            // The system search field, drawn in the toolbar as Liquid Glass.
            .searchable(text: $box.query, placement: .toolbar, prompt: "Find a tool")
            .onSubmit(of: .search) {
                if let first = matches.first { box.query = ""; box.show(first) }
            }
        }
    }
}

struct ToolGlyph: View {
    var tool: ToolID
    var size: CGFloat = 38
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
        Image(systemName: tool.symbol)
            .font(.system(size: size * 0.44, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(shape.fill(LinearGradient(colors: [tool.tint, tool.tint.mix(with: .black, by: 0.28)], startPoint: .top, endPoint: .bottom)))
            .overlay(shape.strokeBorder(.white.opacity(0.18), lineWidth: 1))
    }
}

struct ToolTile: View {
    var tool: ToolID
    @State private var hover = false
    @State private var box = ToolboxStore.shared

    var body: some View {
        Button { box.show(tool) } label: {
            HStack(alignment: .top, spacing: 13) {
                ToolGlyph(tool: tool, size: 40)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(tool.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Ink.c).lineLimit(1)
                        Spacer(minLength: 4)
                        if hover || box.isPinned(tool) {
                            Button { box.togglePin(tool) } label: {
                                Image(systemName: box.isPinned(tool) ? "pin.fill" : "pin")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(box.isPinned(tool) ? Theme.current.accent : Ink.o(0.55))
                                    .frame(width: 20, height: 18).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help(box.isPinned(tool) ? "Unpin from the sidebar and menu bar" : "Pin to the sidebar and menu bar")
                        }
                    }
                    .frame(height: 18)
                    Text(tool.blurb).font(.system(size: 12)).foregroundStyle(Ink.o(0.6))
                        .lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading)
                    if let s = box.status(tool) {
                        Text(s).font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(tool.tint).lineLimit(1)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .modifier(TileSurface(tint: tool.tint, hover: hover))
            .scaleEffect(hover ? 1.01 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
        .contextMenu {
            Button(box.isPinned(tool) ? "Unpin from Sidebar" : "Pin to Sidebar", systemImage: box.isPinned(tool) ? "pin.slash" : "pin") { box.togglePin(tool) }
        }
        .draggable(tool.rawValue) {
            HStack(spacing: 8) { ToolGlyph(tool: tool, size: 26); Text(tool.name).font(.system(size: 13, weight: .semibold)) }
                .padding(8)
        }
    }
}

struct TileSurface: ViewModifier {
    var tint: Color
    var hover: Bool
    func body(content: Content) -> some View {
        let t = Theme.current
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        if Surface.effectiveGlass {
            content
                .glassEffect(.regular.tint(hover ? tint.opacity(0.22) : t.glassTint).interactive(), in: shape)
                .overlay(Surface.highContrast ? shape.strokeBorder(hover ? tint : t.borderStroke, lineWidth: t.borderWidth) : nil)
        } else {
            content
                .background(shape.fill(t.solidFill).shadow(color: .black.opacity(hover ? 0.3 : 0.15), radius: hover ? 10 : 4, y: hover ? 5 : 2))
                .overlay(shape.strokeBorder(hover ? tint.opacity(Surface.highContrast ? 0.9 : 0.6) : t.borderStroke, lineWidth: t.borderWidth))
        }
    }
}

struct ToolDetail: View {
    var tool: ToolID
    var body: some View { tool.info.view().id(tool) }
}

// MARK: - Shared building blocks

/// A titled card used by every tool page.
struct ToolCard<Content: View, Accessory: View>: View {
    var title: String
    var symbol: String
    @ViewBuilder var accessory: () -> Accessory
    @ViewBuilder var content: () -> Content

    init(_ title: String, symbol: String, @ViewBuilder accessory: @escaping () -> Accessory = { EmptyView() }, @ViewBuilder content: @escaping () -> Content) {
        self.title = title; self.symbol = symbol; self.accessory = accessory; self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    CardHeader(title: title, symbol: symbol)
                    accessory()
                }
                VStack(alignment: .leading, spacing: 8) {
                    CardHeader(title: title, symbol: symbol)
                    FlowRow(spacing: 8) { accessory() }
                }
            }
            content()
        }
        .glassCard(padding: 20)
    }
}

/// Title and explanation on the left, switch on the right.
struct SwitchRow: View {
    var title: String
    var detail: String? = nil
    @Binding var isOn: Bool
    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.c)
                if let detail {
                    Text(detail).font(.system(size: 11.5)).foregroundStyle(Ink.o(0.5)).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Toggle("", isOn: $isOn).labelsHidden().toggleStyle(.switch)
        }
    }
}

/// Label on the left, value on the right.
struct InfoRow: View {
    var label: String
    var value: String
    var tint: Color? = nil
    var body: some View {
        HStack {
            Text(label).font(.system(size: 12.5)).foregroundStyle(Ink.o(0.6))
            Spacer()
            Text(value).font(.system(size: 12.5, weight: .semibold)).monospacedDigit().foregroundStyle(tint ?? Ink.c)
                .textSelection(.enabled)
        }
        .padding(.vertical, 3)
    }
}

/// Big number with a caption, for the top of a tool page.
struct BigStat: View {
    var value: String
    var caption: String
    var tint: Color? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(size: 30, weight: .regular, design: Theme.current.numeralDesign)).monospacedDigit()
                .foregroundStyle(tint ?? Ink.c).contentTransition(.numericText())
            Text(caption).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Ink.o(0.5))
        }
    }
}

/// Short-lived confirmation text ("Copied") that fades away.
@MainActor @Observable
final class Toast {
    static let shared = Toast()
    var message: String?
    private var task: Task<Void, Never>?
    func show(_ m: String) {
        // From the command bar or the menu bar you're in another app, where a message inside the window goes unseen.
        let inFront = NSWorkspace.shared.frontmostApplication?.processIdentifier == ProcessInfo.processInfo.processIdentifier
        guard inFront, Motion.shared.visible else { ToastHUD.show(m); return }
        withAnimation(.smooth) { message = m }
        task?.cancel()
        task = Task { try? await Task.sleep(for: .seconds(1.8)); if !Task.isCancelled { withAnimation(.smooth) { message = nil } } }
    }
}

struct ToastOverlay: View {
    @State private var toast = Toast.shared
    var body: some View {
        if let m = toast.message {
            ToastLabel(message: m).transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

private struct ToastLabel: View {
    var message: String
    var body: some View {
        Label(message, systemImage: "checkmark.circle.fill")
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(Theme.current.isLight ? Color.white : Theme.current.base)
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(Capsule().fill(Theme.current.accent))
            .shadow(color: .black.opacity(0.3), radius: 6, y: 3)
    }
}

/// The same message near the bottom of the screen, over whatever app you're in. Never takes focus or clicks.
@MainActor
private enum ToastHUD {
    private static var panel: NSPanel?
    private static var hide: Task<Void, Never>?

    static func show(_ m: String) {
        let p = panel ?? {
            let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.level = .statusBar
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.hidesOnDeactivate = false
            p.ignoresMouseEvents = true
            return p
        }()
        panel = p
        let view = NSHostingView(rootView: ToastLabel(message: m).fixedSize().padding(16))
        let size = view.fittingSize
        p.contentView = view
        let mouse = NSEvent.mouseLocation
        guard let vf = (NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main)?.visibleFrame else { return }
        p.setFrame(NSRect(x: vf.midX - size.width / 2, y: vf.minY + 48, width: size.width, height: size.height), display: true)
        p.alphaValue = 1
        p.orderFrontRegardless()
        hide?.cancel()
        hide = Task {
            try? await Task.sleep(for: .seconds(2.4))
            guard !Task.isCancelled else { return }
            await NSAnimationContext.runAnimationGroup { $0.duration = 0.25; p.animator().alphaValue = 0 }
            if !Task.isCancelled { p.orderOut(nil) }
        }
    }
}

enum Pasteboard {
    @MainActor static func copy(_ s: String, toast: String? = "Copied") {
        ClipboardStore.shared.ignoreNextChange()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
        if let toast { Toast.shared.show(toast) }
    }
}

// MARK: - Shell

enum Shell {
    /// Runs a command off the main thread and returns stdout and the exit code.
    static func run(_ path: String, _ args: [String]) async -> (out: String, status: Int32) {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: path)
                p.arguments = args
                let pipe = Pipe()
                p.standardOutput = pipe
                p.standardError = FileHandle.nullDevice
                do { try p.run() } catch { cont.resume(returning: ("", -1)); return }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                cont.resume(returning: (String(decoding: data, as: UTF8.self), p.terminationStatus))
            }
        }
    }

    /// Builds osascript arguments that pass the shell command via argv so quotes, backslashes and newlines need no escaping.
    static func adminArgs(for command: String) -> [String] {
        ["-e", "on run argv", "-e", "do shell script (item 1 of argv) with administrator privileges", "-e", "end run", "--", command]
    }

    /// Runs a shell command with an administrator prompt drawn by macOS. Daybench never sees the password.
    static func runAsAdmin(_ command: String) async -> Bool {
        let r = await run("/usr/bin/osascript", adminArgs(for: command))
        return r.status == 0
    }
}

extension Fmt {
    /// Memory is counted in 1024s, like Activity Monitor and Apple's own "16 GB".
    static func memory(_ b: UInt64) -> String { memoryFormatter.string(fromByteCount: Int64(clamping: b)) }
    private static let memoryFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .memory
        f.allowsNonnumericFormatting = false
        return f
    }()
    private static let byteFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowsNonnumericFormatting = false
        return f
    }()
    static func bytes(_ b: Int64) -> String { byteFormatter.string(fromByteCount: b) }
    static func clock(_ t: TimeInterval) -> String {
        let s = Int(t.rounded())
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }
}

// MARK: - Review, then move to Trash

struct TrashCandidate: Identifiable, Hashable {
    var url: URL
    var size: Int64
    var note: String? = nil
    var checked = true
    /// Shown instead of the file's name, when that says little.
    var title: String? = nil
    /// Files that are only of use together with this one. They move once it has.
    var also: [URL] = []
    var id: URL { url }

    /// Moves it to the Trash, and then what belongs to it. False if any of it stayed.
    func trash() -> Bool {
        let fm = FileManager.default
        guard (try? fm.trashItem(at: url, resultingItemURL: nil)) != nil else { return false }
        return also.reduce(true) { ok, u in (try? fm.trashItem(at: u, resultingItemURL: nil)) != nil && ok }
    }
}

/// Every tool that removes files goes through this sheet: the person sees exactly what will move, and it only ever goes to the Trash.
struct TrashReviewSheet: View {
    var title: String
    var detail: String
    @State var items: [TrashCandidate]
    /// Items whose size isn't known yet. They're added up while the sheet is open.
    @State var unmeasured: Set<URL> = []
    var onDone: (_ moved: Int, _ failed: [String]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var working = false

    var body: some View {
        let t = Theme.current
        let chosen = items.filter(\.checked)
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 18, weight: .semibold))
                Text(detail).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            ScrollView {
                // Lazy, so a list of a hundred caches opens at once instead of loading every icon first.
                LazyVStack(spacing: 2) {
                    ForEach($items) { $item in
                        HStack(spacing: 10) {
                            Toggle("", isOn: $item.checked).labelsHidden().toggleStyle(.checkbox)
                            Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path)).resizable().frame(width: 20, height: 20)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.title ?? item.url.lastPathComponent).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                                Text(item.note ?? item.url.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                                    .font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                            }
                            Spacer()
                            if unmeasured.contains(item.url) { ProgressView().controlSize(.mini) }
                            else { Text(Fmt.bytes(item.size)).font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary) }
                        }
                        .padding(.vertical, 5).padding(.horizontal, 6)
                    }
                }
            }
            .frame(maxHeight: 340)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.04)))
            HStack {
                Label("Items go to the Trash, so you can put them back.", systemImage: "arrow.uturn.backward.circle")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { dismiss() }.softButton(compact: true).keyboardShortcut(.cancelAction).disabled(working)
                Button {
                    working = true
                    Task {
                        let (moved, failed) = await Task.detached(priority: .userInitiated) { () -> (Int, [String]) in
                            var moved = 0
                            var failed: [String] = []
                            for c in chosen {
                                if c.trash() { moved += 1 } else { failed.append(c.url.lastPathComponent) }
                            }
                            return (moved, failed)
                        }.value
                        onDone(moved, failed)
                        dismiss()
                    }
                } label: {
                    if working {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("Moving to Trash…")
                        }
                    } else {
                        Text(chosen.isEmpty ? "Move to Trash" : "Move \(chosen.count) to Trash · \(Fmt.bytes(chosen.reduce(0) { $0 + $1.size }))")
                    }
                }
                .accentButton(compact: true)
                .disabled(chosen.isEmpty || working)
            }
        }
        .padding(22)
        .frame(width: 600)
        .tint(t.accent)
        .task {
            // Rows stay where they are, so nothing moves under the pointer.
            for u in items.map(\.url) where unmeasured.contains(u) && !Task.isCancelled {
                let size = await FileSize.ofAsync(u)
                if let i = items.firstIndex(where: { $0.url == u }) { items[i].size = size }
                unmeasured.remove(u)
            }
        }
    }
}

enum FileSize {
    /// Allocated size of a file or folder (walks folders). Runs on the calling thread, so call it off the main thread.
    static func of(_ url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .isDirectoryKey]
        guard let v = try? url.resourceValues(forKeys: keys) else { return 0 }
        if v.isDirectory != true { return Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0) }
        var total: Int64 = 0
        if let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys), options: [], errorHandler: { _, _ in true }) {
            for case let f as URL in e {
                if let r = try? f.resourceValues(forKeys: keys), r.isDirectory != true {
                    total += Int64(r.totalFileAllocatedSize ?? r.fileAllocatedSize ?? 0)
                }
            }
        }
        return total
    }

    static func ofAsync(_ url: URL) async -> Int64 {
        await withCheckedContinuation { c in DispatchQueue.global(qos: .utility).async { c.resume(returning: of(url)) } }
    }
}
