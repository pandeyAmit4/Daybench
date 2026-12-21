import AppKit
import CoreAudio
import AudioToolbox
import SwiftUI

// MARK: - Devices

struct AudioDevices {
    enum Side: String, CaseIterable, Hashable {
        case output, input
        fileprivate var scope: AudioObjectPropertyScope { self == .output ? kAudioObjectPropertyScopeOutput : kAudioObjectPropertyScopeInput }
        fileprivate var defaultSelector: AudioObjectPropertySelector { self == .output ? kAudioHardwarePropertyDefaultOutputDevice : kAudioHardwarePropertyDefaultInputDevice }
    }

    struct Device: Identifiable, Hashable {
        var id: AudioObjectID
        var uid: String        // stays the same when it's unplugged and comes back
        var name: String
        var transport: UInt32
        var output: Bool, input: Bool
        func has(_ s: Side) -> Bool { s == .output ? output : input }

        func symbol(_ s: Side) -> String {
            let n = name.lowercased()
            if n.contains("airpods max") { return "airpods.max" }
            if n.contains("airpods") { return "airpods" }
            switch transport {
            case kAudioDeviceTransportTypeBuiltIn: return s == .output ? "laptopcomputer" : "mic"
            case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "headphones"
            case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return "display"
            case kAudioDeviceTransportTypeAirPlay: return "airplay.audio"
            case kAudioDeviceTransportTypeVirtual, kAudioDeviceTransportTypeAggregate: return "square.stack.3d.up"
            default: return s == .output ? "hifispeaker" : "mic"
            }
        }
    }

    fileprivate static let system = AudioObjectID(kAudioObjectSystemObject)
    fileprivate static func address(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    fileprivate static func get<T>(_ id: AudioObjectID, _ a: AudioObjectPropertyAddress, _ initial: T) -> T? {
        var a = a, v = initial, size = UInt32(MemoryLayout<T>.size)
        guard AudioObjectHasProperty(id, &a) else { return nil }
        return withUnsafeMutablePointer(to: &v) { AudioObjectGetPropertyData(id, &a, 0, nil, &size, $0) } == noErr ? v : nil
    }
    @discardableResult
    fileprivate static func set<T>(_ id: AudioObjectID, _ a: AudioObjectPropertyAddress, _ value: T) -> Bool {
        var a = a, v = value
        return withUnsafePointer(to: &v) { AudioObjectSetPropertyData(id, &a, 0, nil, UInt32(MemoryLayout<T>.size), $0) } == noErr
    }
    private static func string(_ id: AudioObjectID, _ s: AudioObjectPropertySelector) -> String? {
        var a = address(s), v: Unmanaged<CFString>?, size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard withUnsafeMutablePointer(to: &v, { AudioObjectGetPropertyData(id, &a, 0, nil, &size, $0) }) == noErr else { return nil }
        return v?.takeRetainedValue() as String?
    }
    private static func count(_ id: AudioObjectID, _ a: AudioObjectPropertyAddress) -> Int {
        var a = a, size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(id, &a, 0, nil, &size) == noErr ? Int(size) : 0
    }

    static func list() -> [Device] {
        var a = address(kAudioHardwarePropertyDevices)
        var ids = [AudioObjectID](repeating: 0, count: count(system, a) / MemoryLayout<AudioObjectID>.size)
        var size = UInt32(ids.count * MemoryLayout<AudioObjectID>.size)
        guard !ids.isEmpty, AudioObjectGetPropertyData(system, &a, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            guard let uid = string(id, kAudioDevicePropertyDeviceUID), let name = string(id, kAudioObjectPropertyName),
                  get(id, address(kAudioDevicePropertyIsHidden), UInt32(0)) != 1 else { return nil }
            func can(_ s: Side) -> Bool {
                count(id, address(kAudioDevicePropertyStreams, s.scope)) > 0 && get(id, address(kAudioDevicePropertyDeviceCanBeDefaultDevice, s.scope), UInt32(0)) != 0
            }
            let out = can(.output), into = can(.input)
            guard out || into else { return nil }
            return Device(id: id, uid: uid, name: name, transport: get(id, address(kAudioDevicePropertyTransportType), UInt32(0)) ?? 0, output: out, input: into)
        }
    }

    static func current(_ s: Side) -> AudioObjectID { get(system, address(s.defaultSelector), AudioObjectID(0)) ?? 0 }
    @discardableResult static func use(_ d: Device, _ s: Side) -> Bool { set(system, address(s.defaultSelector), d.id) }

    private static func volumeAddress(_ s: Side) -> AudioObjectPropertyAddress { address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, s.scope) }
    /// Nil when the device has no volume of its own, such as most HDMI displays.
    static func volume(_ id: AudioObjectID, _ s: Side) -> Float? {
        var a = volumeAddress(s), settable: DarwinBoolean = false
        guard AudioObjectHasProperty(id, &a), AudioObjectIsPropertySettable(id, &a, &settable) == noErr, settable.boolValue else { return nil }
        return get(id, a, Float32(0))
    }
    static func setVolume(_ id: AudioObjectID, _ s: Side, _ v: Float) { set(id, volumeAddress(s), Float32(v)) }
}

// MARK: - Model

@MainActor @Observable
final class AudioModel {
    static let shared = AudioModel()

    private(set) var devices: [AudioDevices.Device] = []
    private(set) var current: [AudioDevices.Side: AudioObjectID] = [:]
    var volume: [AudioDevices.Side: Float] = [:]
    /// The microphone to hold on to when headphones connect, by its lasting ID.
    var keepMic = UserDefaults.standard.string(forKey: "sound.keepMic") {
        didSet { UserDefaults.standard.set(keepMic, forKey: "sound.keepMic"); listen(); hold() }
    }
    var keepMicName: String? { devices.first { $0.uid == keepMic }?.name ?? UserDefaults.standard.string(forKey: "sound.keepMicName") }
    @ObservationIgnored private var listening = false

    /// At launch: only listens if a microphone is being held.
    func start() { if keepMic != nil { listen(); hold() } }

    func refresh() {
        devices = AudioDevices.list().sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        for s in AudioDevices.Side.allCases {
            let id = AudioDevices.current(s)
            current[s] = id
            volume[s] = AudioDevices.volume(id, s)
        }
    }

    func listen() {
        refresh()
        guard !listening else { return }
        listening = true
        for sel in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultInputDevice, kAudioHardwarePropertyDefaultOutputDevice] {
            var a = AudioDevices.address(sel)
            AudioObjectAddPropertyListenerBlock(AudioDevices.system, &a, .main) { _, _ in
                MainActor.assumeIsolated { AudioModel.shared.refresh(); AudioModel.shared.hold() }
            }
        }
    }

    /// macOS switches the input to headphones when they connect, which also drops their sound quality. This switches it back.
    private func hold() {
        guard let uid = keepMic, let mic = devices.first(where: { $0.uid == uid && $0.input }), current[.input] != mic.id else { return }
        let taken = devices.first { $0.id == current[.input] }?.name
        guard AudioDevices.use(mic, .input) else { return }
        current[.input] = mic.id
        Toast.shared.show(taken.map { "Kept \(mic.name) as the microphone, not \($0)" } ?? "Using \(mic.name) as the microphone")
    }

    func choose(_ d: AudioDevices.Device, _ s: AudioDevices.Side) {
        // Picking another microphone here moves the hold along with it.
        if s == .input, keepMic != nil, keepMic != d.uid { keep(d) }
        if !AudioDevices.use(d, s) { Toast.shared.show("macOS couldn't switch to \(d.name)") }
        refresh()
    }

    func keep(_ d: AudioDevices.Device?) {
        UserDefaults.standard.set(d?.name, forKey: "sound.keepMicName")
        keepMic = d?.uid
    }

    func setVolume(_ v: Float, _ s: AudioDevices.Side) {
        volume[s] = v
        if let id = current[s] { AudioDevices.setVolume(id, s, v) }
    }
}

// MARK: - Page

struct SoundView: View {
    @State private var audio = AudioModel.shared

    var body: some View {
        VStack(spacing: 18) {
            HStack(alignment: .top, spacing: 18) {
                side(.output, "Sound plays through", "speaker.wave.2")
                side(.input, "Microphone", "mic")
            }
            SwitchRow(title: "Keep this microphone when headphones connect",
                      detail: audio.keepMic == nil ? "macOS switches to the headphones' own microphone, which makes calls and music sound worse. Turn this on to stay with the one you've chosen."
                                                   : "Holding on to \(audio.keepMicName ?? "your microphone"). Choose another above and it's kept instead.",
                      isOn: Binding(get: { audio.keepMic != nil }, set: { on in
                          audio.keep(on ? audio.devices.first { $0.id == audio.current[.input] } : nil)
                      }))
                .glassCard(padding: 18)
        }
        .onAppear { audio.listen() }
    }

    private func side(_ s: AudioDevices.Side, _ title: String, _ symbol: String) -> some View {
        ToolCard(title, symbol: symbol) {
            VStack(spacing: 4) {
                ForEach(audio.devices.filter { $0.has(s) }) { d in
                    let on = audio.current[s] == d.id
                    Button { audio.choose(d, s) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: d.symbol(s)).font(.system(size: 15)).foregroundStyle(on ? ToolID.sound.tint : Ink.o(0.6)).frame(width: 26)
                            Text(d.name).font(.system(size: 13, weight: on ? .semibold : .regular)).foregroundStyle(Ink.c).lineLimit(1)
                            Spacer()
                            if s == .input, audio.keepMic == d.uid { Image(systemName: "lock.fill").font(.system(size: 11)).foregroundStyle(Ink.o(0.5)).help("Kept when headphones connect") }
                            if on { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(ToolID.sound.tint) }
                        }
                        .padding(.horizontal, 10).padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(on ? ToolID.sound.tint.opacity(0.14) : .clear))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
                if !audio.devices.contains(where: { $0.has(s) }) {
                    Text(s == .output ? "No speakers found" : "No microphone found").font(.system(size: 12.5)).foregroundStyle(Ink.o(0.5)).padding(.vertical, 14)
                }
            }
            if let v = audio.volume[s] {
                HStack(spacing: 10) {
                    Image(systemName: s == .output ? "speaker.fill" : "mic").font(.system(size: 11)).foregroundStyle(Ink.o(0.5))
                    Slider(value: Binding(get: { v }, set: { audio.setVolume($0, s) }), in: 0...1).tint(ToolID.sound.tint)
                        .accessibilityLabel(s == .output ? "Volume" : "Input level")
                    Text("\(Int((v * 100).rounded()))%").font(.system(size: 11.5)).monospacedDigit().foregroundStyle(Ink.o(0.6)).frame(width: 38, alignment: .trailing)
                }
            } else {
                Text("This device sets its own \(s == .output ? "volume" : "level").").font(.system(size: 11.5)).foregroundStyle(Ink.o(0.5))
            }
        }
    }
}
