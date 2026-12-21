import AppKit
import SwiftUI
import Observation

/// Guided stretch session: a floating window that walks through a routine with a countdown,
/// step-by-step cues, a breathing rhythm and a chime when it's time to switch sides.
@MainActor
@Observable
final class CoachModel {
    var routine: Routine
    var index = 0
    var elapsed: Double = 0
    var prep: Double = 3          // "get ready" countdown before the first stretch
    var paused = false
    var finished = false
    var switched = false
    var movedSeconds: Double = 0

    init(routine: Routine) { self.routine = routine }

    var stretches: [Stretch] { routine.stretches }
    var current: Stretch { stretches[min(index, stretches.count - 1)] }
    var duration: Double { Double(current.seconds) }
    var progress: Double { min(1, elapsed / max(duration, 1)) }
    var remaining: Int { max(0, Int(ceil(duration - elapsed))) }
    var stepIndex: Int {
        let n = current.steps.count
        return min(n - 1, Int(progress * Double(n)))
    }

    func tick(_ dt: Double) {
        guard !paused, !finished else { return }
        if prep > 0 {
            prep -= dt
            if prep <= 0 { chime("Tink") }
            return
        }
        elapsed += dt
        movedSeconds += dt
        if current.sided, !switched, elapsed >= duration / 2 {
            switched = true
            chime("Glass")
        }
        if elapsed >= duration { advance(by: 1) }
    }

    func advance(by step: Int) {
        let next = index + step
        if next >= stretches.count {
            finished = true
            chime("Hero")
            WellnessStore.shared.completed(routine)
            return
        }
        index = max(0, next)
        elapsed = 0
        switched = false
        if step > 0 { chime("Tink") }
    }

    func restart() {
        index = 0; elapsed = 0; prep = 3; paused = false; finished = false; switched = false; movedSeconds = 0
    }

    private func chime(_ name: String) {
        if let s = NSSound(named: name) { s.volume = 0.4; s.play() }
    }
}

@MainActor
final class CoachController: NSObject, NSWindowDelegate {
    static let shared = CoachController()
    private var window: NSWindow?
    private var model: CoachModel?
    private var timer: Timer?

    func show(_ routine: Routine) {
        guard !routine.stretches.isEmpty else { return }
        NudgeCenter.shared.model.nudge.map { _ in NudgeCenter.shared.dismiss() }
        let m = CoachModel(routine: routine)
        model = m
        let w = window ?? makeWindow()
        w.contentView = NSHostingView(rootView: CoachView(model: m, close: { [weak self] in self?.close() }))
        w.setContentSize(NSSize(width: 580, height: 700))
        w.center()
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        window = w
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in
            MainActor.assumeIsolated { CoachController.shared.model?.tick(0.05) }
        }
    }

    private func makeWindow() -> NSWindow {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 580, height: 700),
                         styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.title = "Stretch"
        w.isMovableByWindowBackground = true
        w.level = .floating
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        w.isReleasedWhenClosed = false
        w.delegate = self
        return w
    }

    func close() { window?.close() }

    nonisolated func windowWillClose(_ notification: Notification) {
        MainActor.assumeIsolated {
            timer?.invalidate(); timer = nil
            model = nil
        }
    }
}

struct CoachView: View {
    let model: CoachModel
    var close: () -> Void

    var body: some View {
        let t = Theme.current
        let tint = model.current.area.tint
        ZStack {
            t.base
            RadialGradient(colors: [tint.opacity(t.isLight ? 0.16 : 0.22), .clear], center: .top, startRadius: 0, endRadius: 520)
                .animation(.smooth(duration: 0.8), value: model.index)
            VStack(spacing: 0) {
                header(t)
                    .padding(.top, 34)
                Spacer(minLength: 10)
                if model.finished { finishedView(t) }
                else if model.prep > 0 { prepView(t, tint) }
                else { stretchView(t, tint) }
                Spacer(minLength: 10)
                if !model.finished { controls(t, tint) }
                Text("Move gently and stop if anything hurts.")
                    .font(.system(size: 10.5)).foregroundStyle(Ink.o(0.45))
                    .padding(.top, 14).padding(.bottom, 18)
            }
            .padding(.horizontal, 34)
        }
        .frame(width: 600, height: 760)
        .preferredColorScheme(t.isLight ? .light : .dark)
    }

    private func header(_ t: Theme) -> some View {
        VStack(spacing: 10) {
            HStack {
                Text(model.routine.name.uppercased())
                    .font(.system(size: 11, weight: .bold)).tracking(1.8).foregroundStyle(Ink.o(0.6))
                Spacer()
                if !model.finished {
                    Text("\(model.index + 1) of \(model.stretches.count)")
                        .font(.system(size: 11, weight: .semibold, design: t.numeralDesign)).monospacedDigit()
                        .foregroundStyle(Ink.o(0.6))
                }
            }
            HStack(spacing: 5) {
                ForEach(Array(model.stretches.enumerated()), id: \.offset) { i, s in
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Ink.o(0.1))
                            Capsule().fill(s.area.tint)
                                .frame(width: geo.size.width * (model.finished || i < model.index ? 1 : (i == model.index ? model.progress : 0)))
                        }
                    }
                    .frame(height: 4)
                }
            }
        }
    }

    private func prepView(_ t: Theme, _ tint: Color) -> some View {
        VStack(spacing: 18) {
            Text("Get ready").font(.system(size: 15, weight: .semibold)).foregroundStyle(Ink.o(0.7))
            Text("\(Int(ceil(model.prep)))")
                .font(.system(size: 84, weight: .regular, design: t.numeralDesign)).monospacedDigit()
                .foregroundStyle(tint)
                .contentTransition(.numericText(countsDown: true))
                .animation(.smooth, value: Int(ceil(model.prep)))
            StretchFigure(stretch: model.current, animated: false)
                .frame(width: 170, height: 170)
                .opacity(0.9)
            Text("First up: \(model.current.name)")
                .font(.system(size: 17, weight: .medium)).foregroundStyle(Ink.c)
            Text(model.current.standing ? "You'll stand for this one." : "Stay seated, sit tall.")
                .font(.system(size: 13)).foregroundStyle(Ink.o(0.6))
        }
    }

    private func stretchView(_ t: Theme, _ tint: Color) -> some View {
        let s = model.current
        return VStack(spacing: 20) {
            ZStack {
                Circle().stroke(Ink.o(0.08), lineWidth: 10)
                Circle()
                    .trim(from: 0, to: model.progress)
                    .stroke(tint, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.05), value: model.progress)
                Circle().fill(tint.opacity(0.1)).padding(18)
                VStack(spacing: 0) {
                    // An animated figure doing the stretch; it mirrors when it's time to switch sides.
                    StretchFigure(stretch: s, mirrored: s.sided && model.switched, paused: model.paused, live: true)
                        .frame(width: 190, height: 190)
                        .id("\(s.id)-\(model.switched)")
                        .transition(.opacity)
                    Text("\(model.remaining)")
                        .font(.system(size: 24, weight: .medium, design: t.numeralDesign)).monospacedDigit()
                        .foregroundStyle(Ink.c)
                        .contentTransition(.numericText(countsDown: true))
                        .animation(.smooth, value: model.remaining)
                }
                if s.sided && model.switched && model.elapsed - model.duration / 2 < 2.5 {
                    Text("Switch sides")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(t.isLight ? .white : t.base)
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background(Capsule().fill(tint))
                        .offset(y: 146)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .frame(width: 280, height: 280)
            .animation(.spring(duration: 0.4), value: model.switched)

            VStack(spacing: 8) {
                Text(s.name).font(.system(size: 26, weight: .semibold)).foregroundStyle(Ink.c)
                HStack(spacing: 6) {
                    chip(s.area.title, tint)
                    chip(s.standing ? "Standing" : "Seated", Ink.o(0.6))
                    if s.sided { chip("Both sides", Ink.o(0.6)) }
                    BreathCue(paused: model.paused, tint: tint)
                }
            }

            VStack(alignment: .leading, spacing: 9) {
                ForEach(Array(s.steps.enumerated()), id: \.offset) { i, step in
                    let on = i == model.stepIndex
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("\(i + 1)")
                            .font(.system(size: 11, weight: .bold, design: t.numeralDesign))
                            .foregroundStyle(on ? (t.isLight ? .white : t.base) : Ink.o(0.5))
                            .frame(width: 20, height: 20)
                            .background(Circle().fill(on ? tint : Ink.o(0.08)))
                        Text(step)
                            .font(.system(size: 14, weight: on ? .medium : .regular))
                            .foregroundStyle(on ? Ink.c : Ink.o(0.5))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .animation(.smooth(duration: 0.3), value: model.stepIndex)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Ink.o(0.05)))

            Text(s.why).font(.system(size: 12)).foregroundStyle(Ink.o(0.6)).multilineTextAlignment(.center)
        }
        .id(model.index)
        .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .move(edge: .leading).combined(with: .opacity)))
        .animation(.spring(duration: 0.5), value: model.index)
    }

    private func chip(_ text: String, _ c: Color) -> some View {
        Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(c)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(Capsule().strokeBorder(c.opacity(0.5)))
    }

    private func controls(_ t: Theme, _ tint: Color) -> some View {
        HStack(spacing: 22) {
            Button { model.advance(by: -1) } label: {
                Image(systemName: "backward.fill").font(.system(size: 15)).frame(width: 46, height: 46)
                    .background(Circle().fill(Ink.o(0.08)))
            }
            .buttonStyle(.plain).foregroundStyle(Ink.o(0.8))
            .disabled(model.index == 0)
            .keyboardShortcut(.leftArrow, modifiers: [])

            Button { model.paused.toggle() } label: {
                Image(systemName: model.paused ? "play.fill" : "pause.fill").font(.system(size: 22))
                    .foregroundStyle(t.isLight ? .white : t.base)
                    .frame(width: 66, height: 66)
                    .background(Circle().fill(tint))
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.space, modifiers: [])

            Button { model.prep = 0; model.advance(by: 1) } label: {
                Image(systemName: "forward.fill").font(.system(size: 15)).frame(width: 46, height: 46)
                    .background(Circle().fill(Ink.o(0.08)))
            }
            .buttonStyle(.plain).foregroundStyle(Ink.o(0.8))
            .keyboardShortcut(.rightArrow, modifiers: [])
        }
    }

    private func finishedView(_ t: Theme) -> some View {
        let w = WellnessStore.shared
        let tint = Category.connect.color
        return VStack(spacing: 16) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 84))
                .foregroundStyle(tint)
                .symbolEffect(.bounce, options: .nonRepeating, value: model.finished)
            Text("Nice work").font(.system(size: 30, weight: .semibold)).foregroundStyle(Ink.c)
            Text("\(model.stretches.count) stretch\(model.stretches.count == 1 ? "" : "es") · \(Fmt.duration(max(60, model.movedSeconds))) of movement")
                .font(.system(size: 14)).foregroundStyle(Ink.o(0.7))
            HStack(spacing: 10) {
                summaryTile("\(w.movesToday.count)", "routines today", tint)
                summaryTile("\(w.eyeRestsToday)", "eye rests", Category.work.color)
                summaryTile("\(w.glassesToday)/\(w.settings.waterGoal)", "glasses", Theme.current.water)
            }
            .padding(.top, 6)
            if w.settings.stretchEnabled {
                Text("Next stretch reminder after \(w.settings.stretchInterval) min at your Mac.")
                    .font(.system(size: 12)).foregroundStyle(Ink.o(0.55))
            }
            HStack(spacing: 10) {
                Button("Another round") { model.restart() }.softButton()
                Button("Done", action: close).accentButton().keyboardShortcut(.defaultAction)
            }
            .padding(.top, 8)
        }
    }

    private func summaryTile(_ value: String, _ label: String, _ c: Color) -> some View {
        VStack(spacing: 3) {
            Text(value).font(.system(size: 22, weight: .medium, design: Theme.current.numeralDesign)).monospacedDigit().foregroundStyle(c)
            Text(label).font(.system(size: 11)).foregroundStyle(Ink.o(0.6))
        }
        .frame(width: 120).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Ink.o(0.05)))
    }
}

/// "Breathe in / out" on a slow 8-second rhythm.
struct BreathCue: View {
    var paused: Bool
    var tint: Color
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: paused)) { tl in
            let p = tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 8) / 8
            let inhale = p < 0.5
            let k = inhale ? p * 2 : (1 - p) * 2
            HStack(spacing: 6) {
                Circle().fill(tint).frame(width: 6 + 6 * k, height: 6 + 6 * k).frame(width: 12, height: 12)
                Text(inhale ? "Breathe in" : "Breathe out").font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.o(0.7))
            }
            .padding(.horizontal, 9).padding(.vertical, 3)
            .background(Capsule().fill(Ink.o(0.06)))
        }
    }
}

extension BodyArea {
    @MainActor var tint: Color {
        switch self {
        case .neck: Category.work.color
        case .shoulders: Category.develop.color
        case .back: Category.create.color
        case .wrists: Category.ai.color
        case .hips: Category.connect.color
        case .legs: Category.browse.color
        case .eyes: Category.social.color
        }
    }
}
