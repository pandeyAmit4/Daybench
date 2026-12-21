import AppKit
import SwiftUI
import Observation
import UserNotifications

// MARK: - Model

enum NudgeKind: String, CaseIterable {
    case water, stretch, eyes, focus, limit, shield, bedtime, info

    var label: String {
        switch self {
        case .water: "Hydration"
        case .stretch: "Movement"
        case .eyes: "Eyes"
        case .focus: "Focus"
        case .limit: "Limits"
        case .shield: "Shield"
        case .bedtime: "Wind down"
        case .info: "Daybench"
        }
    }

    var symbol: String {
        switch self {
        case .water: "drop.fill"
        case .stretch: "figure.cooldown"
        case .eyes: "eye"
        case .focus: "scope"
        case .limit: "hourglass"
        case .shield: "shield.lefthalf.filled"
        case .bedtime: "moon.stars.fill"
        case .info: "bell.badge.fill"
        }
    }

    @MainActor var tint: Color {
        switch self {
        case .water: Theme.current.water
        case .stretch: Category.connect.color
        case .eyes: Category.work.color
        case .focus: Theme.current.accent
        case .limit: Category.play.color
        case .shield: Category.social.color
        case .bedtime: Category.work.color
        case .info: Theme.current.accent
        }
    }

    var sound: String? {
        switch self {
        case .water: "Bottle"
        case .stretch: "Glass"
        case .eyes: "Tink"
        case .limit, .bedtime: "Purr"
        default: "Pop"
        }
    }
}

struct NudgeAction: Hashable {
    var id: String
    var title: String
    var primary = false
}

struct Nudge: Identifiable {
    var id = UUID()
    var kind: NudgeKind
    var title: String
    var body: String
    var actions: [NudgeAction] = []
    var detail: String? = nil     // e.g. a stretch symbol, or "3/8"
}

enum NudgeStyle: String, CaseIterable, Codable {
    case inApp, system, both
    var title: String {
        switch self {
        case .inApp: "In-app cards"
        case .system: "System banners"
        case .both: "Both"
        }
    }
    var blurb: String {
        switch self {
        case .inApp: "Animated cards slide in at the top right, with buttons you can use right there. No permission needed."
        case .system: "Standard macOS banners with artwork and action buttons. They're kept in Notification Center."
        case .both: "A Daybench card while you're here, plus a banner saved in Notification Center."
        }
    }
}

extension Theme {
    var water: Color { isLight ? Theme.hex(0x2F8FD8) : Theme.hex(0x5CC8FF) }
}

// MARK: - Center

@MainActor
@Observable
final class NudgeCardModel {
    var nudge: Nudge?
    var shown = false
    var hovering = false
    var elapsed: Double = 0
    let lifetime: Double = 16
}

@MainActor
@Observable
final class NudgeCenter {
    static let shared = NudgeCenter()
    /// Set by a SwiftUI view that can open windows; used when a nudge is clicked.
    static var openMain: (() -> Void)?

    var style: NudgeStyle {
        didSet { UserDefaults.standard.set(style.rawValue, forKey: "nudgeStyle") }
    }
    let model = NudgeCardModel()
    private var panel: NSPanel?
    private var hosting: NSHostingView<NudgeCardView>?
    private var queue: [Nudge] = []
    private var timer: Timer?

    private init() {
        style = NudgeStyle(rawValue: UserDefaults.standard.string(forKey: "nudgeStyle") ?? "") ?? .inApp
    }

    /// Cards that came up during a call, waiting for it to end.
    private var held: [(nudge: Nudge, systemID: String)] = []
    private var heldTimer: Timer?

    /// `answering` is for something you just did yourself, such as asking for a test: that never waits.
    func post(_ n: Nudge, systemID: String, answering: Bool = false) {
        if !answering, CallWatch.shared.isQuiet {
            held.removeAll { $0.nudge.title == n.title }
            held.append((n, systemID))
            if heldTimer == nil {
                heldTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { _ in
                    MainActor.assumeIsolated { NudgeCenter.shared.releaseHeld() }
                }
            }
            return
        }
        if style != .system { enqueue(n) }
        if style != .inApp { postSystem(n, id: systemID) }
    }

    private func releaseHeld() {
        guard !CallWatch.shared.isQuiet else { return }
        heldTimer?.invalidate(); heldTimer = nil
        let waiting = held
        held = []
        for h in waiting { post(h.nudge, systemID: h.systemID) }
    }

    func preview(_ kind: NudgeKind = .water) {
        let w = WellnessStore.shared
        let n: Nudge
        switch kind {
        case .stretch:
            let (r, why) = w.suggestion()
            n = Nudge(kind: .stretch, title: "Stretch: \(r.name)", body: why,
                      actions: [.init(id: "stretch.start:\(r.id)", title: "Start · \(Fmt.duration(TimeInterval(r.seconds)))", primary: true), .init(id: "snooze.10", title: "In 10 min")],
                      detail: r.stretches.first?.symbol)
        case .eyes:
            n = Nudge(kind: .eyes, title: "Give your eyes 20 seconds", body: "Look at something about 6 m (20 ft) away and blink slowly.",
                      actions: [.init(id: "eyes.start", title: "Guide me", primary: true), .init(id: "eyes.done", title: "Done")])
        default:
            n = Nudge(kind: .water, title: "Time for some water", body: "\(w.glassesToday) of \(w.settings.waterGoal) glasses so far. A few sips now keeps your focus up.",
                      actions: [.init(id: "water.log", title: "I drank a glass", primary: true), .init(id: "snooze.15", title: "In 15 min")])
        }
        post(n, systemID: "preview-\(Int(Date().timeIntervalSince1970))", answering: true)
    }

    // MARK: Card

    private func enqueue(_ n: Nudge) {
        if model.nudge == nil { present(n) } else if !queue.contains(where: { $0.title == n.title }) { queue.append(n) }
    }

    private func ensurePanel() -> NSPanel {
        if let p = panel { return p }
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 440, height: 200),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.isFloatingPanel = true
        p.becomesKeyOnlyIfNeeded = true
        let h = NSHostingView(rootView: NudgeCardView(model: model))
        h.sizingOptions = []
        p.contentView = h
        hosting = h
        panel = p
        return p
    }

    private func present(_ n: Nudge) {
        let p = ensurePanel()
        model.nudge = n
        model.elapsed = 0
        model.shown = false
        model.hovering = false
        hosting?.rootView = NudgeCardView(model: model)
        // Measure with a throwaway hosting view: the panel's own view has sizing turned off (to keep it
        // from resizing while it animates), so its fittingSize is zero, which put the card off-screen.
        var size = NSHostingView(rootView: NudgeCardView(model: model)).fittingSize
        if size.width < 200 || size.height < 60 { size = NSSize(width: 440, height: 200) }
        // The screen the pointer is on is the one the person is looking at.
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens.first
        if let vf = screen?.visibleFrame {
            p.setFrame(NSRect(x: vf.maxX - size.width - 4, y: vf.maxY - size.height - 4, width: size.width, height: size.height), display: true)
        }
        p.orderFrontRegardless()
        if let s = n.kind.sound, let sound = NSSound(named: s) { sound.volume = 0.35; sound.play() }
        DispatchQueue.main.async {
            withAnimation(.spring(duration: 0.6, bounce: 0.28)) { self.model.shown = true }
        }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
            MainActor.assumeIsolated {
                let c = NudgeCenter.shared
                guard c.model.nudge != nil, !c.model.hovering else { return }
                c.model.elapsed += 0.1
                if c.model.elapsed >= c.model.lifetime { c.dismiss() }
            }
        }
    }

    private var dismissing = false

    func dismiss() {
        // A second click while the card slides out would otherwise throw away the next one in the queue.
        guard !dismissing else { return }
        dismissing = true
        timer?.invalidate(); timer = nil
        withAnimation(.easeIn(duration: 0.28)) { model.shown = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) {
            self.dismissing = false
            self.model.nudge = nil
            self.panel?.orderOut(nil)
            if !self.queue.isEmpty { self.present(self.queue.removeFirst()) }
        }
    }

    // MARK: Actions

    func perform(_ action: String, kind: NudgeKind, userInfo: [AnyHashable: Any] = [:]) {
        let w = WellnessStore.shared
        switch action {
        case "water.log": w.logGlass()
        case "snooze.10": w.snooze(kind, minutes: 10)
        case "snooze.15": w.snooze(kind, minutes: 15)
        case "eyes.done": w.eyesDone()
        case "eyes.start": w.startRoutine(StretchLibrary.routine("eye-rest")!)
        case let a where a.hasPrefix("stretch.start"):
            let id = a.split(separator: ":").dropFirst().first.map(String.init) ?? (userInfo["routine"] as? String) ?? "desk-reset"
            w.startRoutine(StretchLibrary.routine(id) ?? StretchLibrary.routines[0])
        case let a where a.hasPrefix("limit.extend:"):
            if let id = UUID(uuidString: String(a.dropFirst("limit.extend:".count))) { ToolsStore.shared.extendLimit(id) }
        case "limit.extend":   // the same button on a macOS banner
            if let id = (userInfo["limit"] as? String).flatMap(UUID.init) { ToolsStore.shared.extendLimit(id) }
        case let a where a.hasPrefix("open.agent:"):
            AgentWatch.shared.open(String(a.dropFirst("open.agent:".count)))
        case "open.ai":
            NudgeCenter.openMain?()
            UsageStore.shared.mode = .stack
        case "open.health":
            NudgeCenter.openMain?()
            ToolboxStore.shared.show(.health)
        case "open", UNNotificationDefaultActionIdentifier:
            openApp(for: kind)
        default: break
        }
        if model.nudge != nil { dismiss() }
    }

    func openApp(for kind: NudgeKind) {
        let store = UsageStore.shared
        switch kind {
        case .water, .stretch, .eyes: store.mode = .wellness
        case .focus, .limit, .shield, .bedtime: store.mode = .tools
        case .info: break
        }
        NSApp.activate(ignoringOtherApps: true)
        if let open = Self.openMain { open() }
        else { NSApp.windows.first { $0.title == "Daybench" }?.makeKeyAndOrderFront(nil) }
    }

    // MARK: System banners

    func registerCategories() {
        let snooze10 = UNNotificationAction(identifier: "snooze.10", title: "Remind me in 10 min")
        let snooze15 = UNNotificationAction(identifier: "snooze.15", title: "Remind me in 15 min")
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: "water", actions: [UNNotificationAction(identifier: "water.log", title: "I drank a glass"), snooze15], intentIdentifiers: []),
            UNNotificationCategory(identifier: "stretch", actions: [UNNotificationAction(identifier: "stretch.start", title: "Start the stretch", options: [.foreground]), snooze10], intentIdentifiers: []),
            UNNotificationCategory(identifier: "eyes", actions: [UNNotificationAction(identifier: "eyes.start", title: "Guide me", options: [.foreground]),
                                                                 UNNotificationAction(identifier: "eyes.done", title: "Done")], intentIdentifiers: []),
            UNNotificationCategory(identifier: "limit.over", actions: [UNNotificationAction(identifier: "limit.extend", title: "15 more minutes")], intentIdentifiers: []),
        ])
    }

    private func postSystem(_ n: Nudge, id: String) {
        let content = UNMutableNotificationContent()
        content.title = n.title
        content.subtitle = n.kind.label
        content.body = n.body
        content.sound = .default
        content.categoryIdentifier = n.kind.rawValue
        content.threadIdentifier = n.kind.rawValue
        content.interruptionLevel = .active
        if let a = n.actions.first(where: { $0.id.hasPrefix("stretch.start:") }) {
            content.userInfo = ["routine": String(a.id.split(separator: ":").last ?? "desk-reset")]
        }
        if let a = n.actions.first(where: { $0.id.hasPrefix("limit.extend:") }) {
            content.categoryIdentifier = "limit.over"
            content.userInfo = ["limit": String(a.id.dropFirst("limit.extend:".count))]
        }
        if let att = attachment(for: n) { content.attachments = [att] }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    /// Renders the nudge's artwork to a PNG that macOS shows as the banner's thumbnail.
    private func attachment(for n: Nudge) -> UNNotificationAttachment? {
        let art = NudgeArt(kind: n.kind, detail: n.detail, size: 120, animated: false)
            .padding(20)
            .background(Theme.current.base)
            .environment(\.colorScheme, Theme.current.isLight ? .light : .dark)
        let r = ImageRenderer(content: art)
        r.scale = 2
        guard let cg = r.cgImage,
              let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("daybench-nudge-\(UUID().uuidString).png")
        guard (try? png.write(to: url)) != nil else { return nil }
        return try? UNNotificationAttachment(identifier: "art", url: url)
    }
}

/// Shows banners even while Daybench is in front, and routes banner buttons back into Daybench.
final class NotificationPresenter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationPresenter()
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let action = response.actionIdentifier
        let cat = response.notification.request.content.categoryIdentifier
        let info = response.notification.request.content.userInfo
        var details: [String: String] = [:]
        for k in ["routine", "limit"] { if let v = info[k] as? String { details[k] = v } }
        let passed = details
        Task { @MainActor in
            let kind = NudgeKind(rawValue: cat.split(separator: ".").first.map(String.init) ?? cat) ?? .info
            NudgeCenter.shared.perform(action, kind: kind, userInfo: passed)
        }
        completionHandler()
    }
}

// MARK: - Card view

struct NudgeCardView: View {
    let model: NudgeCardModel

    var body: some View {
        let t = Theme.current
        ZStack {
            if let n = model.nudge {
                card(n, t)
                    .offset(x: model.shown ? 0 : 460)
                    .opacity(model.shown ? 1 : 0)
            }
        }
        .padding(.top, 14).padding(.trailing, 14).padding(.leading, 30).padding(.bottom, 34)
        .preferredColorScheme(t.isLight ? .light : .dark)
    }

    private func card(_ n: Nudge, _ t: Theme) -> some View {
        let tint = n.kind.tint
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return HStack(alignment: .top, spacing: 14) {
            NudgeArt(kind: n.kind, detail: n.detail, size: 62, animated: true, live: true)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(n.kind == .info ? Brand.name.uppercased() : "\(Brand.name.uppercased()) · \(n.kind.label.uppercased())")
                        .font(.system(size: 9.5, weight: .bold)).tracking(1.3)
                        .foregroundStyle(tint)
                    Spacer()
                    Button { NudgeCenter.shared.dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                            .frame(width: 20, height: 20)
                            .background(Circle().fill(Ink.o(0.1)))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Ink.o(0.7))
                    .opacity(model.hovering ? 1 : 0.35)
                }
                Text(n.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Ink.c)
                Text(n.body)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Ink.o(0.72))
                    .fixedSize(horizontal: false, vertical: true)
                if !n.actions.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(n.actions, id: \.self) { a in
                            if a.primary {
                                Button(a.title) { NudgeCenter.shared.perform(a.id, kind: n.kind) }
                                    .buttonStyle(TintButtonStyle(tint: tint))
                            } else {
                                Button(a.title) { NudgeCenter.shared.perform(a.id, kind: n.kind) }
                                    .softButton(compact: true)
                            }
                        }
                    }
                    .padding(.top, 6)
                }
            }
        }
        .padding(16)
        .frame(width: 384, alignment: .leading)
        .background(shape.fill(t.base.mix(with: tint, by: t.isLight ? 0.06 : 0.1)))
        .overlay(shape.strokeBorder(LinearGradient(colors: [tint.opacity(0.75), tint.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
        .overlay(alignment: .bottom) {
            GeometryReader { geo in
                Capsule().fill(tint)
                    .frame(width: geo.size.width * max(0, 1 - model.elapsed / model.lifetime), height: 2)
                    .animation(.linear(duration: 0.1), value: model.elapsed)
            }
            .frame(height: 2)
            .padding(.horizontal, 24)
            .padding(.bottom, 1)
        }
        .clipShape(shape)
        .shadow(color: .black.opacity(t.isLight ? 0.18 : 0.5), radius: 18, y: 10)
        .contentShape(shape)
        .onHover { model.hovering = $0 }
        .onTapGesture { NudgeCenter.shared.perform("open", kind: n.kind) }
    }
}

struct TintButtonStyle: ButtonStyle {
    var tint: Color
    func makeBody(configuration: Configuration) -> some View {
        let t = Theme.current
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(t.isLight ? Color.white : t.base)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Capsule().fill(tint))
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - Artwork

/// Living icon for each kind of nudge. `animated: false` draws a still frame (for banner thumbnails).
struct NudgeArt: View {
    var kind: NudgeKind
    var detail: String?
    var size: CGFloat
    var animated = true
    /// The reminder card runs at full rate while it's on screen; elsewhere art follows the window's motion budget.
    var live = false

    var body: some View {
        if animated {
            TimelineView(.animation(minimumInterval: live ? 1.0 / 30.0 : Motion.shared.interval(front: 1.0 / 24.0, back: 1.0 / 3.0),
                                    paused: !live && Motion.shared.paused)) { tl in
                frame(tl.date.timeIntervalSinceReferenceDate)
            }
            .frame(width: size, height: size)
        } else {
            frame(1.2).frame(width: size, height: size)
        }
    }

    @ViewBuilder
    private func frame(_ t: Double) -> some View {
        let tint = kind.tint
        ZStack {
            Circle().fill(tint.opacity(0.14))
            Circle().strokeBorder(tint.opacity(0.45), lineWidth: 1)
            Circle()
                .trim(from: 0, to: 0.28)
                .stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(t * 50))
                .padding(3)
            glyph(t, tint)
        }
    }

    @ViewBuilder
    private func glyph(_ t: Double, _ tint: Color) -> some View {
        switch kind {
        case .water:
            WaterGlass(fill: max(0.25, WellnessStore.shared.waterProgress), color: tint, lineWidth: 1.5, time: t)
                .frame(width: size * 0.38, height: size * 0.5)
        case .stretch:
            Image(systemName: detail ?? "figure.cooldown")
                .font(.system(size: size * 0.42, weight: .medium))
                .foregroundStyle(tint)
                .rotationEffect(.degrees(sin(t * 1.6) * 9), anchor: .bottom)
                .scaleEffect(1 + 0.05 * sin(t * 1.6 + 1))
        case .eyes:
            let p = t.truncatingRemainder(dividingBy: 3.2)
            let blink = p < 0.22 ? max(0.08, abs(cos(p / 0.22 * .pi))) : 1
            Image(systemName: "eye.fill")
                .font(.system(size: size * 0.36, weight: .medium))
                .foregroundStyle(tint)
                .scaleEffect(x: 1, y: blink)
        case .focus:
            ZStack {
                Circle().stroke(tint.opacity(1 - (t * 0.6).truncatingRemainder(dividingBy: 1)), lineWidth: 1.5)
                    .scaleEffect(0.4 + 0.6 * (t * 0.6).truncatingRemainder(dividingBy: 1))
                    .frame(width: size * 0.6, height: size * 0.6)
                Image(systemName: "scope").font(.system(size: size * 0.36, weight: .medium)).foregroundStyle(tint)
            }
        case .limit:
            let phase = t.truncatingRemainder(dividingBy: 4)
            Image(systemName: "hourglass")
                .font(.system(size: size * 0.38, weight: .medium))
                .foregroundStyle(tint)
                .rotationEffect(.degrees(phase > 3.4 ? (phase - 3.4) / 0.6 * 180 : 0))
        case .bedtime:
            Image(systemName: "moon.stars.fill")
                .font(.system(size: size * 0.38, weight: .medium))
                .foregroundStyle(tint)
                .opacity(0.75 + 0.25 * sin(t * 1.4))
        case .shield, .info:
            Image(systemName: kind.symbol)
                .font(.system(size: size * 0.36, weight: .medium))
                .foregroundStyle(tint)
                .rotationEffect(.degrees(kind == .info ? sin(t * 5) * 8 * max(0, sin(t * 0.9)) : 0), anchor: .top)
        }
    }
}

/// A glass of water with a moving surface and rising bubbles.
struct WaterGlass: View, Animatable {
    var fill: Double
    var color: Color
    var lineWidth: CGFloat = 2
    var time: Double? = nil      // pass a time to draw one frame without its own timeline

    var animatableData: Double {
        get { fill }
        set { fill = newValue }
    }

    var body: some View {
        if let time {
            canvas(time)
        } else {
            TimelineView(.animation(minimumInterval: Motion.shared.interval(front: 1.0 / 24.0, back: 1.0 / 3.0), paused: Motion.shared.paused)) { tl in
                canvas(tl.date.timeIntervalSinceReferenceDate)
            }
        }
    }

    private func canvas(_ t: Double) -> some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            var glass = Path()
            glass.move(to: CGPoint(x: w * 0.03, y: h * 0.02))
            glass.addLine(to: CGPoint(x: w * 0.97, y: h * 0.02))
            glass.addLine(to: CGPoint(x: w * 0.86, y: h * 0.93))
            glass.addQuadCurve(to: CGPoint(x: w * 0.76, y: h), control: CGPoint(x: w * 0.85, y: h))
            glass.addLine(to: CGPoint(x: w * 0.24, y: h))
            glass.addQuadCurve(to: CGPoint(x: w * 0.14, y: h * 0.93), control: CGPoint(x: w * 0.15, y: h))
            glass.closeSubpath()

            let level = max(0, min(1, fill))
            let surface = h - h * 0.92 * level
            let amp = h * 0.022 * (level > 0 ? 1 : 0)

            func wave(_ phase: Double, _ freq: Double, _ a: CGFloat) -> Path {
                var p = Path()
                p.move(to: CGPoint(x: 0, y: h))
                let n = 24
                for i in 0...n {
                    let x = w * CGFloat(i) / CGFloat(n)
                    let y = surface + a * CGFloat(sin(Double(i) / Double(n) * .pi * 2 * freq + phase))
                    p.addLine(to: CGPoint(x: x, y: y))
                }
                p.addLine(to: CGPoint(x: w, y: h))
                p.closeSubpath()
                return p
            }

            ctx.drawLayer { l in
                l.clip(to: glass)
                if level > 0 {
                    l.fill(wave(t * 2.2 + 1.5, 1.3, amp), with: .color(color.opacity(0.4)))
                    l.fill(wave(t * 1.6, 1, amp * 0.8), with: .linearGradient(
                        Gradient(colors: [color.opacity(0.95), color.opacity(0.75)]),
                        startPoint: CGPoint(x: 0, y: surface), endPoint: CGPoint(x: 0, y: h)))
                    // bubbles
                    for i in 0..<6 {
                        let speed = 0.25 + Double(i) * 0.07
                        let k = (t * speed + Double(i) * 0.37).truncatingRemainder(dividingBy: 1)
                        let by = h - (h - surface) * CGFloat(k)
                        let bx = w * (0.3 + 0.4 * CGFloat((Double(i) * 0.618).truncatingRemainder(dividingBy: 1))) + CGFloat(sin(t * 2 + Double(i))) * w * 0.03
                        let r = max(1, w * 0.025 * CGFloat(0.6 + Double(i % 3) * 0.3))
                        l.opacity = 1 - k
                        l.stroke(Path(ellipseIn: CGRect(x: bx - r, y: by - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(0.75)), lineWidth: 0.8)
                    }
                }
            }
            ctx.stroke(glass, with: .color(Ink.o(0.65)), lineWidth: lineWidth)
            var shine = Path()
            shine.move(to: CGPoint(x: w * 0.2, y: h * 0.12))
            shine.addLine(to: CGPoint(x: w * 0.25, y: h * 0.78))
            ctx.stroke(shine, with: .color(.white.opacity(0.28)), style: StrokeStyle(lineWidth: max(1.5, lineWidth * 1.4), lineCap: .round))
        }
    }
}
