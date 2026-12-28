import AppKit
import SwiftUI

struct WellnessScreen: View {
    @Environment(\.narrowLayout) private var narrow
    @State private var showLibrary = false

    var body: some View {
        VStack(spacing: 18) {
            AdaptiveColumns {
                HydrationCard().frame(width: narrow ? nil : 390)
                MovementCard()
            }
            AdaptiveColumns {
                EyesCard()
                BreathingCard()
            }
            stretchLibraryToggle
            if showLibrary {
                StretchLibraryCard()
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private var stretchLibraryToggle: some View {
        Button { withAnimation(.smooth(duration: 0.25)) { showLibrary.toggle() } } label: {
            HStack(spacing: 10) {
                Image(systemName: "list.bullet.rectangle")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.current.accent)
                Text(showLibrary ? "Hide stretch library" : "Browse \(StretchLibrary.all.count) stretches")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Ink.c)
                Text("Filter by body area or start any single stretch")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Ink.o(0.5))
                    .lineLimit(1)
                Spacer()
                Image(systemName: showLibrary ? "chevron.up" : "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Ink.o(0.5))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .glassCard(padding: 14)
    }
}

// MARK: - Hydration

struct HydrationCard: View {
    @State private var w = WellnessStore.shared
    @State private var showSettings = false
    @State private var glassHover = false
    @State private var hoveredDay: (label: String, glasses: Int)?

    var body: some View {
        let t = Theme.current
        let s = w.settings
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                CardHeader(title: "Hydration", symbol: "drop.fill", trailing: "\(Fmt.liters(w.glassesToday * s.glassML)) today")
                Button { showSettings.toggle() } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Ink.o(0.55))
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(Ink.o(0.06)))
                }
                .buttonStyle(.plain)
                .help("Hydration reminders, goal and glass size")
                .accessibilityLabel("Hydration settings")
                .popover(isPresented: $showSettings) { HydrationSettingsPopover() }
            }

            HStack(alignment: .center, spacing: 20) {
                Button { withAnimation(.spring) { w.logGlass() } } label: {
                    WaterGlass(fill: w.waterProgress, color: t.water, lineWidth: 2)
                        .frame(width: 92, height: 122)
                        .animation(.spring(duration: 0.9, bounce: 0.2), value: w.glassesToday)
                        .scaleEffect(glassHover ? 1.04 : 1)
                        .animation(.easeOut(duration: 0.16), value: glassHover)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { glassHover = $0 }
                .help("Click to add a glass")
                .accessibilityLabel("Add a glass of water")

                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(w.glassesToday)")
                            .font(.system(size: 44, weight: .regular, design: t.numeralDesign)).monospacedDigit()
                            .foregroundStyle(Ink.c)
                            .contentTransition(.numericText())
                        Text("of \(s.waterGoal) glasses").font(.system(size: 14, weight: .medium)).foregroundStyle(Ink.o(0.6))
                    }
                    Text(status).font(.system(size: 12)).foregroundStyle(Ink.o(0.6))
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        Button { withAnimation(.spring) { w.logGlass() } } label: {
                            Label("Add a glass", systemImage: "plus")
                        }
                        .buttonStyle(TintButtonStyle(tint: t.accentFill))
                        Button("Undo") { withAnimation(.spring) { w.undoGlass() } }
                            .softButton(compact: true)
                            .disabled(w.glassesToday == 0)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                weekStrip(t)
                Text(hoveredDay.map { "\($0.label) · \($0.glasses) glass\($0.glasses == 1 ? "" : "es")" }
                     ?? "Last 7 days · click the glass or + to log")
                    .font(.system(size: 11))
                    .foregroundStyle(Ink.o(0.5))
                    .monospacedDigit()
            }
        }
        .glassCard()
    }

    private var status: String {
        let left = max(0, w.settings.waterGoal - w.glassesToday)
        if left == 0 { return "Goal reached. Keep sipping through the day." }
        guard w.settings.waterEnabled else { return "\(left) to go. Reminders are off." }
        return "\(left) to go · next reminder in \(Fmt.duration(max(60, w.nextIn(.water))))"
    }

    private func weekStrip(_ t: Theme) -> some View {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        return HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { i in
                let d = cal.date(byAdding: .day, value: i - 6, to: today)!
                let n = w.glasses(on: d)
                let k = min(1, Double(n) / Double(max(w.settings.waterGoal, 1)))
                let label = i == 6 ? "Today" : d.formatted(.dateTime.weekday(.wide))
                let short = i == 6 ? "Today" : d.formatted(.dateTime.weekday(.abbreviated))
                VStack(spacing: 5) {
                    ZStack(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Ink.o(0.07))
                        RoundedRectangle(cornerRadius: 5, style: .continuous).fill(t.water.opacity(k >= 1 ? 1 : 0.7))
                            .frame(height: 34 * k)
                    }
                    .frame(width: 22, height: 34)
                    Text(short)
                        .font(.system(size: 9.5, weight: i == 6 ? .bold : .medium))
                        .foregroundStyle(Ink.o(i == 6 ? 0.9 : 0.5))
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .onHover { inside in
                    hoveredDay = inside ? (label, n) : (hoveredDay?.label == label ? nil : hoveredDay)
                }
                .help("\(label): \(n) glass\(n == 1 ? "" : "es")")
            }
        }
    }
}

private struct HydrationSettingsPopover: View {
    @State private var w = WellnessStore.shared

    var body: some View {
        let t = Theme.current
        let s = w.settings
        VStack(alignment: .leading, spacing: 14) {
            Text("Hydration settings").font(.system(size: 14, weight: .semibold))
            Toggle("Remind me to drink", isOn: Binding(get: { w.settings.waterEnabled }, set: { w.settings.waterEnabled = $0 }))
                .toggleStyle(.switch).tint(t.water).controlSize(.small).font(.system(size: 12.5))

            VStack(alignment: .leading, spacing: 6) {
                Text("Remind every").font(.system(size: 11.5, weight: .medium)).foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    ForEach(WellnessSettings.intervalChoices(base: [30, 45, 60, 90], current: s.waterInterval), id: \.self) { m in
                        Button("\(m)m") { w.settings.waterInterval = m }
                            .softButton(compact: true, selected: s.waterInterval == m)
                    }
                }
            }
            .disabled(!s.waterEnabled)
            .opacity(s.waterEnabled ? 1 : 0.45)

            Divider().opacity(0.4)

            HStack {
                Text("Daily goal").font(.system(size: 12.5))
                Spacer()
                Stepper(value: Binding(get: { w.settings.waterGoal }, set: { w.settings.waterGoal = max(1, min(20, $0)) }), in: 1...20) {
                    Text("\(s.waterGoal) glasses").font(.system(size: 12.5, weight: .semibold)).monospacedDigit()
                }
                .controlSize(.small)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Glass size").font(.system(size: 11.5, weight: .medium)).foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    ForEach([200, 250, 330, 500], id: \.self) { ml in
                        Button("\(ml) ml") { w.settings.glassML = ml }
                            .softButton(compact: true, selected: s.glassML == ml)
                    }
                }
            }

            Divider().opacity(0.4)
            Button("Reminder style & notifications…") { UsageStore.shared.openSettings(.reminders) }
                .buttonStyle(.plain).font(.system(size: 11.5, weight: .medium)).foregroundStyle(t.accent)
        }
        .padding(16)
        .frame(width: 280)
    }
}

// MARK: - Movement

struct MovementCard: View {
    @State private var w = WellnessStore.shared
    @State private var showSettings = false
    @State private var tightAreas: Set<BodyArea> = []

    var body: some View {
        let t = Theme.current
        let (routine, why) = w.suggestion()
        let tint = Category.connect.color
        let interval = TimeInterval(w.settings.stretchInterval * 60)
        // In whole minutes, like the number inside. A new value every second kept the ring animating, and the page redrawing, all the time.
        let frac = min(1, (w.sinceStretch / 60).rounded(.down) * 60 / max(interval, 1))
        let custom = StretchLibrary.customRoutine(for: tightAreas)

        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                CardHeader(title: "Movement", symbol: "figure.cooldown", trailing: "\(w.movesToday.count) routine\(w.movesToday.count == 1 ? "" : "s") today")
                Button { showSettings.toggle() } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Ink.o(0.55))
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(Ink.o(0.06)))
                }
                .buttonStyle(.plain)
                .help("Stretch reminder schedule")
                .accessibilityLabel("Movement settings")
                .popover(isPresented: $showSettings) { MovementSettingsPopover() }
            }

            // Not FlowRow: it never wraps text, so a long line ran past the card in a narrow window.
            HStack(alignment: .center, spacing: 18) {
                ZStack {
                    Circle().stroke(Ink.o(0.08), lineWidth: 9)
                    Circle().trim(from: 0, to: frac)
                        .stroke(frac >= 0.85 ? Category.play.color : tint, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.smooth, value: frac)
                    VStack(spacing: 0) {
                        Text(Fmt.duration(w.sinceStretch < 60 ? 0 : w.sinceStretch))
                            .font(.system(size: 20, weight: .medium, design: t.numeralDesign)).monospacedDigit().foregroundStyle(Ink.c)
                        Text("sitting").font(.system(size: 10.5, weight: .medium)).foregroundStyle(Ink.o(0.55))
                    }
                }
                .frame(width: 100, height: 100)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Suggested now").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Ink.o(0.55))
                    HStack(spacing: 10) {
                        Image(systemName: routine.symbol).font(.system(size: 18)).foregroundStyle(tint)
                            .frame(width: 38, height: 38).background(Circle().fill(tint.opacity(0.15)))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(routine.name).font(.system(size: 16.5, weight: .semibold)).foregroundStyle(Ink.c)
                            Text("\(routine.stretches.count) stretches · \(Fmt.duration(TimeInterval(routine.seconds)))")
                                .font(.system(size: 11.5)).foregroundStyle(Ink.o(0.6))
                        }
                    }
                    Text(why).font(.system(size: 12)).foregroundStyle(Ink.o(0.75)).fixedSize(horizontal: false, vertical: true)
                    Button { w.startRoutine(routine) } label: { Label("Start guided stretch", systemImage: "play.fill") }
                        .buttonStyle(TintButtonStyle(tint: Theme.current.accentFill))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Divider().overlay(Ink.o(0.08))

            VStack(alignment: .leading, spacing: 8) {
                Text("Where are you tight?")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Ink.o(0.6))
                FlowRow(spacing: 6) {
                    ForEach(StretchLibrary.bodyAreas, id: \.self) { area in
                        let on = tightAreas.contains(area)
                        Button {
                            withAnimation(.smooth(duration: 0.18)) {
                                if on { tightAreas.remove(area) } else { tightAreas.insert(area) }
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Circle().fill(area.tint).frame(width: 6, height: 6)
                                Text(area.title).font(.system(size: 11.5, weight: on ? .semibold : .medium))
                            }
                        }
                        .softButton(compact: true, selected: on)
                    }
                }
                if let custom {
                    HStack(spacing: 8) {
                        Button {
                            w.startRoutine(custom)
                            tightAreas.removeAll()
                        } label: {
                            Label("Start \(custom.stretches.count)-stretch reset · \(Fmt.duration(TimeInterval(custom.seconds)))", systemImage: "play.fill")
                        }
                        .buttonStyle(TintButtonStyle(tint: Theme.current.accentFill))
                        Button("Clear") { withAnimation(.smooth) { tightAreas.removeAll() } }
                            .softButton(compact: true)
                    }
                    .padding(.top, 2)
                    .transition(.opacity)
                }
            }

            FlowRow(spacing: 8) {
                ForEach(StretchLibrary.routines.filter { $0.id != routine.id && $0.id != "eye-rest" }) { r in
                    Button { w.startRoutine(r) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: r.symbol).font(.system(size: 11, weight: .semibold))
                            Text(r.name).font(.system(size: 12, weight: .medium))
                            Text(Fmt.duration(TimeInterval(r.seconds))).font(.system(size: 11, design: t.numeralDesign)).foregroundStyle(Ink.o(0.5))
                        }
                        .foregroundStyle(Ink.o(0.9))
                        .padding(.horizontal, 11).padding(.vertical, 6)
                        .pillSurface()
                    }
                    .buttonStyle(.plain)
                    .help("\(r.blurb) (\(r.stretches.count) stretches)")
                }
            }
        }
        .glassCard(padding: 20)
    }
}

private struct MovementSettingsPopover: View {
    @State private var w = WellnessStore.shared

    var body: some View {
        let tint = Category.connect.color
        let s = w.settings
        VStack(alignment: .leading, spacing: 14) {
            Text("Movement reminders").font(.system(size: 14, weight: .semibold))
            Toggle("Stretch reminders", isOn: Binding(get: { w.settings.stretchEnabled }, set: { w.settings.stretchEnabled = $0 }))
                .toggleStyle(.switch).tint(tint).controlSize(.small).font(.system(size: 12.5))

            Text(s.stretchEnabled
                 ? "Next in \(Fmt.duration(max(60, w.nextIn(.stretch)))) of active time · 5 min away resets the clock."
                 : "Reminders are off.")
                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 6) {
                Text("Remind every").font(.system(size: 11.5, weight: .medium)).foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    ForEach(WellnessSettings.intervalChoices(base: [30, 45, 60, 90], current: s.stretchInterval), id: \.self) { m in
                        Button("\(m)m") { w.settings.stretchInterval = m }
                            .softButton(compact: true, selected: s.stretchInterval == m)
                    }
                }
            }
            .disabled(!s.stretchEnabled)
            .opacity(s.stretchEnabled ? 1 : 0.45)

            Divider().opacity(0.4)
            Button("Reminder style & notifications…") { UsageStore.shared.openSettings(.reminders) }
                .buttonStyle(.plain).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Theme.current.accent)
        }
        .padding(16)
        .frame(width: 280)
    }
}

// MARK: - Inline 20-20-20 Eye Rest

struct EyesCard: View {
    @State private var w = WellnessStore.shared
    @State private var showSettings = false
    @State private var remaining: Double? = nil
    @State private var doneBanner = false
    @State private var timer: Timer?

    private let duration: Double = 20

    var body: some View {
        let tint = Theme.current.eyes
        let t = Theme.current
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                CardHeader(title: "Eyes", symbol: "eye", trailing: "\(w.eyeRestsToday) rest\(w.eyeRestsToday == 1 ? "" : "s") today")
                Button { showSettings.toggle() } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Ink.o(0.55))
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(Ink.o(0.06)))
                }
                .buttonStyle(.plain)
                .help("Eye rest reminder schedule")
                .accessibilityLabel("Eye rest settings")
                .popover(isPresented: $showSettings) { EyesSettingsPopover() }
            }

            if let left = remaining {
                HStack(spacing: 16) {
                    ZStack {
                        Circle().stroke(Ink.o(0.1), lineWidth: 5)
                        Circle()
                            .trim(from: 0, to: max(0, min(1, 1 - left / duration)))
                            .stroke(tint, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.linear(duration: 0.1), value: left)
                        Text("\(Int(ceil(left)))")
                            .font(.system(size: 18, weight: .semibold, design: t.numeralDesign))
                            .monospacedDigit()
                            .foregroundStyle(Ink.c)
                            .contentTransition(.numericText(countsDown: true))
                    }
                    .frame(width: 54, height: 54)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Look 20 feet away").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Ink.c)
                        Text("Soften your gaze and blink slowly. A chime plays at 0.")
                            .font(.system(size: 11.5)).foregroundStyle(Ink.o(0.6))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Button("Stop") { stop() }.softButton(compact: true)
                }
                .transition(.opacity)
            } else if doneBanner {
                HStack(spacing: 14) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 28))
                        .foregroundStyle(tint)
                        .frame(width: 50, height: 50)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Eyes rested").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Ink.c)
                        Text("Logged for today. Back to your screen whenever you're ready.")
                            .font(.system(size: 11.5)).foregroundStyle(Ink.o(0.6))
                    }
                    Spacer()
                }
                .transition(.opacity)
            } else {
                HStack(spacing: 14) {
                    NudgeArt(kind: .eyes, detail: nil, size: 50)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("20-20-20 rule").font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.c)
                        Text(w.settings.eyesEnabled
                             ? "Look 20 feet away for 20s · next reminder in \(Fmt.duration(max(60, w.nextIn(.eyes))))."
                             : "Every 20 minutes, look 20 feet away for 20 seconds.")
                            .font(.system(size: 11.5)).foregroundStyle(Ink.o(0.6))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Button("Rest 20s") { start() }
                        .buttonStyle(TintButtonStyle(tint: Theme.current.accentFill))
                }
            }
        }
        .glassCard()
        .onDisappear { stop() }
    }

    private func start() {
        stop()
        doneBanner = false
        withAnimation(.smooth(duration: 0.2)) { remaining = duration }
        // From the clock, not by counting ticks: macOS slows the timers of an app that isn't in front.
        let end = Date().addingTimeInterval(duration)
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
            MainActor.assumeIsolated {
                guard remaining != nil else { stop(); return }
                let next = max(0, end.timeIntervalSinceNow)
                if next <= 0 {
                    stop()
                    w.eyesDone()
                    if let s = NSSound(named: "Glass") { s.volume = 0.35; s.play() }
                    withAnimation(.smooth) { doneBanner = true }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) {
                        withAnimation(.smooth) { doneBanner = false }
                    }
                } else {
                    remaining = next
                }
            }
        }
    }

    private func stop() {
        timer?.invalidate(); timer = nil
        if remaining != nil { withAnimation(.smooth(duration: 0.2)) { remaining = nil } }
    }
}

private struct EyesSettingsPopover: View {
    @State private var w = WellnessStore.shared

    var body: some View {
        let tint = Theme.current.eyes
        let s = w.settings
        VStack(alignment: .leading, spacing: 14) {
            Text("Eye rest reminders").font(.system(size: 14, weight: .semibold))
            Toggle("Remind me to rest my eyes", isOn: Binding(get: { w.settings.eyesEnabled }, set: { w.settings.eyesEnabled = $0 }))
                .toggleStyle(.switch).tint(tint).controlSize(.small).font(.system(size: 12.5))

            VStack(alignment: .leading, spacing: 6) {
                Text("Remind every").font(.system(size: 11.5, weight: .medium)).foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    ForEach(WellnessSettings.intervalChoices(base: [20, 30, 45], current: s.eyesInterval), id: \.self) { m in
                        Button("\(m)m") { w.settings.eyesInterval = m }
                            .softButton(compact: true, selected: s.eyesInterval == m)
                    }
                }
            }
            .disabled(!s.eyesEnabled)
            .opacity(s.eyesEnabled ? 1 : 0.45)

            Divider().opacity(0.4)
            Button("Reminder style & notifications…") { UsageStore.shared.openSettings(.reminders) }
                .buttonStyle(.plain).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Theme.current.accent)
        }
        .padding(16)
        .frame(width: 260)
    }
}

// MARK: - Inline Calm Breathing (1 min, 4-4-4 rhythm)

enum BreathCycle {
    enum Phase: String, Equatable {
        case inhale = "Breathe in"
        case hold = "Hold"
        case exhale = "Breathe out"
    }

    static let totalSeconds: Double = 60
    static let phaseSeconds: Double = 4
    static let cycleSeconds: Double = 12

    /// Pure state at `elapsed` seconds into a 60-second 4-4-4 breathing reset.
    nonisolated static func state(at elapsed: Double) -> (phase: Phase, scale: Double, phaseRemaining: Int, totalRemaining: Int) {
        let clamped = max(0, min(totalSeconds, elapsed))
        let inCycle = clamped.truncatingRemainder(dividingBy: cycleSeconds)
        let phase: Phase
        let frac: Double
        if inCycle < phaseSeconds {
            phase = .inhale
            frac = inCycle / phaseSeconds
        } else if inCycle < phaseSeconds * 2 {
            phase = .hold
            frac = (inCycle - phaseSeconds) / phaseSeconds
        } else {
            phase = .exhale
            frac = (inCycle - phaseSeconds * 2) / phaseSeconds
        }
        // Smooth cosine easing so the circle glides rather than bouncing mechanically.
        let eased = 0.5 - 0.5 * cos(frac * .pi)
        let scale: Double = switch phase {
        case .inhale: 0.48 + 0.52 * eased
        case .hold: 1.0
        case .exhale: 1.0 - 0.52 * eased
        }
        let phaseLeft = max(1, Int(ceil(phaseSeconds * (1 - frac))))
        let totalLeft = max(0, Int(ceil(totalSeconds - clamped)))
        return (phase, scale, phaseLeft, totalLeft)
    }
}

struct BreathingCard: View {
    @State private var elapsed: Double? = nil
    @State private var doneBanner = false
    @State private var timer: Timer?

    var body: some View {
        let tint = Theme.current.water
        let t = Theme.current
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "Breathe", symbol: "wind", trailing: elapsed.map { "\(BreathCycle.state(at: $0).totalRemaining)s left" } ?? "1 min · 4-4-4")
                .frame(minHeight: 26)   // as tall as the Eyes header beside it, which has a button

            if let el = elapsed {
                let st = BreathCycle.state(at: el)
                HStack(spacing: 16) {
                    ZStack {
                        Circle().stroke(tint.opacity(0.22), lineWidth: 2)
                        Circle()
                            .fill(tint.opacity(0.28))
                            .overlay(Circle().strokeBorder(tint, lineWidth: 2))
                            .scaleEffect(st.scale)
                            .animation(.linear(duration: 0.08), value: st.scale)
                        Text("\(st.phaseRemaining)")
                            .font(.system(size: 16, weight: .semibold, design: t.numeralDesign))
                            .monospacedDigit()
                            .foregroundStyle(Ink.c)
                    }
                    .frame(width: 54, height: 54)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(st.phase.rawValue)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Ink.c)
                            .contentTransition(.opacity)
                        Text("Five slow cycles: 4s in, 4s hold, 4s out.")
                            .font(.system(size: 11.5)).foregroundStyle(Ink.o(0.6))
                    }
                    Spacer(minLength: 8)
                    Button("Stop") { stop() }.softButton(compact: true)
                }
                .transition(.opacity)
            } else if doneBanner {
                HStack(spacing: 14) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 28))
                        .foregroundStyle(tint)
                        .frame(width: 50, height: 50)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Minute complete").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Ink.c)
                        Text("Shoulders down, jaw unclenched.").font(.system(size: 11.5)).foregroundStyle(Ink.o(0.6))
                    }
                    Spacer()
                }
                .transition(.opacity)
            } else {
                HStack(spacing: 14) {
                    ZStack {
                        Circle().stroke(tint.opacity(0.25), lineWidth: 2)
                        Circle().fill(tint.opacity(0.18)).frame(width: 32, height: 32)
                        Image(systemName: "wind").font(.system(size: 16, weight: .medium)).foregroundStyle(tint)
                    }
                    .frame(width: 50, height: 50)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Calm breathing").font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.c)
                        Text("Five slow 4-4-4 cycles to settle your pace before a call or after tough work.")
                            .font(.system(size: 11.5)).foregroundStyle(Ink.o(0.6))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Button("Breathe · 1m") { start() }
                        .buttonStyle(TintButtonStyle(tint: Theme.current.accentFill))
                }
            }
        }
        .glassCard()
        .onDisappear { stop() }
    }

    private func start() {
        stop()
        doneBanner = false
        withAnimation(.smooth(duration: 0.2)) { elapsed = 0 }
        let began = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { _ in
            MainActor.assumeIsolated {
                guard elapsed != nil else { stop(); return }
                let next = Date().timeIntervalSince(began)
                if next >= BreathCycle.totalSeconds {
                    stop()
                    if let s = NSSound(named: "Glass") { s.volume = 0.35; s.play() }
                    withAnimation(.smooth) { doneBanner = true }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) {
                        withAnimation(.smooth) { doneBanner = false }
                    }
                } else {
                    elapsed = next
                }
            }
        }
    }

    private func stop() {
        timer?.invalidate(); timer = nil
        if elapsed != nil { withAnimation(.smooth(duration: 0.2)) { elapsed = nil } }
    }
}

// MARK: - Library

struct StretchLibraryCard: View {
    @State private var area: BodyArea?

    var body: some View {
        let list = StretchLibrary.all.filter { area == nil || $0.area == area }
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "Stretch library", symbol: "list.bullet.rectangle", trailing: "\(list.count) stretches · click one to start")
            FlowRow(spacing: 6) {
                filter(nil, "All")
                ForEach(BodyArea.allCases, id: \.self) { a in filter(a, a.title) }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 10)], spacing: 10) {
                ForEach(list) { s in StretchTile(stretch: s) }
            }
        }
        .glassCard()
    }

    private func filter(_ a: BodyArea?, _ title: String) -> some View {
        let on = area == a
        return Button { withAnimation(.smooth) { area = a } } label: {
            HStack(spacing: 5) {
                if let a { Circle().fill(a.tint).frame(width: 7, height: 7) }
                Text(title).font(.system(size: 12, weight: on ? .semibold : .medium))
            }
        }
        .softButton(compact: true, selected: on)
    }
}

struct StretchTile: View {
    var stretch: Stretch
    @State private var hover = false
    @State private var acting = false

    var body: some View {
        let s = stretch
        let tint = s.area.tint
        Button { WellnessStore.shared.startStretch(s) } label: {
            HStack(alignment: .top, spacing: 12) {
                // Still until you hover, then it acts the stretch out for a few seconds. A pointer can rest here for
                // an hour, and every frame redraws the glass card around the figure.
                StretchFigure(stretch: s, animated: acting)
                    .padding(2)
                    .frame(width: 58, height: 58)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(tint.opacity(0.12)))
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(s.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.c).lineLimit(1)
                        Spacer(minLength: 4)
                        Image(systemName: "play.circle.fill").font(.system(size: 16)).foregroundStyle(tint)
                            .opacity(hover ? 1 : 0)
                    }
                    Text("\(s.area.title) · \(s.seconds)s\(s.sided ? " · both sides" : "")\(s.standing ? " · standing" : "")")
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(tint)
                    Text(s.why).font(.system(size: 11.5)).foregroundStyle(Ink.o(0.6)).lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(hover ? tint.opacity(0.1) : Ink.o(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(hover ? tint.opacity(0.5) : Ink.o(0.07)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.smooth(duration: 0.2)) { hover = h } }
        .task(id: hover) {
            acting = hover
            guard hover, (try? await Task.sleep(for: .seconds(8))) != nil else { return }
            acting = false
        }
        .help(s.steps.joined(separator: "\n"))
    }
}
