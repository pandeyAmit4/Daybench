import AppKit
import SwiftUI

/// Two small changes to how the keyboard and mouse behave: ⌘Q needs a second press, and a mouse wheel can scroll the other way from the trackpad.
/// Both are off until turned on, and nothing is listened to while they're off.
@MainActor @Observable
final class InputTweaks {
    static let shared = InputTweaks()

    var quitTwice = UserDefaults.standard.bool(forKey: "input.quitTwice") { didSet { UserDefaults.standard.set(quitTwice, forKey: "input.quitTwice"); turned(on: quitTwice) } }
    var flipWheel = UserDefaults.standard.bool(forKey: "input.flipWheel") { didSet { UserDefaults.standard.set(flipWheel, forKey: "input.flipWheel"); turned(on: flipWheel) } }
    private(set) var running = false
    @ObservationIgnored private let tap = InputTap()

    private var runningObserver: NSObjectProtocol?

    private func turned(on: Bool) {
        if on, !AXIsProcessTrusted() { Permissions.shared.grant(.accessibility) }
        sync()
    }

    /// Matches what's running to the switches and the permission. Called at launch and whenever either may have changed.
    func sync() {
        let allowed = AXIsProcessTrusted()
        let active = (quitTwice || flipWheel) && allowed
        if active, runningObserver == nil {
            if let front = NSWorkspace.shared.frontmostApplication {
                tap.setFrontApp(pid: front.processIdentifier, name: front.localizedName ?? "this app")
            }
            runningObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
            ) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                let pid = app?.processIdentifier ?? 0
                let name = app?.localizedName ?? "this app"
                MainActor.assumeIsolated { self?.tap.setFrontApp(pid: pid, name: name) }
            }
        } else if !active, let obs = runningObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            runningObserver = nil
        }
        running = tap.run(quit: quitTwice && allowed, wheel: flipWheel && allowed)
    }
}

/// The part that sits in the path of events. It runs on its own thread, so a busy moment in Daybench never delays your typing.
private final class InputTap: @unchecked Sendable {
    private let lock = NSLock()
    private let appLock = NSLock()
    private var port: CFMachPort?
    private var loop: CFRunLoop?
    private var quit = false, wheel = false
    private var frontApp: (pid: pid_t, name: String) = (0, "this app")
    // Touched only on the tap's thread.
    private var firstPress: (at: CFAbsoluteTime, pid: pid_t)?

    func setFrontApp(pid: pid_t, name: String) {
        appLock.withLock { frontApp = (pid, name) }
    }

    func run(quit: Bool, wheel: Bool) -> Bool {
        lock.lock()
        if port != nil, self.quit == quit, self.wheel == wheel { lock.unlock(); return true }
        stopLocked()
        self.quit = quit; self.wheel = wheel
        guard quit || wheel else { lock.unlock(); return false }
        var mask: CGEventMask = 0
        if quit { mask |= 1 << CGEventType.keyDown.rawValue }
        if wheel { mask |= 1 << CGEventType.scrollWheel.rawValue }
        let callback: CGEventTapCallBack = { _, type, event, info in
            Unmanaged<InputTap>.fromOpaque(info!).takeUnretainedValue().handle(type, event).map { Unmanaged.passUnretained($0) }
        }
        guard let p = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
                                        callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { lock.unlock(); return false }
        port = p
        lock.unlock()
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [weak self] in
            let source = CFMachPortCreateRunLoopSource(nil, p, 0)
            let current = CFRunLoopGetCurrent()
            self?.lock.withLock { self?.loop = current }
            CFRunLoopAddSource(current, source, .commonModes)
            CGEvent.tapEnable(tap: p, enable: true)
            ready.signal()
            CFRunLoopRun()
        }
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        return true
    }

    private func stopLocked() {
        if let port { CGEvent.tapEnable(tap: port, enable: false); CFMachPortInvalidate(port) }
        if let loop { CFRunLoopStop(loop) }
        port = nil; loop = nil
    }

    /// Returns nil to swallow the event.
    private func handle(_ type: CGEventType, _ event: CGEvent) -> CGEvent? {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            // If the permission was just taken away, turning it back on would freeze input. Let go instead.
            let currentPort = lock.withLock { port }
            if AXIsProcessTrusted(), let currentPort { CGEvent.tapEnable(tap: currentPort, enable: true) }
            else { DispatchQueue.main.async { MainActor.assumeIsolated { InputTweaks.shared.sync() } } }
            return event
        case .scrollWheel:
            // Trackpads and the Magic Mouse scroll continuously; a wheel moves in clicks.
            guard event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0 else { return event }
            Self.flip(event)
            return event
        case .keyDown:
            // Everything but ⌘ and a letter passes straight through, unread.
            let flags = event.flags.intersection([.maskCommand, .maskShift, .maskAlternate, .maskControl])
            guard flags == .maskCommand, Self.isQ(event) else { return event }
            return allowQuit(event) ? event : nil
        default: return event
        }
    }

    static func flip(_ e: CGEvent) {
        let lines = e.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        let points = e.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
        let fixed = e.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
        e.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: -lines)      // first: setting it recalculates the other two
        e.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: -fixed)
        e.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: -points)
    }

    /// By the letter, not the key: Q sits where A is on a French keyboard.
    private static func isQ(_ e: CGEvent) -> Bool {
        var length = 0
        var out = [UniChar](repeating: 0, count: 4)
        e.keyboardGetUnicodeString(maxStringLength: 4, actualStringLength: &length, unicodeString: &out)
        let c = String(utf16CodeUnits: out, count: length).lowercased()
        // Cyrillic, Greek and the like have no Q; there ⌘Q is the key it has on a US keyboard.
        return c == "q" || (c.unicodeScalars.first.map { !$0.isASCII } ?? true) && e.getIntegerValueField(.keyboardEventKeycode) == 12
    }

    private func allowQuit(_ e: CGEvent) -> Bool {
        let held = e.getIntegerValueField(.keyboardEventAutorepeat) != 0
        if held { return false }                       // holding it down isn't a second press
        let now = CFAbsoluteTimeGetCurrent()
        let (pid, name) = appLock.withLock { frontApp }
        if let f = firstPress, f.pid == pid, now - f.at < 2 { firstPress = nil; return true }
        firstPress = (now, pid)
        DispatchQueue.main.async { MainActor.assumeIsolated { Toast.shared.show("Press ⌘Q again to quit \(name)") } }
        return false
    }
}

struct InputView: View {
    @State private var input = InputTweaks.shared
    @State private var perms = Permissions.shared

    var body: some View {
        VStack(spacing: 18) {
            if input.quitTwice || input.flipWheel {
                AccessibilityCard(why: "Without it these switches can't do anything yet. macOS asks for this before an app may change what a key or the wheel does.")
            }
            VStack(spacing: 16) {
                SwitchRow(title: "Press ⌘Q twice to quit", detail: "The first press shows a reminder instead, so reaching for ⌘W doesn't cost you your windows.", isOn: $input.quitTwice)
                Divider().opacity(0.3)
                SwitchRow(title: "Scroll the other way with a mouse wheel", detail: "Keeps natural scrolling on the trackpad while the wheel works like on other computers. The Magic Mouse counts as a trackpad.", isOn: $input.flipWheel)
            }
            .glassCard(padding: 20)
            ToolCard("What Daybench sees", symbol: "lock") {
                Text("While ⌘Q protection is on, macOS passes key presses through Daybench. It checks for ⌘Q and lets everything else go by. Nothing is stored, logged or sent. With both switches off, Daybench isn't in the way at all.")
                    .font(.system(size: 12.5)).foregroundStyle(Ink.o(0.6)).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
