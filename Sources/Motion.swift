import SwiftUI
import AppKit

/// Decides how fast decorative animations may run, so Daybench stays light when nobody is looking at it.
@MainActor @Observable
final class Motion {
    static let shared = Motion()
    private(set) var active = NSApp?.isActive ?? true
    private(set) var visible = true
    /// Mouse position over the window in -1...1, for the background parallax. Kept here so moving the mouse only redraws the background.
    var pointer: CGPoint = .zero
    /// A panel (Settings, setup, Wrapped) covers the window, so what's behind it can hold still.
    var covered = false

    private init() {
        let nc = NotificationCenter.default
        nc.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Motion.shared.active = true }
        }
        nc.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Motion.shared.active = false }
        }
        for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.willCloseNotification] {
            nc.addObserver(forName: name, object: nil, queue: .main) { _ in
                // A closing window still counts as visible until the next pass.
                DispatchQueue.main.async { MainActor.assumeIsolated { Motion.shared.updateVisible() } }
            }
        }
    }

    /// The menu bar icon is a window too and never hides, so asking the app as a whole always says "visible".
    private func updateVisible() {
        let now = NSApp.windows.contains { $0.isVisible && $0.level != .statusBar && $0.occlusionState.contains(.visible) }
        if now != visible { visible = now }
    }

    /// Frame interval for ambient motion: smooth in front, a slow drift behind other apps.
    func interval(front: Double = 1.0 / 20.0, back: Double = 1.0 / 3.0) -> Double { active ? front : back }
    /// Stop entirely when the window can't be seen.
    var paused: Bool { !visible || covered }
}

/// Hosts the animated background in its own SwiftUI graph, so its frames don't re-render the rest of the window.
struct IsolatedCosmos: NSViewRepresentable {
    var mood: Double
    var themeID: String

    func makeNSView(context: Context) -> NSHostingView<AnyView> {
        let v = NSHostingView(rootView: content)
        v.sizingOptions = []
        return v
    }

    func updateNSView(_ v: NSHostingView<AnyView>, context: Context) {
        v.rootView = content
    }

    private var content: AnyView {
        AnyView(CosmosBackground(mood: mood).id(themeID))
    }
}
