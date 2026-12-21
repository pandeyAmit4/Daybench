import AppKit
import ApplicationServices
import SwiftUI

// MARK: - Moves

/// Where a window can go. Pressing the same one again steps through its other sizes.
enum Snap: String, CaseIterable, Identifiable {
    case left, right, top, bottom, topLeft, topRight, bottomLeft, bottomRight, maximize, center, nextDisplay, restore
    var id: String { rawValue }

    var title: String {
        switch self {
        case .left: "Left half"
        case .right: "Right half"
        case .top: "Top half"
        case .bottom: "Bottom half"
        case .topLeft: "Top left"
        case .topRight: "Top right"
        case .bottomLeft: "Bottom left"
        case .bottomRight: "Bottom right"
        case .maximize: "Fill the screen"
        case .center: "Center"
        case .nextDisplay: "Next display"
        case .restore: "Put it back"
        }
    }

    /// As a sentence, for the command bar.
    var command: String {
        switch self {
        case .maximize: "Fill the screen with this window"
        case .center: "Center this window"
        case .nextDisplay: "Move this window to the next display"
        case .restore: "Put this window back where it was"
        default: "Move this window to the \(title.lowercased())"
        }
    }

    var symbol: String {
        switch self {
        case .left: "rectangle.lefthalf.filled"
        case .right: "rectangle.righthalf.filled"
        case .top: "rectangle.tophalf.filled"
        case .bottom: "rectangle.bottomhalf.filled"
        case .topLeft: "rectangle.inset.topleft.filled"
        case .topRight: "rectangle.inset.topright.filled"
        case .bottomLeft: "rectangle.inset.bottomleft.filled"
        case .bottomRight: "rectangle.inset.bottomright.filled"
        case .maximize: "rectangle.fill"
        case .center: "rectangle.center.inset.filled"
        case .nextDisplay: "display.2"
        case .restore: "arrow.uturn.backward"
        }
    }

    /// How many sizes pressing it repeatedly goes through: a half, two thirds, a third.
    var steps: Int {
        switch self {
        case .left, .right, .center: 3
        default: 1
        }
    }

    /// The frame in `r`, with y growing downwards as the Accessibility API counts it.
    func frame(in r: CGRect, size: CGSize, step: Int = 0) -> CGRect {
        func part(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
            CGRect(x: r.minX + r.width * x, y: r.minY + r.height * y, width: r.width * w, height: r.height * h).integral
        }
        let w: CGFloat = [0.5, 2.0 / 3, 1.0 / 3][step % 3]
        switch self {
        case .left: return part(0, 0, w, 1)
        case .right: return part(1 - w, 0, w, 1)
        case .top: return part(0, 0, 1, 0.5)
        case .bottom: return part(0, 0.5, 1, 0.5)
        case .topLeft: return part(0, 0, 0.5, 0.5)
        case .topRight: return part(0.5, 0, 0.5, 0.5)
        case .bottomLeft: return part(0, 0.5, 0.5, 0.5)
        case .bottomRight: return part(0.5, 0.5, 0.5, 0.5)
        case .maximize: return r
        case .center:
            if step % 3 == 1 { return part(1.0 / 3, 0, 1.0 / 3, 1) }
            if step % 3 == 2 { return part(1.0 / 6, 0, 2.0 / 3, 1) }
            let s = CGSize(width: min(size.width, r.width), height: min(size.height, r.height))
            return CGRect(x: r.midX - s.width / 2, y: r.midY - s.height / 2, width: s.width, height: s.height).integral
        case .nextDisplay, .restore: return CGRect(origin: r.origin, size: size)
        }
    }

    /// The same relative place on another screen.
    static func carry(_ f: CGRect, from a: CGRect, to b: CGRect) -> CGRect {
        let w = min(b.width, f.width / a.width * b.width), h = min(b.height, f.height / a.height * b.height)
        let x = b.minX + (f.minX - a.minX) / a.width * b.width, y = b.minY + (f.minY - a.minY) / a.height * b.height
        return CGRect(x: min(max(x, b.minX), b.maxX - w), y: min(max(y, b.minY), b.maxY - h), width: w, height: h).integral
    }
}

// MARK: - Moving them

/// Moves the window you're using, through macOS's Accessibility API.
@MainActor
final class WindowSnapper {
    static let shared = WindowSnapper()
    private struct Memory { var window: AXUIElement; var original: CGRect; var placed: CGRect; var snap: Snap; var step: Int }
    private var memory: [Memory] = []

    func apply(_ snap: Snap) {
        guard AXIsProcessTrusted() else {
            Toast.shared.show("Moving windows needs Accessibility permission")
            NudgeCenter.openMain?(); ToolboxStore.shared.show(.windows)
            return
        }
        guard let app = NSWorkspace.shared.frontmostApplication else { return }
        // Daybench's own window goes the direct way: asking ourselves through Accessibility would wait on this very thread.
        if app.processIdentifier == ProcessInfo.processInfo.processIdentifier { applyToSelf(snap); return }
        let ax = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(ax, 0.5)      // a hung app mustn't hang Daybench
        guard let window = element(ax, kAXFocusedWindowAttribute) ?? element(ax, kAXMainWindowAttribute), let now = frame(window) else {
            Toast.shared.show("\(app.localizedName ?? "This app") has no window to move"); return
        }
        AXUIElementSetMessagingTimeout(window, 0.5)
        if value(window, "AXFullScreen") as? Bool == true { Toast.shared.show("Leave full screen first"); return }
        guard let target = target(snap, window, now) else { return }

        // Some apps animate every Accessibility change while this is on, and end up in the wrong place.
        let enhanced = "AXEnhancedUserInterface" as CFString
        let wasEnhanced = value(ax, enhanced as String) as? Bool == true
        if wasEnhanced { AXUIElementSetAttributeValue(ax, enhanced, kCFBooleanFalse) }
        // Size, place, size: macOS limits the size to the screen the window is on, so it takes a second go after moving.
        setSize(window, target.size); setOrigin(window, target.origin); setSize(window, target.size)
        if wasEnhanced { AXUIElementSetAttributeValue(ax, enhanced, kCFBooleanTrue) }
        guard let got = frame(window) else { return }
        // A window with a minimum size can stick out over the edge; pull it back in.
        let screen = Self.screen(for: target)
        if got.maxX > screen.maxX + 1 || got.maxY > screen.maxY + 1 {
            setOrigin(window, CGPoint(x: max(screen.minX, min(got.minX, screen.maxX - got.width)), y: max(screen.minY, min(got.minY, screen.maxY - got.height))))
        }
        if let i = memory.firstIndex(where: { CFEqual($0.window, window) }) { memory[i].placed = frame(window) ?? got }
    }

    /// Works out the frame and remembers where the window came from.
    private func target(_ snap: Snap, _ window: AXUIElement, _ now: CGRect) -> CGRect? {
        let i = memory.firstIndex { CFEqual($0.window, window) }
        if snap == .restore {
            guard let i else { Toast.shared.show("This window hasn't been moved"); return nil }
            return memory.remove(at: i).original
        }
        let area = Self.screen(for: now)
        // Moved by hand since: that place is the new one to go back to.
        let untouched = i.map { Self.close(memory[$0].placed, now) } ?? false
        let step = untouched && memory[i!].snap == snap ? (memory[i!].step + 1) % snap.steps : 0
        let original = untouched ? memory[i!].original : now
        let frame: CGRect
        if snap == .nextDisplay {
            let all = Self.screens()
            guard all.count > 1, let at = all.firstIndex(of: area) else { Toast.shared.show("There's only one display"); return nil }
            frame = Snap.carry(now, from: area, to: all[(at + 1) % all.count])
        } else {
            frame = snap.frame(in: area, size: snap == .center ? original.size : now.size, step: step)
        }
        if let i { memory.remove(at: i) }
        memory.append(Memory(window: window, original: original, placed: frame, snap: snap, step: step))
        if memory.count > 40 { memory.removeFirst() }
        return frame
    }

    private var ownOriginal: CGRect?
    private func applyToSelf(_ snap: Snap) {
        guard let w = NSApp.keyWindow ?? NSApp.mainWindow, !w.styleMask.contains(.fullScreen) else { return }
        let now = Self.flip(w.frame), area = Self.screen(for: now)
        var f = snap.frame(in: area, size: now.size)
        if snap == .restore { guard let o = ownOriginal else { return }; f = o; ownOriginal = nil } else if ownOriginal == nil { ownOriginal = now }
        if snap == .nextDisplay {
            let all = Self.screens()
            guard all.count > 1, let at = all.firstIndex(of: area) else { Toast.shared.show("There's only one display"); return }
            f = Snap.carry(now, from: area, to: all[(at + 1) % all.count])
        }
        w.setFrame(Self.flip(f), display: true, animate: true)
    }

    // MARK: Screens

    /// Between AppKit's coordinates (y up) and Accessibility's (y down from the top of the main display). Its own inverse.
    private static func flip(_ r: CGRect) -> CGRect {
        CGRect(x: r.minX, y: (NSScreen.screens.first?.frame.maxY ?? 0) - r.maxY, width: r.width, height: r.height)
    }
    /// The usable part of each display, left to right.
    private static func screens() -> [CGRect] { NSScreen.screens.map { flip($0.visibleFrame) }.sorted { ($0.minX, $0.minY) < ($1.minX, $1.minY) } }
    private static func screen(for r: CGRect) -> CGRect {
        func overlap(_ s: CGRect) -> CGFloat { let i = s.intersection(r); return i.isNull ? 0 : i.width * i.height }
        return screens().max { overlap($0) < overlap($1) } ?? r
    }
    private static func close(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 3 && abs(a.minY - b.minY) < 3 && abs(a.width - b.width) < 3 && abs(a.height - b.height) < 3
    }

    // MARK: Accessibility

    private func value(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }
    private func element(_ e: AXUIElement, _ name: String) -> AXUIElement? {
        guard let v = value(e, name), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }
    private func frame(_ w: AXUIElement) -> CGRect? {
        guard let p = value(w, kAXPositionAttribute), let s = value(w, kAXSizeAttribute),
              CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &origin), AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }
    private func setOrigin(_ w: AXUIElement, _ p: CGPoint) {
        var p = p
        if let v = AXValueCreate(.cgPoint, &p) { AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, v) }
    }
    private func setSize(_ w: AXUIElement, _ s: CGSize) {
        var s = s
        if let v = AXValueCreate(.cgSize, &s) { AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, v) }
    }
}

// MARK: - Page

struct WindowsView: View {
    @State private var hotKey = HotKey.shared

    var body: some View {
        VStack(spacing: 18) {
            AccessibilityCard(why: "macOS asks for this before one app may move another app's windows. Daybench only moves the window you're using, when you ask.")
            SwitchRow(title: "Move windows with the keyboard",
                      detail: "Works in every app. Press left, right or center again to step through a half, two thirds and a third.",
                      isOn: $hotKey.windowsOn)
                .glassCard(padding: 18)
            ToolCard("Shortcuts", symbol: "keyboard") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 380), spacing: 28)], spacing: 6) {
                    ForEach(HotAction.windows) { a in
                        HStack(spacing: 12) {
                            Image(systemName: a.snap!.symbol).font(.system(size: 17)).foregroundStyle(ToolID.windows.tint).frame(width: 28)
                            Text(a.title).font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.c)
                            Spacer()
                            ShortcutRecorder(action: a)
                        }
                        .frame(minHeight: 40)
                    }
                }
                .disabled(!hotKey.windowsOn).opacity(hotKey.windowsOn ? 1 : 0.45)
                Text("Click a shortcut to change it. If you use Rectangle or Magnet, they may use the same keys; keep one of them on. These moves are also in the command bar, with or without shortcuts.")
                    .font(.system(size: 11.5)).foregroundStyle(Ink.o(0.55)).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
