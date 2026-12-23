import SwiftUI

struct WellnessScreen: View {
    var body: some View {
        VStack(spacing: 18) {
            HStack(alignment: .top, spacing: 18) {
                HydrationCard().frame(width: 400)
                MovementCard()
            }
            .fixedSize(horizontal: false, vertical: true)
            StretchLibraryCard()
            HStack(alignment: .top, spacing: 18) {
                EyesCard()
                ReminderStyleCard()
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Hydration

struct HydrationCard: View {
    @State private var w = WellnessStore.shared

    var body: some View {
        let t = Theme.current
        let s = w.settings
        VStack(alignment: .leading, spacing: 16) {
            CardHeader(title: "Hydration", symbol: "drop.fill", trailing: "\(Fmt.liters(w.glassesToday * s.glassML)) today")
            HStack(alignment: .center, spacing: 22) {
                WaterGlass(fill: w.waterProgress, color: t.water, lineWidth: 2)
                    .frame(width: 96, height: 128)
                    .animation(.spring(duration: 0.9, bounce: 0.2), value: w.glassesToday)
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(w.glassesToday)")
                            .font(.system(size: 44, weight: .regular, design: t.numeralDesign)).monospacedDigit()
                            .foregroundStyle(Ink.c)
                            .contentTransition(.numericText())
                        Text("of \(s.waterGoal) glasses").font(.system(size: 14, weight: .medium)).foregroundStyle(Ink.o(0.6))
                    }
                    Text(status).font(.system(size: 12)).foregroundStyle(Ink.o(0.6))
                    HStack(spacing: 8) {
                        Button { withAnimation(.spring) { w.logGlass() } } label: {
                            Label("Add a glass", systemImage: "plus")
                        }
                        .buttonStyle(TintButtonStyle(tint: t.water))
                        Button("Undo") { withAnimation(.spring) { w.undoGlass() } }
                            .softButton(compact: true)
                            .disabled(w.glassesToday == 0)
                    }
                }
            }
            weekStrip(t)
            Divider().overlay(Ink.o(0.08))
            Toggle(isOn: Binding(get: { w.settings.waterEnabled }, set: { w.settings.waterEnabled = $0 })) {
                Text("Remind me to drink").font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.c)
            }
            .toggleStyle(.switch).tint(t.water)
            HStack(spacing: 6) {
                Text("Every").font(.system(size: 11.5)).foregroundStyle(Ink.o(0.6))
                ForEach([30, 45, 60, 90], id: \.self) { m in
                    Button("\(m)m") { w.settings.waterInterval = m }
                        .softButton(compact: true, selected: s.waterInterval == m)
                }
                Spacer()
                Stepper(value: Binding(get: { w.settings.waterGoal }, set: { w.settings.waterGoal = max(1, min(20, $0)) }), in: 1...20) {
                    Text("Goal \(s.waterGoal)").font(.system(size: 11.5, weight: .medium)).foregroundStyle(Ink.o(0.75))
                }
                .controlSize(.small)
            }
            .disabled(!s.waterEnabled)
            .opacity(s.waterEnabled ? 1 : 0.5)
            HStack(spacing: 6) {
                Text("Glass size").font(.system(size: 11.5)).foregroundStyle(Ink.o(0.6))
                ForEach([200, 250, 330, 500], id: \.self) { ml in
                    Button("\(ml) ml") { w.settings.glassML = ml }
                        .softButton(compact: true, selected: s.glassML == ml)
                }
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
                VStack(spacing: 5) {
                    ZStack(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Ink.o(0.07))
                        RoundedRectangle(cornerRadius: 5, style: .continuous).fill(t.water.opacity(k >= 1 ? 1 : 0.7))
                            .frame(height: 34 * k)
                    }
                    .frame(width: 22, height: 34)
                    Text(i == 6 ? "Today" : d.formatted(.dateTime.weekday(.abbreviated)))
                        .font(.system(size: 9.5, weight: i == 6 ? .bold : .medium)).foregroundStyle(Ink.o(i == 6 ? 0.9 : 0.5))
                }
                .frame(maxWidth: .infinity)
                .help("\(n) glass\(n == 1 ? "" : "es")")
            }
        }
    }
}

// MARK: - Eyes

struct EyesCard: View {
    @State private var w = WellnessStore.shared

    var body: some View {
        let tint = Category.work.color
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Eyes", symbol: "eye", trailing: "\(w.eyeRestsToday) rest\(w.eyeRestsToday == 1 ? "" : "s") today")
            HStack(spacing: 14) {
                NudgeArt(kind: .eyes, detail: nil, size: 50)
                VStack(alignment: .leading, spacing: 3) {
                    Text("20-20-20 rule").font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.c)
                    Text("Every 20 minutes, look 20 feet away for 20 seconds.").font(.system(size: 11.5)).foregroundStyle(Ink.o(0.6))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button("Rest now") { w.startRoutine(StretchLibrary.routine("eye-rest")!) }
                    .buttonStyle(TintButtonStyle(tint: tint))
            }
            HStack(spacing: 6) {
                Toggle(isOn: Binding(get: { w.settings.eyesEnabled }, set: { w.settings.eyesEnabled = $0 })) {
                    Text("Remind me").font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.c)
                }
                .toggleStyle(.switch).tint(tint).controlSize(.small)
                Spacer()
                ForEach([20, 30, 45], id: \.self) { m in
                    Button("\(m)m") { w.settings.eyesInterval = m }
                        .softButton(compact: true, selected: w.settings.eyesInterval == m)
                }
                .disabled(!w.settings.eyesEnabled)
                .opacity(w.settings.eyesEnabled ? 1 : 0.5)
            }
        }
        .glassCard()
    }
}

// MARK: - Reminder style

struct ReminderStyleCard: View {
    @State private var center = NudgeCenter.shared
    @State private var tools = ToolsStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "How reminders look", symbol: "rectangle.stack.badge.person.crop")
            Picker("", selection: Binding(get: { center.style }, set: { center.style = $0; if $0 != .inApp { tools.requestNotifications() } })) {
                ForEach(NudgeStyle.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Text(center.style.blurb).font(.system(size: 11.5)).foregroundStyle(Ink.o(0.6)).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Text("Preview").font(.system(size: 11.5)).foregroundStyle(Ink.o(0.6))
                Button { center.preview(.water) } label: { Label("Water", systemImage: "drop.fill") }.softButton(compact: true)
                Button { center.preview(.stretch) } label: { Label("Stretch", systemImage: "figure.cooldown") }.softButton(compact: true)
                Button { center.preview(.eyes) } label: { Label("Eyes", systemImage: "eye") }.softButton(compact: true)
            }
            if center.style != .inApp { NotificationStatusRow() }
        }
        .glassCard()
    }
}

// MARK: - Movement

struct MovementCard: View {
    @State private var w = WellnessStore.shared

    var body: some View {
        let t = Theme.current
        let (routine, why) = w.suggestion()
        let tint = Category.connect.color
        let interval = TimeInterval(w.settings.stretchInterval * 60)
        // In whole minutes, like the number inside. A new value every second kept the ring animating, and the page redrawing, all the time.
        let frac = min(1, (w.sinceStretch / 60).rounded(.down) * 60 / max(interval, 1))
        VStack(alignment: .leading, spacing: 16) {
            CardHeader(title: "Movement", symbol: "figure.cooldown", trailing: "\(w.movesToday.count) routine\(w.movesToday.count == 1 ? "" : "s") today")
            HStack(alignment: .center, spacing: 22) {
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
                .frame(width: 104, height: 104)

                VStack(alignment: .leading, spacing: 8) {
                    Text("SUGGESTED NOW").font(.system(size: 9.5, weight: .bold)).tracking(1.4).foregroundStyle(tint)
                    HStack(spacing: 10) {
                        Image(systemName: routine.symbol).font(.system(size: 20)).foregroundStyle(tint)
                            .frame(width: 40, height: 40).background(Circle().fill(tint.opacity(0.15)))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(routine.name).font(.system(size: 17, weight: .semibold)).foregroundStyle(Ink.c)
                            Text("\(routine.stretches.count) stretches · \(Fmt.duration(TimeInterval(routine.seconds)))")
                                .font(.system(size: 11.5)).foregroundStyle(Ink.o(0.6))
                        }
                    }
                    Text(why).font(.system(size: 12.5)).foregroundStyle(Ink.o(0.75)).fixedSize(horizontal: false, vertical: true)
                    Button { w.startRoutine(routine) } label: { Label("Start guided stretch", systemImage: "play.fill") }
                        .buttonStyle(TintButtonStyle(tint: tint))
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                ForEach(StretchLibrary.routines.filter { $0.id != routine.id }) { r in
                    Button { w.startRoutine(r) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: r.symbol).font(.system(size: 11, weight: .semibold))
                            Text(r.name).font(.system(size: 12, weight: .medium))
                            Text(Fmt.duration(TimeInterval(r.seconds))).font(.system(size: 11, design: t.numeralDesign)).foregroundStyle(Ink.o(0.5))
                        }
                        .foregroundStyle(Ink.o(0.9))
                        .padding(.horizontal, 11).padding(.vertical, 7)
                        .pillSurface()
                    }
                    .buttonStyle(.plain)
                }
            }
            Divider().overlay(Ink.o(0.08))
            HStack(spacing: 6) {
                Toggle(isOn: Binding(get: { w.settings.stretchEnabled }, set: { w.settings.stretchEnabled = $0 })) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Stretch reminders").font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.c)
                        Text(w.settings.stretchEnabled ? "Next in \(Fmt.duration(max(60, w.nextIn(.stretch)))) of active time · 5 min away resets it"
                                                       : "Off")
                            .font(.system(size: 11)).foregroundStyle(Ink.o(0.55))
                    }
                }
                .toggleStyle(.switch).tint(tint)
                Spacer()
                ForEach([30, 45, 60, 90], id: \.self) { m in
                    Button("\(m)m") { w.settings.stretchInterval = m }
                        .softButton(compact: true, selected: w.settings.stretchInterval == m)
                }
                .disabled(!w.settings.stretchEnabled)
                .opacity(w.settings.stretchEnabled ? 1 : 0.5)
            }
        }
        .glassCard(padding: 20)
    }
}

// MARK: - Library

struct StretchLibraryCard: View {
    @State private var area: BodyArea?

    var body: some View {
        let list = StretchLibrary.all.filter { area == nil || $0.area == area }
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "Stretch library", symbol: "list.bullet.rectangle", trailing: "\(list.count) stretches · click one to start")
            HStack(spacing: 6) {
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
