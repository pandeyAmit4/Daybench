import SwiftUI
import AVFoundation
import Synchronization

// MARK: - Tracks

/// Background music, generated live on this Mac: no files, no streaming, no licences, and it never loops.
enum Soundscape: String, CaseIterable, Codable {
    case drift, keys, bells, rain, brown

    var title: String {
        switch self {
        case .drift: "Nebula Drift"
        case .keys: "Late Keys"
        case .bells: "Night Bells"
        case .rain: "Soft Rain"
        case .brown: "Brown Noise"
        }
    }

    var blurb: String {
        switch self {
        case .drift: "Warm ambient pads that slowly change chords"
        case .keys: "Lo-fi electric piano with a little vinyl crackle"
        case .bells: "Sparse music-box notes over a quiet drone"
        case .rain: "Steady rain on a window"
        case .brown: "Deep, even noise that masks chatter"
        }
    }

    var symbol: String {
        switch self {
        case .drift: "sparkles"
        case .keys: "pianokeys"
        case .bells: "bell"
        case .rain: "cloud.rain"
        case .brown: "waveform"
        }
    }

    var reverbMix: Float {
        switch self {
        case .drift: 55
        case .keys: 28
        case .bells: 62
        case .rain: 12
        case .brown: 0
        }
    }
}

// MARK: - Player

@MainActor @Observable
final class SoundPlayer {
    static let shared = SoundPlayer()

    private(set) var isPlaying = false
    var track: Soundscape = Soundscape(rawValue: UserDefaults.standard.string(forKey: "sound.track") ?? "") ?? .drift {
        didSet {
            UserDefaults.standard.set(track.rawValue, forKey: "sound.track")
            synth.target = track
            reverb.wetDryMix = track.reverbMix
        }
    }
    var volume: Float = UserDefaults.standard.object(forKey: "sound.volume") as? Float ?? 0.5 {
        didSet { UserDefaults.standard.set(volume, forKey: "sound.volume"); engine.mainMixerNode.outputVolume = volume }
    }

    private let engine = AVAudioEngine()
    private let reverb = AVAudioUnitReverb()
    private let synth = Synth()
    private var node: AVAudioSourceNode?

    func toggle() { isPlaying ? stop() : play() }

    private var observingConfig = false

    /// Headphones plugged in, AirPods connected, a new sample rate: macOS stops the engine. Rebuild and carry on.
    private func handleConfigurationChange() {
        guard let n = node else { return }
        engine.stop()
        engine.disconnectNodeOutput(n)
        engine.detach(n)
        engine.disconnectNodeOutput(reverb)
        engine.detach(reverb)
        node = nil
        if isPlaying { play() }
    }

    func play(_ t: Soundscape? = nil) {
        if let t { track = t }
        if node == nil { build() }
        synth.target = track
        synth.fadeIn()
        if !engine.isRunning {
            engine.prepare()
            do { try engine.start() } catch { isPlaying = false; return }
        }
        isPlaying = true
    }

    func stop() {
        synth.fadeOut()
        isPlaying = false
        // Let the fade finish, then release the audio hardware.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            if !self.isPlaying { self.engine.pause() }
        }
    }

    private func build() {
        let rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        let sr = rate > 0 ? rate : 48_000
        let format = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 2)!
        synth.sampleRate = Float(sr)
        let s = synth
        let n = AVAudioSourceNode(format: format) { _, _, frames, abl -> OSStatus in
            s.render(Int(frames), abl)
            return noErr
        }
        reverb.loadFactoryPreset(.largeHall2)
        reverb.wetDryMix = track.reverbMix
        engine.attach(n)
        engine.attach(reverb)
        engine.connect(n, to: reverb, format: format)
        engine.connect(reverb, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = volume
        node = n
        if !observingConfig {
            observingConfig = true
            NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { _ in
                MainActor.assumeIsolated { SoundPlayer.shared.handleConfigurationChange() }
            }
        }
    }
}

// MARK: - Synth

/// All sound is made here, on the audio thread. No allocation after setup; state lives in fixed arrays.
/// Parameters shared with the main actor use lock-free atomics so the audio render thread never blocks or races.
final class Synth: @unchecked Sendable {
    private let _sampleRate = Atomic<UInt32>(Float(48_000).bitPattern)
    private let _target = Atomic<UInt8>(0)
    private let _wantOn = Atomic<Bool>(false)

    var sampleRate: Float {
        get { Float(bitPattern: _sampleRate.load(ordering: .relaxed)) }
        set { _sampleRate.store(newValue.bitPattern, ordering: .relaxed) }
    }
    var target: Soundscape {
        get { Self.track(for: _target.load(ordering: .relaxed)) }
        set { _target.store(Self.code(for: newValue), ordering: .relaxed) }
    }

    // Zero-allocation mapping so the audio render thread never builds `Soundscape.allCases`.
    private static func code(for s: Soundscape) -> UInt8 {
        switch s {
        case .drift: 0
        case .keys: 1
        case .bells: 2
        case .rain: 3
        case .brown: 4
        }
    }
    private static func track(for code: UInt8) -> Soundscape {
        switch code {
        case 0: .drift
        case 1: .keys
        case 2: .bells
        case 3: .rain
        case 4: .brown
        default: .drift
        }
    }
    private var current: Soundscape = .drift
    private var gain: Float = 0          // crossfade between tracks and on start/stop
    private var time: Double = 0
    private var rng: UInt64 = 0x9E3779B97F4A7C15

    func fadeIn() { _wantOn.store(true, ordering: .relaxed) }
    func fadeOut() { _wantOn.store(false, ordering: .relaxed) }

    private func rand() -> Float {
        rng ^= rng << 13; rng ^= rng >> 7; rng ^= rng << 17
        return Float(rng >> 40) / Float(1 << 24)
    }
    private func mtof(_ m: Float) -> Float { 440 * powf(2, (m - 69) / 12) }

    // Pads
    private let chords: [[Float]] = [[48, 55, 59, 62, 64], [45, 52, 55, 60, 64], [41, 48, 52, 57, 60], [43, 50, 55, 59, 62]]
    private let keyChords: [[Float]] = [[50, 53, 57, 60, 64], [43, 47, 53, 57, 59], [48, 52, 55, 59, 62], [45, 48, 52, 55, 59]]
    private let bellScale: [Float] = [72, 74, 76, 79, 81, 84, 86, 88]
    private var padPhase = [Float](repeating: 0, count: 2 * 5 * 2)
    private var subPhase: Float = 0
    private var lfo: Float = 0

    // Voices for keys and bells
    private struct Voice { var f: Float = 0; var age: Float = 1e9; var amp: Float = 0; var pan: Float = 0.5; var p1: Float = 0; var p2: Float = 0; var p3: Float = 0 }
    private var voices = [Voice](repeating: Voice(), count: 16)
    private var nextVoice = 0
    private var stepClock: Double = 0
    private var step = 0
    private var bellWait: Double = 0.5

    // Noise state
    private var brownL: Float = 0, brownR: Float = 0
    private var lpL: Float = 0, lpR: Float = 0, lp2L: Float = 0, lp2R: Float = 0
    private var crackle: Float = 0
    private var drops = [Voice](repeating: Voice(), count: 8)
    private var warmL: Float = 0, warmR: Float = 0

    private func trigger(_ f: Float, amp: Float, pan: Float) {
        voices[nextVoice] = Voice(f: f, age: 0, amp: amp, pan: pan)
        nextVoice = (nextVoice + 1) % voices.count
    }

    func render(_ frames: Int, _ abl: UnsafeMutablePointer<AudioBufferList>) {
        let buffers = UnsafeMutableAudioBufferListPointer(abl)
        guard buffers.count >= 2, let lp = buffers[0].mData?.assumingMemoryBound(to: Float.self),
              let rp = buffers[1].mData?.assumingMemoryBound(to: Float.self) else { return }
        let sr = sampleRate
        let wantOn = _wantOn.load(ordering: .relaxed)
        let target = self.target
        let dt = 1 / sr
        let twoPi: Float = 2 * .pi
        for i in 0..<frames {
            // Crossfade: fade out, switch track, fade back in.
            let goal: Float = (wantOn && target == current) ? 1 : 0
            gain += (goal - gain) / (0.45 * sr)   // about half a second
            if gain < 0.002 && target != current {
                current = target
                for v in voices.indices { voices[v].age = 1e9 }
            }
            if !wantOn && gain < 0.0005 { lp[i] = 0; rp[i] = 0; time += Double(dt); continue }

            var l: Float = 0, r: Float = 0
            switch current {
            case .drift:
                // Two overlapping chord windows, 8 s apart, each 10 s long with a soft sine-squared swell.
                lfo += dt * 0.07
                let t = time
                let k = Int(t / 8)
                for slot in 0..<2 {
                    let ci = k - slot
                    guard ci >= 0 else { continue }
                    let u = Float((t - Double(ci) * 8) / 10)
                    guard u >= 0, u <= 1 else { continue }
                    let env = powf(sinf(.pi * u), 2) * 0.055
                    let chord = chords[ci % chords.count]
                    for (n, m) in chord.enumerated() {
                        let base = mtof(m)
                        for d in 0..<2 {
                            let idx = ((ci % 2) * 5 + n) * 2 + d
                            let det: Float = d == 0 ? 0.997 : 1.003
                            padPhase[idx] += base * det * dt
                            if padPhase[idx] > 1 { padPhase[idx] -= 1 }
                            let ph = padPhase[idx] * twoPi
                            let s = sinf(ph) * 0.8 + sinf(ph * 2) * 0.12 * (0.5 + 0.5 * sinf(lfo * twoPi))
                            let pan = (Float(n) / 4 + (d == 0 ? -0.15 : 0.15))
                            l += s * env * (1 - pan * 0.6)
                            r += s * env * (0.4 + pan * 0.6)
                        }
                    }
                    if slot == 0 {
                        subPhase += mtof(chord[0] - 12) * dt
                        if subPhase > 1 { subPhase -= 1 }
                        let sub = sinf(subPhase * twoPi) * env * 0.9
                        l += sub; r += sub
                    }
                }
            case .keys:
                // Lo-fi electric piano: 72 bpm eighths with a little swing, arpeggios over ii–V–I–vi.
                let bar = keyChords
                let eighth = 60.0 / 72 / 2
                stepClock += Double(dt)
                let swing = step % 2 == 1 ? eighth * 0.16 : 0
                if stepClock >= eighth + swing {
                    stepClock = 0
                    let chord = bar[(step / 8) % bar.count]
                    if step % 8 == 0 {
                        for m in chord.prefix(3) { trigger(mtof(m), amp: 0.09, pan: 0.5) }
                    } else if rand() < 0.62 {
                        let m = chord[Int(rand() * Float(chord.count)) % chord.count] + (rand() < 0.5 ? 12 : 0)
                        trigger(mtof(m), amp: 0.06 + rand() * 0.04, pan: 0.25 + rand() * 0.5)
                    }
                    step += 1
                }
                for v in voices.indices where voices[v].age < 6 {
                    var vc = voices[v]
                    vc.p1 += vc.f * dt; if vc.p1 > 1 { vc.p1 -= 1 }
                    let index = 1.6 * expf(-vc.age * 5)
                    let env = expf(-vc.age * 1.6) * min(1, vc.age * 300)
                    let s = sinf(vc.p1 * twoPi + index * sinf(vc.p1 * twoPi)) * env * vc.amp
                    l += s * (1 - vc.pan); r += s * vc.pan
                    vc.age += dt
                    voices[v] = vc
                }
                // Vinyl crackle and hiss.
                if rand() < 0.0006 { crackle = (rand() - 0.5) * 0.18 }
                crackle *= 0.86
                let hiss = (rand() - 0.5) * 0.006
                l += crackle + hiss; r += crackle * 0.8 + hiss
                // Warmth: gentle low-pass.
                warmL += (l - warmL) * 0.35; warmR += (r - warmR) * 0.35
                l = warmL; r = warmR
            case .bells:
                bellWait -= Double(dt)
                if bellWait <= 0 {
                    trigger(mtof(bellScale[Int(rand() * 8) % 8]), amp: 0.05 + rand() * 0.03, pan: 0.2 + rand() * 0.6)
                    bellWait = 0.6 + Double(rand()) * 1.6
                }
                for v in voices.indices where voices[v].age < 7 {
                    var vc = voices[v]
                    vc.p1 += vc.f * dt; vc.p2 += vc.f * 2.76 * dt; vc.p3 += vc.f * 5.4 * dt
                    if vc.p1 > 1 { vc.p1 -= 1 }; if vc.p2 > 1 { vc.p2 -= 1 }; if vc.p3 > 1 { vc.p3 -= 1 }
                    let env = expf(-vc.age * 0.9) * min(1, vc.age * 800)
                    let s = (sinf(vc.p1 * twoPi) + 0.35 * sinf(vc.p2 * twoPi) * expf(-vc.age * 3) + 0.15 * sinf(vc.p3 * twoPi) * expf(-vc.age * 6)) * env * vc.amp
                    l += s * (1 - vc.pan); r += s * vc.pan
                    vc.age += dt
                    voices[v] = vc
                }
                subPhase += mtof(48) * dt; if subPhase > 1 { subPhase -= 1 }
                let drone = sinf(subPhase * twoPi) * 0.018 * (0.7 + 0.3 * sinf(Float(time) * 0.2))
                l += drone; r += drone
            case .rain:
                // Pink-ish noise for the wash, plus scattered drops.
                let wl = rand() - 0.5, wr = rand() - 0.5
                lpL += (wl - lpL) * 0.18; lpR += (wr - lpR) * 0.18
                lp2L += (lpL - lp2L) * 0.5; lp2R += (lpR - lp2R) * 0.5
                l += (lpL - lp2L * 0.6) * 0.22; r += (lpR - lp2R * 0.6) * 0.22
                if rand() < 0.0012 {
                    let d = Int(rand() * 8) % 8
                    drops[d] = Voice(f: 2_200 + rand() * 2_800, age: 0, amp: 0.02 + rand() * 0.03, pan: rand())
                }
                for d in drops.indices where drops[d].age < 0.05 {
                    var v = drops[d]
                    v.p1 += v.f * (1 - v.age * 6) * dt; if v.p1 > 1 { v.p1 -= 1 }
                    let s = sinf(v.p1 * twoPi) * expf(-v.age * 90) * v.amp
                    l += s * (1 - v.pan); r += s * v.pan
                    v.age += dt
                    drops[d] = v
                }
            case .brown:
                brownL = (brownL + (rand() - 0.5) * 0.04) * 0.998
                brownR = (brownR + (rand() - 0.5) * 0.04) * 0.998
                l += brownL * 0.9; r += brownR * 0.9
            }
            lp[i] = l * gain
            rp[i] = r * gain
            time += Double(dt)
        }
    }
}

// MARK: - Control

/// Toolbar button: a note that animates while music plays; click for the track list and volume.
struct SoundButton: View {
    @State private var player = SoundPlayer.shared
    @State private var open = false

    var body: some View {
        Button { open.toggle() } label: {
            Label("Music", systemImage: player.isPlaying ? "waveform" : "music.note")
        }
        .help(player.isPlaying ? "Playing \(player.track.title)" : "Background music")
        .popover(isPresented: $open, arrowEdge: .bottom) { SoundPanel().frame(width: 320) }
    }
}

struct SoundPanel: View {
    @State private var player = SoundPlayer.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Background music").font(.system(size: 14, weight: .semibold))
                    Text("Made live on your Mac. Keeps playing behind other apps.").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
                Button { player.toggle() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").frame(width: 18, height: 18)
                }
                .buttonStyle(.glassProminent)
                .keyboardShortcut(.space, modifiers: [])
                .help(player.isPlaying ? "Pause" : "Play")
            }
            VStack(spacing: 4) {
                ForEach(Soundscape.allCases, id: \.self) { s in
                    let on = player.track == s
                    Button { player.play(s) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: s.symbol).font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(on ? Theme.current.accent : .secondary).frame(width: 22)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(s.title).font(.system(size: 12.5, weight: on ? .semibold : .medium))
                                Text(s.blurb).font(.system(size: 10.5)).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if on && player.isPlaying {
                                Image(systemName: "waveform").foregroundStyle(Theme.current.accent)
                            }
                        }
                        .padding(.horizontal, 8).padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(on ? Theme.current.accent.opacity(0.12) : .clear))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack(spacing: 10) {
                Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                Slider(value: Binding(get: { Double(player.volume) }, set: { player.volume = Float($0) }), in: 0...1)
                Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
            }
        }
        .padding(16)
    }
}
