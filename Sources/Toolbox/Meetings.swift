import AppKit
import CryptoKit
import EventKit
import SwiftUI

/// A calendar event that counts as work with other people.
struct Meeting: Hashable {
    var title: String
    var start: Date
    var end: Date
    var seconds: TimeInterval { max(0, end.timeIntervalSince(start)) }
}

/// Reads meetings from the calendars on this Mac for Timesheets. Off until the person turns it on.
@MainActor @Observable
final class MeetingStore {
    static let shared = MeetingStore()
    static let ignored = ""

    private(set) var status = EKEventStore.authorizationStatus(for: .event)
    var on = UserDefaults.standard.bool(forKey: "timesheet.meetings") {
        didSet { UserDefaults.standard.set(on, forKey: "timesheet.meetings") }
    }
    /// Which project a meeting belongs to, by a fingerprint of its title, so preferences hold no titles.
    private var chosen = UserDefaults.standard.dictionary(forKey: "timesheet.meetingProjects") as? [String: String] ?? [:]
    private var demoChosen: [String: String] = [:]
    /// Made on first use, so Daybench never touches the calendar for people who don't want this.
    @ObservationIgnored private lazy var events = EKEventStore()

    var allowed: Bool { status == .fullAccess }
    var active: Bool { UsageStore.shared.demo || (on && allowed) }

    func refresh() {
        let now = EKEventStore.authorizationStatus(for: .event)
        if now != status { status = now; events = EKEventStore() }
    }

    /// Shows macOS's question the first time. After a "no", only System Settings can change it.
    func turnOn() async {
        refresh()
        if status == .notDetermined { _ = try? await events.requestFullAccessToEvents(); refresh() }
        if allowed { on = true } else { Self.openSettings() }
    }

    static func openSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Calendars")!)
    }

    func project(for title: String, among names: Set<String>) -> String? {
        if let c = (UsageStore.shared.demo ? demoChosen : chosen)[MeetingRules.key(title)] { return c }
        return MeetingRules.match(title, names)
    }

    func assign(_ title: String, to project: String?) {
        let k = MeetingRules.key(title)
        if UsageStore.shared.demo { demoChosen[k] = project; return }
        chosen[k] = project
        UserDefaults.standard.set(chosen, forKey: "timesheet.meetingProjects")
    }

    func meetings(in iv: DateInterval) async -> [Meeting] {
        if !UsageStore.shared.demo { refresh() }   // access may have been taken away since
        guard active else { return [] }
        if UsageStore.shared.demo { return Self.samples(iv) }
        let store = events
        return await Task.detached(priority: .userInitiated) {
            // Only what's over, so next Friday's meeting isn't on today's invoice.
            let end = min(iv.end, Date())
            guard iv.start < end else { return [] }
            let found = store.events(matching: store.predicateForEvents(withStart: iv.start, end: end, calendars: nil))
            var seen: Set<Meeting> = []   // the same meeting can sit in two calendars
            return found.compactMap { e -> Meeting? in
                guard let start = e.startDate, let stop = e.endDate, start >= iv.start, stop <= end else { return nil }
                let me = e.attendees?.first(where: \.isCurrentUser)
                let mine = me != nil || e.organizer?.isCurrentUser == true
                let link = [e.url?.absoluteString, e.location, e.notes].compactMap { $0 }.contains(where: MeetingRules.hasCallLink)
                guard MeetingRules.counts(allDay: e.isAllDay, canceled: e.status == .canceled, declined: me?.participantStatus == .declined,
                                          mine: mine, others: e.hasAttendees, callLink: link, ownCalendar: e.calendar?.allowsContentModifications ?? false,
                                          seconds: stop.timeIntervalSince(start)) else { return nil }
                let m = Meeting(title: (e.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines), start: start, end: stop)
                return seen.insert(m).inserted ? m : nil
            }
        }.value
    }

    private static func samples(_ iv: DateInterval) -> [Meeting] {
        let cal = Calendar.current
        var out: [Meeting] = [], day = iv.start
        let plan: [Int: [(String, Int, Int, Int)]] = [
            2: [("Atlas web planning", 10, 0, 45), ("Team check-in", 14, 0, 30)],
            4: [("Design system review", 11, 30, 60)],
            5: [("Atlas web demo", 15, 0, 30), ("Team check-in", 14, 0, 30)],
        ]
        while day < min(iv.end, Date()) {
            for (title, h, m, len) in plan[cal.component(.weekday, from: day)] ?? [] {
                if let s = cal.date(bySettingHour: h, minute: m, second: 0, of: day), s.addingTimeInterval(Double(len) * 60) < Date() {
                    out.append(Meeting(title: title, start: s, end: s.addingTimeInterval(Double(len) * 60)))
                }
            }
            guard let next = cal.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return out
    }
}

enum MeetingRules {
    /// A meeting is a timed event with other people that you're part of, or one in your own calendar with a call link.
    static func counts(allDay: Bool, canceled: Bool, declined: Bool, mine: Bool, others: Bool, callLink: Bool, ownCalendar: Bool, seconds: TimeInterval) -> Bool {
        guard !allDay, !canceled, !declined, seconds > 0, seconds <= 8 * 3600 else { return false }
        return others ? mine : (callLink && ownCalendar)
    }

    static func hasCallLink(_ s: String) -> Bool {
        s.range(of: #"(zoom\.us/j/|meet\.google\.com/|teams\.(microsoft|live)\.com/|webex\.com/|whereby\.com/|facetime\.apple\.com/join)"#,
                options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func words(_ s: String) -> [String] {
        s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// The project whose full name appears in the title as whole words: "Atlas web planning" is atlas-web. The longest name wins.
    static func match(_ title: String, _ names: Set<String>) -> String? {
        let t = " " + words(title).joined(separator: " ") + " "
        return names.filter { n in
            let w = words(n).joined(separator: " ")
            return w.count >= 4 && t.contains(" \(w) ")
        }.max { ($0.count, $1) < ($1.count, $0) }
    }

    static func key(_ title: String) -> String {
        SHA256.hash(data: Data(words(title).joined(separator: " ").utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
    }
}

/// Stretches of time that overlap count once.
enum Stretches {
    struct Span { var start: Double; var end: Double; var anchor: Double }

    static func merged(_ spans: [Span]) -> [Span] {
        var out: [Span] = []
        for s in spans.sorted(by: { $0.start < $1.start }) {
            if let last = out.last, s.start <= last.end { out[out.count - 1].end = max(last.end, s.end) } else { out.append(s) }
        }
        return out
    }
}

// MARK: - Views

/// Offers calendar meetings until they're on, then lists the ones without a project.
struct MeetingsCard: View {
    var model: TimesheetModel
    @State private var store = MeetingStore.shared
    @State private var showIgnored = false

    var body: some View {
        Group {
            if !store.active { offer } else if !model.loose.isEmpty || !model.ignored.isEmpty { list }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            let was = store.active
            store.refresh()
            if was != store.active { Task { await model.load() } }
        }
    }

    private var offer: some View {
        HStack(spacing: 14) {
            Image(systemName: "calendar.badge.plus").font(.system(size: 20)).foregroundStyle(ToolID.timesheets.tint)
            VStack(alignment: .leading, spacing: 3) {
                Text("Count your meetings too").font(.system(size: 13.5, weight: .semibold))
                Text(store.status == .denied || store.status == .restricted || store.status == .writeOnly
                     ? "Daybench can't read your calendar yet. Turn on full access for Daybench in System Settings, then come back here."
                     : "Daybench reads the calendars on this Mac and adds meetings to the right project. Nothing leaves your Mac.")
                    .font(.system(size: 12)).foregroundStyle(Ink.o(0.6)).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            Button(store.status == .notDetermined || store.allowed ? "Add Meetings…" : "Open Settings") {
                Task { await store.turnOn(); await model.load() }
            }
            .softButton(compact: true)
        }
        .glassCard(padding: 16)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(model.loose.isEmpty ? "All meetings are sorted" : "Which project are these?").font(.system(size: 13.5, weight: .semibold))
                Spacer()
                if !model.ignored.isEmpty {
                    Button(showIgnored ? "Hide left out" : "\(model.ignored.count) left out") { showIgnored.toggle() }
                        .buttonStyle(.plain).font(.system(size: 11.5)).foregroundStyle(Ink.o(0.55))
                }
            }
            if !model.loose.isEmpty {
                Text("They aren't in any total until you choose. Daybench remembers your answer for the next one with the same title.")
                    .font(.system(size: 11.5)).foregroundStyle(Ink.o(0.5))
            }
            ForEach(model.loose) { row($0) }
            if showIgnored { ForEach(model.ignored) { row($0).opacity(0.55) } }
        }
        .glassCard(padding: 16)
    }

    private func row(_ g: TimesheetModel.MeetingGroup) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "person.2.fill").font(.system(size: 11)).foregroundStyle(ToolID.timesheets.tint)
            Text(g.title.isEmpty ? "Untitled meeting" : g.title).font(.system(size: 12.5)).lineLimit(1)
            Text(g.count == 1 ? Fmt.duration(g.seconds) : "\(g.count) times · \(Fmt.duration(g.seconds))")
                .font(.system(size: 11.5)).monospacedDigit().foregroundStyle(Ink.o(0.5))
            Spacer()
            MeetingMenu(title: g.title, model: model, label: "Choose project")
        }
        .padding(.vertical, 3)
    }
}

struct MeetingMenu: View {
    var title: String
    var model: TimesheetModel
    var label: String

    var body: some View {
        Menu(label) {
            ForEach(model.choices, id: \.self) { name in Button(name) { set(name) } }
            Divider()
            Button("Leave it out") { set(MeetingStore.ignored) }
            Button("Go by the title") { set(nil) }
        }
        .menuStyle(.borderlessButton).fixedSize().font(.system(size: 11.5))
        .accessibilityLabel("Project for \(title.isEmpty ? "untitled meeting" : title)")
    }

    private func set(_ project: String?) {
        MeetingStore.shared.assign(title, to: project)
        Task { await model.load() }
    }
}
