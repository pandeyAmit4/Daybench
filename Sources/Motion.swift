import SwiftUI
import AppKit

/// Knows whether anyone can see the window. Daybench has no decorative animation: things move behind glass at a price,
/// because macOS has to blur them again for every frame.
@MainActor @Observable
final class Motion {
    static let shared = Motion()
    private(set) var visible = true
    /// A panel (Settings, setup, Wrapped) covers the window, so what's behind it can hold still.
    var covered = false

    private init() {
        let nc = NotificationCenter.default
        for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.willCloseNotification] {
            nc.addObserver(forName: name, object: nil, queue: .main) { _ in
                // A closing window still counts as visible until the next pass.
                DispatchQueue.main.async { MainActor.assumeIsolated { Motion.shared.updateVisible() } }
            }
        }
    }

    /// The menu bar icon is a window too and never hides, so asking the app as a whole always says "visible".
    func updateVisible() {
        let now = NSApp.windows.contains { $0.isVisible && $0.level != .statusBar && $0.occlusionState.contains(.visible) }
        if now != visible { visible = now; Heartbeat.shared.pace(); TokenStore.shared.showLatest() }
    }

    /// Stop entirely when the window can't be seen.
    var paused: Bool { !visible || covered }
}

/// Hosts the background in its own SwiftUI graph, so changes in the window don't draw it again.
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
