import Foundation

/// One timer for everything that counts seconds: the focus session, wellness reminders and Keep Awake.
/// Every second while someone can see it, every five while nobody can.
@MainActor
final class Heartbeat {
    static let shared = Heartbeat()
    private var timer: Timer?

    nonisolated static func interval(visible: Bool, focusing: Bool) -> TimeInterval { visible || focusing ? 1 : 5 }

    func start() { pace() }

    /// Call when the window shows or hides, or a focus session starts or ends.
    func pace() {
        let want = Self.interval(visible: Motion.shared.visible, focusing: ToolsStore.shared.session != nil)
        guard timer?.timeInterval != want else { return }
        let first = timer == nil
        timer?.invalidate()
        let t = Timer.scheduledTimer(withTimeInterval: want, repeats: true) { _ in
            MainActor.assumeIsolated { Heartbeat.shared.beat() }
        }
        // Lets macOS wake the Mac once for several timers instead of once for each.
        t.tolerance = want / 5
        timer = t
        if !first { beat() }     // so what comes into view is right from the start
    }

    private func beat() {
        ToolsStore.shared.tick()
        WellnessStore.shared.tick()
        if KeepAwake.shared.isOn { KeepAwake.shared.tick() }
    }
}
