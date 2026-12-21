import CoreAudio
import CoreMediaIO
import Foundation

/// Knows when you're on a call, so reminders can wait. A call means another app is using the microphone or a camera.
/// macOS shares that on/off state with any app and needs no permission for it; Daybench never opens either one.
/// Nothing runs in the background for this: the state is looked up only when something is about to interrupt you.
@MainActor @Observable
final class CallWatch {
    static let shared = CallWatch()

    var enabled = UserDefaults.standard.object(forKey: "calls.quiet") as? Bool ?? true {
        didSet { UserDefaults.standard.set(enabled, forKey: "calls.quiet") }
    }

    /// Stay quiet a little longer, for "one more thing" and for calls that drop and reconnect.
    nonisolated static let settle: TimeInterval = 60

    /// The last moment a call was seen, whatever the setting says.
    @ObservationIgnored private(set) var lastBusy = Date.distantPast
    @ObservationIgnored private var checked: (at: Date, busy: Bool) = (.distantPast, false)

    /// On a call right now. Time tracking uses this too: listening without typing isn't being away.
    var isOnCall: Bool {
        let now = Date()
        if now.timeIntervalSince(checked.at) > 2 { checked = (now, CallDetector.microphoneInUse() || CallDetector.cameraInUse()) }
        if checked.busy { lastBusy = checked.at }
        return checked.busy
    }

    /// True during a call and for a minute after it, unless "Quiet during calls" is off.
    var isQuiet: Bool { enabled && (isOnCall || Date().timeIntervalSince(lastBusy) < Self.settle) }
}

enum CallDetector {
    /// These listen for "Hey Siri" and similar all day; that isn't a call.
    static let listeners = ["com.apple.corespeech", "com.apple.assistantd", "com.apple.siri", "com.apple.accessibility", "com.apple.speech"]

    static func countsAsCall(_ bundleID: String) -> Bool {
        let id = bundleID.lowercased()
        return !listeners.contains { id.hasPrefix($0) } && id != Brand.bundleID.lowercased()
    }

    /// Asks which apps are recording, not whether a device is running: a headset playing music is running too.
    static func microphoneInUse() -> Bool {
        var list = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &list, 0, nil, &size) == noErr, size > 0 else { return false }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &list, 0, nil, &size, &ids) == noErr else { return false }
        return ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size).contains { id in
            var running = list, name = list
            running.mSelector = kAudioProcessPropertyIsRunningInput
            name.mSelector = kAudioProcessPropertyBundleID
            var on: UInt32 = 0, bytes = UInt32(MemoryLayout<UInt32>.size)
            guard AudioObjectGetPropertyData(id, &running, 0, nil, &bytes, &on) == noErr, on != 0 else { return false }
            var bundle: Unmanaged<CFString>?
            bytes = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            let found = withUnsafeMutablePointer(to: &bundle) { AudioObjectGetPropertyData(id, &name, 0, nil, &bytes, $0) } == noErr
            return countsAsCall(found ? (bundle?.takeRetainedValue() as String? ?? "") : "")
        }
    }

    static func cameraInUse() -> Bool {
        var list = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
                                             mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                             mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        let system = CMIOObjectID(kCMIOObjectSystemObject)
        var size: UInt32 = 0, used: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(system, &list, 0, nil, &size) == noErr, size > 0 else { return false }
        var cameras = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        guard CMIOObjectGetPropertyData(system, &list, 0, nil, size, &used, &cameras) == noErr else { return false }
        return cameras.prefix(Int(used) / MemoryLayout<CMIOObjectID>.size).contains { camera in
            var running = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                                                    mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeWildcard),
                                                    mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementWildcard))
            var on: UInt32 = 0, read: UInt32 = 0
            return CMIOObjectGetPropertyData(camera, &running, 0, nil, UInt32(MemoryLayout<UInt32>.size), &read, &on) == noErr && on != 0
        }
    }
}
