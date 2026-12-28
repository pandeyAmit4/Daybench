import AppKit
import Observation
import SwiftUI

// MARK: - Stretch library

enum BodyArea: String, CaseIterable, Codable {
    case neck, shoulders, back, wrists, hips, legs, eyes
    var title: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .neck: "figure.mind.and.body"
        case .shoulders: "figure.arms.open"
        case .back: "figure.flexibility"
        case .wrists: "hand.raised.fingers.spread"
        case .hips: "figure.cooldown"
        case .legs: "figure.walk"
        case .eyes: "eye"
        }
    }
}

struct Stretch: Identifiable, Hashable {
    var id: String
    var name: String
    var area: BodyArea
    var symbol: String
    var seconds: Int
    var sided = false          // hold one side, then switch at the halfway mark
    var standing = false
    var steps: [String]
    var why: String
}

struct Routine: Identifiable, Hashable {
    var id: String
    var name: String
    var blurb: String
    var symbol: String
    var stretchIDs: [String]
    var stretches: [Stretch] { stretchIDs.compactMap(StretchLibrary.stretch) }
    var seconds: Int { stretches.reduce(0) { $0 + $1.seconds } }
}

enum StretchLibrary {
    static let all: [Stretch] = [
        Stretch(id: "neck-tilt", name: "Side neck tilt", area: .neck, symbol: "figure.mind.and.body", seconds: 30, sided: true,
                steps: ["Sit tall and let your shoulders drop away from your ears.",
                        "Tilt your right ear toward your right shoulder.",
                        "Rest your right hand lightly on your head for a gentle extra stretch.",
                        "Breathe slowly; switch sides at the chime."],
                why: "Releases the side of the neck that tightens when you lean toward a screen."),
        Stretch(id: "chin-tuck", name: "Chin tucks", area: .neck, symbol: "figure.stand", seconds: 25,
                steps: ["Look straight ahead, ears over shoulders.",
                        "Glide your chin straight back, making a double chin.",
                        "Hold for 3 seconds, then release.",
                        "Repeat slowly about six times."],
                why: "Resets forward-head posture, the classic 'screen neck'."),
        Stretch(id: "shoulder-rolls", name: "Shoulder rolls", area: .shoulders, symbol: "figure.arms.open", seconds: 25,
                steps: ["Lift both shoulders up toward your ears.",
                        "Squeeze them back, then let them drop down.",
                        "Make ten slow backward circles.",
                        "Finish with five forward circles."],
                why: "Loosens the upper traps that hold tension while you type."),
        Stretch(id: "chest-opener", name: "Chest opener", area: .shoulders, symbol: "figure.taichi", seconds: 30,
                steps: ["Clasp your hands behind your back, or hold the sides of your chair.",
                        "Squeeze your shoulder blades together.",
                        "Lift your chest and gaze slightly upward.",
                        "Hold and breathe into your ribs."],
                why: "Opens the chest and counters rounded shoulders."),
        Stretch(id: "upper-back", name: "Upper-back reach", area: .back, symbol: "figure.pilates", seconds: 25,
                steps: ["Interlace your fingers and push your palms forward at shoulder height.",
                        "Round your upper back, like hugging a big ball.",
                        "Let your head drop gently between your arms.",
                        "Hold and feel your shoulder blades spread apart."],
                why: "Stretches the muscles between your shoulder blades."),
        Stretch(id: "side-reach", name: "Overhead side reach", area: .back, symbol: "figure.flexibility", seconds: 30, sided: true,
                steps: ["Reach both arms overhead.",
                        "Hold your right wrist with your left hand.",
                        "Lean gently to the left, lengthening your right side.",
                        "Switch sides at the chime."],
                why: "Lengthens the sides of your torso after long sitting."),
        Stretch(id: "seated-twist", name: "Seated twist", area: .back, symbol: "figure.yoga", seconds: 30, sided: true,
                steps: ["Sit tall with both feet flat on the floor.",
                        "Place your right hand on your left knee.",
                        "Turn your chest to the left, left hand on the chair back.",
                        "Grow taller as you breathe in; switch at the chime."],
                why: "Gently mobilizes your spine and relieves lower-back stiffness."),
        Stretch(id: "wrist-flexor", name: "Wrist flexor stretch", area: .wrists, symbol: "hand.raised.fingers.spread", seconds: 30, sided: true,
                steps: ["Extend your right arm in front of you, palm up.",
                        "With your other hand, gently draw your fingers back toward you.",
                        "Keep your elbow straight; hold without bouncing.",
                        "Switch hands at the chime."],
                why: "Relieves the forearm muscles you use for typing and the trackpad."),
        Stretch(id: "wrist-extensor", name: "Wrist extensor stretch", area: .wrists, symbol: "hand.wave", seconds: 30, sided: true,
                steps: ["Extend your right arm, palm facing down.",
                        "Gently press the back of your hand so your fingers point down.",
                        "Hold and feel the top of your forearm lengthen.",
                        "Switch hands at the chime."],
                why: "Balances the flexor stretch and eases mouse-hand tension."),
        Stretch(id: "fist-spread", name: "Fist and spread", area: .wrists, symbol: "hands.and.sparkles", seconds: 20,
                steps: ["Make a firm fist with both hands for 3 seconds.",
                        "Spread your fingers as wide as they go for 3 seconds.",
                        "Repeat about five times.",
                        "Finish by shaking your hands out loosely."],
                why: "Gets blood moving through hands that have been still on the keys."),
        Stretch(id: "hip-flexor", name: "Standing hip opener", area: .hips, symbol: "figure.cooldown", seconds: 40, sided: true, standing: true,
                steps: ["Stand up and step your right foot back into a short lunge.",
                        "Tuck your pelvis under and squeeze your right glute.",
                        "Feel the stretch across the front of your right hip.",
                        "Hold the chair or desk for balance; switch at the chime."],
                why: "Sitting shortens the hip flexors; this undoes it."),
        Stretch(id: "forward-fold", name: "Standing forward fold", area: .legs, symbol: "figure.roll", seconds: 30, standing: true,
                steps: ["Stand with feet hip-width apart, knees soft.",
                        "Hinge at your hips and let your upper body hang.",
                        "Let your arms and head be heavy; sway gently.",
                        "Roll up slowly, one vertebra at a time."],
                why: "Stretches hamstrings and decompresses your back."),
        Stretch(id: "calf-raises", name: "Calf raises", area: .legs, symbol: "figure.step.training", seconds: 30, standing: true,
                steps: ["Stand tall, holding the desk lightly.",
                        "Rise up onto your toes.",
                        "Lower slowly, taking about two seconds.",
                        "Repeat about fifteen times."],
                why: "Pumps blood back from your legs after a long sit."),
        Stretch(id: "eyes-20", name: "20-20-20 eye reset", area: .eyes, symbol: "eye", seconds: 20,
                steps: ["Look away from your screen.",
                        "Find something about 6 metres (20 feet) away.",
                        "Let your eyes soften and focus on it.",
                        "Blink slowly a few times."],
                why: "Relaxes the focusing muscles that lock up at screen distance."),
        Stretch(id: "palming", name: "Palming", area: .eyes, symbol: "hand.raised", seconds: 30,
                steps: ["Rub your palms together until they're warm.",
                        "Cup them over your closed eyes without pressing.",
                        "Breathe slowly and enjoy the darkness.",
                        "Lower your hands and open your eyes gently."],
                why: "Gives tired eyes a few seconds of complete rest."),
    ]

    static let routines: [Routine] = [
        Routine(id: "desk-reset", name: "Desk reset", blurb: "Neck, shoulders, back and wrists", symbol: "sparkles",
                stretchIDs: ["neck-tilt", "shoulder-rolls", "chest-opener", "seated-twist", "wrist-flexor"]),
        Routine(id: "neck-shoulders", name: "Neck & shoulders", blurb: "For screen neck and tight traps", symbol: "figure.mind.and.body",
                stretchIDs: ["chin-tuck", "neck-tilt", "shoulder-rolls", "upper-back"]),
        Routine(id: "typing-hands", name: "Typing hands", blurb: "Wrists and forearms after long typing", symbol: "hand.raised.fingers.spread",
                stretchIDs: ["fist-spread", "wrist-flexor", "wrist-extensor"]),
        Routine(id: "stand-up", name: "Stand up", blurb: "Hips and legs after a long sit", symbol: "figure.walk",
                stretchIDs: ["hip-flexor", "forward-fold", "calf-raises"]),
        Routine(id: "eye-rest", name: "Eye rest", blurb: "Look far, then rest in the dark", symbol: "eye",
                stretchIDs: ["eyes-20", "palming"]),
    ]

    static func stretch(_ id: String) -> Stretch? { all.first { $0.id == id } }
    static func routine(_ id: String) -> Routine? { routines.first { $0.id == id } }

    /// Areas you can target when building a quick "where are you tight?" stretch routine.
    static let bodyAreas: [BodyArea] = [.neck, .shoulders, .back, .wrists, .hips, .legs]

    /// Builds a targeted routine for the selected body areas with its real summed duration.
    static func customRoutine(for areas: Set<BodyArea>) -> Routine? {
        let ordered = bodyAreas.filter { areas.contains($0) }
        guard !ordered.isEmpty else { return nil }
        let perAreaCap = ordered.count == 1 ? 3 : 2
        var ids: [String] = []
        for area in ordered {
            ids.append(contentsOf: all.filter { $0.area == area }.prefix(perAreaCap).map(\.id))
        }
        guard !ids.isEmpty else { return nil }
        let titles = ordered.map(\.title)
        let name: String
        switch titles.count {
        case 1: name = "\(titles[0]) reset"
        case 2: name = "\(titles[0]) & \(titles[1])"
        default: name = titles.dropLast().joined(separator: ", ") + " & " + titles.last!
        }
        return Routine(
            id: "custom-\(ordered.map(\.rawValue).joined(separator: "-"))",
            name: name,
            blurb: "Targeted stretches for \(name.lowercased())",
            symbol: ordered[0].symbol,
            stretchIDs: ids
        )
    }
}

// MARK: - Settings

struct WellnessSettings: Codable {
    var waterEnabled = true
    var waterInterval = 60          // minutes at the Mac
    var waterGoal = 8               // glasses a day
    var glassML = 250
    var stretchEnabled = true
    var stretchInterval = 45        // minutes of unbroken activity
    var eyesEnabled = false
    var eyesInterval = 20
    var waterLog: [String: [Date]] = [:]
    var moveLog: [String: [String]] = [:]   // day → routine names
    var eyeLog: [String: Int] = [:]

    /// Keeps standard preset choices and includes any previously saved custom interval (like legacy 50m) so one pill is always selected.
    static func intervalChoices(base: [Int], current: Int) -> [Int] {
        base.contains(current) ? base : (base + [current]).sorted()
    }
}

// MARK: - Engine

@MainActor
@Observable
final class WellnessStore {
    static let shared = WellnessStore()

    var settings: WellnessSettings { didSet { save() } }
    /// Seconds of activity at the Mac since the last glass / stretch / eye rest (or reminder).
    private(set) var sinceWater: TimeInterval = 0
    private(set) var sinceStretch: TimeInterval = 0
    private(set) var sinceEyes: TimeInterval = 0
    private(set) var isActive = false
    @ObservationIgnored private var lastTick: Date?
    private var idleBreakCounted = false

    private init() {
        if let data = UserDefaults.standard.data(forKey: "wellness"),
           let s = try? JSONDecoder().decode(WellnessSettings.self, from: data) {
            settings = s
        } else {
            settings = WellnessSettings()
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(settings) { UserDefaults.standard.set(data, forKey: "wellness") }
    }

    func start() {
        pruneLogs()
    }

    private var dayKey: String { LiveTracker.dayFormatter.string(from: Date()) }

    /// Time to count since the last look. A long gap means the Mac slept, and sleep isn't time at the screen.
    nonisolated static func elapsed(from last: Date?, to now: Date) -> TimeInterval {
        guard let last else { return 1 }
        let d = now.timeIntervalSince(last)
        return d >= 0 && d <= 15 ? d : 1
    }

    func tick() {
        let now = Date()
        let passed = Self.elapsed(from: lastTick, to: now)
        lastTick = now
        guard let anyInput = CGEventType(rawValue: ~0) else { return }
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
        let live = UsageStore.shared.live
        isActive = !live.isPaused && idle < 90
        if idle >= 300 {
            // Five quiet minutes away from the keyboard counts as a natural break. Sitting through a call doesn't.
            if !idleBreakCounted, !CallWatch.shared.isOnCall { sinceStretch = 0; sinceEyes = 0; idleBreakCounted = true }
            return
        }
        idleBreakCounted = false
        guard isActive else { return }
        sinceWater += passed; sinceStretch += passed; sinceEyes += passed

        var due: [NudgeKind] = []
        if settings.stretchEnabled, nextIn(.stretch) == 0 { due.append(.stretch) }
        if settings.waterEnabled, nextIn(.water) == 0 { due.append(.water) }
        if settings.eyesEnabled, nextIn(.eyes) == 0 { due.append(.eyes) }
        guard !due.isEmpty else { return }
        // On a call they simply stay due, so the text is right when they do arrive.
        if CallWatch.shared.isQuiet { waitedForCall = true; return }
        if waitedForCall {
            // Several may have come due by now. Start with one and space the rest out.
            waitedForCall = false
            for (i, kind) in due.dropFirst().enumerated() { snooze(kind, minutes: 5 * (i + 1)) }
            due = [due[0]]
        }
        for kind in due {
            switch kind {
            case .water: sinceWater = 0; nudgeWater()
            case .eyes: sinceEyes = 0; nudgeEyes()
            default:
                sinceStretch = 0
                // Focus has its own break reminder; one of the two is enough.
                if Date().timeIntervalSince(ToolsStore.shared.lastBreakNudge ?? .distantPast) > 600 { nudgeStretch() }
            }
        }
    }

    private var waitedForCall = false

    // MARK: Water

    /// Sample data has its own glasses, so trying it out or taking a picture leaves yours alone.
    private var demoGlasses = 5
    private var demoRests = 3
    private var demoMoves = ["Desk reset"]
    private var demo: Bool { UsageStore.shared.demo }
    var glassesToday: Int { demo ? demoGlasses : settings.waterLog[dayKey]?.count ?? 0 }
    var waterProgress: Double { Double(glassesToday) / Double(max(settings.waterGoal, 1)) }

    func glasses(on day: Date) -> Int {
        guard !demo else { return Calendar.current.isDateInToday(day) ? demoGlasses : 5 + Calendar.current.component(.day, from: day) * 7 % 4 }
        return settings.waterLog[LiveTracker.dayFormatter.string(from: day)]?.count ?? 0
    }

    func logGlass() {
        if demo { demoGlasses += 1 } else { settings.waterLog[dayKey, default: []].append(Date()) }
        sinceWater = 0
        if glassesToday == settings.waterGoal {
            NudgeCenter.shared.post(Nudge(kind: .water, title: "Hydration goal reached",
                                          body: "\(glassesToday) glasses today, \(Fmt.liters(glassesToday * settings.glassML)). Nicely done.",
                                          actions: []), systemID: "water-goal-\(dayKey)", answering: true)
        }
    }

    func undoGlass() {
        if demo { demoGlasses = max(0, demoGlasses - 1); return }
        guard var log = settings.waterLog[dayKey], !log.isEmpty else { return }
        log.removeLast()
        settings.waterLog[dayKey] = log
    }

    private func nudgeWater() {
        let left = max(0, settings.waterGoal - glassesToday)
        let body = left > 0
            ? "\(glassesToday) of \(settings.waterGoal) glasses so far. A few sips now keeps your focus up."
            : "Goal met, but an hour at the screen still deserves a sip."
        NudgeCenter.shared.post(Nudge(kind: .water, title: "Time for some water", body: body,
                                      actions: [.init(id: "water.log", title: "I drank a glass", primary: true),
                                                .init(id: "snooze.15", title: "In 15 min")],
                                      detail: "\(glassesToday)/\(settings.waterGoal)"),
                                systemID: "water-\(Int(Date().timeIntervalSince1970))")
    }

    // MARK: Movement

    var movesToday: [String] { demo ? demoMoves : settings.moveLog[dayKey] ?? [] }
    var eyeRestsToday: Int { demo ? demoRests : settings.eyeLog[dayKey] ?? 0 }

    /// Picks a routine that fits what you've been doing, with the reason in plain words.
    func suggestion() -> (Routine, String) {
        let mins = Int(sinceStretch / 60)
        let store = UsageStore.shared
        // The app you're working in: the frontmost one, or today's top app when Daybench itself is in front.
        let front = demo ? nil : store.live.current?.bundle
        let current = (front.map { AppCatalog.ignored($0) } == false ? front : nil) ?? store.today.apps.first?.bundleID
        let cat = current.map { AppCatalog.shared.category(for: $0) }
        let name = current.map { AppCatalog.shared.name(for: $0) }
        let done = Set(movesToday)
        func pick(_ id: String, _ why: String) -> (Routine, String) {
            (StretchLibrary.routine(id)!, why)
        }
        if mins >= 80 { return pick("stand-up", "\(mins) min without a real break. Get up and move your legs.") }
        if let cat, let name, (cat == .develop || cat == .work || cat == .ai), !done.contains("Typing hands") {
            return pick("typing-hands", "You've been typing in \(name). Give your wrists a minute.")
        }
        if let cat, cat == .browse || cat == .play || cat == .social {
            return pick("eye-rest", "Lots of reading and watching. Rest your eyes.")
        }
        if !done.contains("Neck & shoulders"), mins >= 30 { return pick("neck-shoulders", "\(mins) min of screen posture. Loosen your neck and shoulders.") }
        return pick("desk-reset", "A two-minute reset for everything that sitting tightens.")
    }

    private func nudgeStretch() {
        let (routine, why) = suggestion()
        NudgeCenter.shared.post(Nudge(kind: .stretch, title: "Stretch: \(routine.name)", body: why,
                                      actions: [.init(id: "stretch.start:\(routine.id)", title: "Start · \(Fmt.duration(TimeInterval(routine.seconds)))", primary: true),
                                                .init(id: "snooze.10", title: "In 10 min")],
                                      detail: routine.stretches.first?.symbol),
                                systemID: "stretch-\(Int(Date().timeIntervalSince1970))")
    }

    private func nudgeEyes() {
        NudgeCenter.shared.post(Nudge(kind: .eyes, title: "Give your eyes 20 seconds",
                                      body: "Look at something about 6 m (20 ft) away and blink slowly.",
                                      actions: [.init(id: "eyes.start", title: "Start 20s", primary: true),
                                                .init(id: "eyes.done", title: "Done")]),
                                systemID: "eyes-\(Int(Date().timeIntervalSince1970))")
    }

    func startRoutine(_ r: Routine) { CoachController.shared.show(r) }
    func startStretch(_ s: Stretch) {
        CoachController.shared.show(Routine(id: "single-\(s.id)", name: s.name, blurb: s.area.title, symbol: s.symbol, stretchIDs: [s.id]))
    }

    func completed(_ r: Routine) {
        if r.stretches.allSatisfy({ $0.area == .eyes }) {
            eyesDone()
        } else {
            if demo { demoMoves.append(r.name) } else { settings.moveLog[dayKey, default: []].append(r.name) }
            sinceStretch = 0
        }
    }

    func eyesDone() {
        if demo { demoRests += 1 } else { settings.eyeLog[dayKey, default: 0] += 1 }
        sinceEyes = 0
    }

    func snooze(_ kind: NudgeKind, minutes: Int) {
        let s = TimeInterval(minutes * 60)
        switch kind {
        case .water: sinceWater = max(0, TimeInterval(settings.waterInterval * 60) - s)
        case .stretch: sinceStretch = max(0, TimeInterval(settings.stretchInterval * 60) - s)
        case .eyes: sinceEyes = max(0, TimeInterval(settings.eyesInterval * 60) - s)
        default: break
        }
    }

    func nextIn(_ kind: NudgeKind) -> TimeInterval {
        switch kind {
        case .water: max(0, TimeInterval(settings.waterInterval * 60) - sinceWater)
        case .stretch: max(0, TimeInterval(settings.stretchInterval * 60) - sinceStretch)
        case .eyes: max(0, TimeInterval(settings.eyesInterval * 60) - sinceEyes)
        default: 0
        }
    }

    private func pruneLogs() {
        let cutoff = LiveTracker.dayFormatter.string(from: Date().addingTimeInterval(-60 * 86400))
        settings.waterLog = settings.waterLog.filter { $0.key >= cutoff }
        settings.moveLog = settings.moveLog.filter { $0.key >= cutoff }
        settings.eyeLog = settings.eyeLog.filter { $0.key >= cutoff }
    }
}

extension Fmt {
    static func liters(_ ml: Int) -> String {
        ml >= 1000 ? String(format: "%.1f L", Double(ml) / 1000) : "\(ml) ml"
    }
}
