import AppKit
import CryptoKit
import EventKit
import SwiftUI

/// A calendar event that counts as work with other people.
struct Meeting: Hashable {
    var title: String
    var start: Date
    var end: Date
    var joinURL: URL? = nil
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
    /// Upcoming timed meetings over the next 24 hours, for World Clock, the menu bar and the command bar.
    private(set) var upcoming: [Meeting] = []
    @ObservationIgnored private var started = false
    @ObservationIgnored private var upcomingTimer: Timer?

    var allowed: Bool { status == .fullAccess }
    var active: Bool { UsageStore.shared.demo || (on && allowed) }
    var nextMeeting: Meeting? { MeetingRules.next(in: upcoming, now: Date()) }

    func start() {
        guard !started else { return }
        started = true
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                MeetingStore.shared.refresh()
                Task { await MeetingStore.shared.refreshUpcoming() }
            }
        }
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { _ = Task { await MeetingStore.shared.refreshUpcoming() } }
        }
        upcomingTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { _ in
            MainActor.assumeIsolated { _ = Task { await MeetingStore.shared.refreshUpcoming() } }
        }
        upcomingTimer?.tolerance = 30
        Task { await refreshUpcoming() }
    }

    func refresh() {
        let now = EKEventStore.authorizationStatus(for: .event)
        if now != status { status = now; events = EKEventStore() }
    }

    /// Shows macOS's question the first time. After a "no", only System Settings can change it.
    func turnOn(enableTimesheets: Bool = true) async {
        refresh()
        if status == .notDetermined { _ = try? await events.requestFullAccessToEvents(); refresh() }
        if allowed {
            if enableTimesheets { on = true }
            await refreshUpcoming()
        } else {
            Self.openSettings()
        }
    }

    func join(_ m: Meeting) {
        guard let url = m.joinURL else { return }
        if SoundPlayer.shared.isPlaying { SoundPlayer.shared.stop() }
        NSWorkspace.shared.open(url)
    }

    func refreshUpcoming() async {
        if UsageStore.shared.demo {
            let now = Date()
            upcoming = [
                Meeting(title: "Atlas web planning", start: now.addingTimeInterval(12 * 60), end: now.addingTimeInterval(42 * 60),
                        joinURL: URL(string: "https://meet.google.com/abc-defg-hij")),
                Meeting(title: "Design system review", start: now.addingTimeInterval(2.5 * 3600), end: now.addingTimeInterval(3.5 * 3600),
                        joinURL: URL(string: "https://us02web.zoom.us/j/123456789")),
            ]
            return
        }
        refresh()
        guard allowed else { upcoming = []; return }
        let store = events
        upcoming = await Task.detached(priority: .utility) {
            let now = Date()
            let from = now.addingTimeInterval(-15 * 60), to = now.addingTimeInterval(24 * 3600)
            let found = store.events(matching: store.predicateForEvents(withStart: from, end: to, calendars: nil))
            var list: [Meeting] = []
            for e in found {
                guard let start = e.startDate, let stop = e.endDate, stop > now else { continue }
                let me = e.attendees?.first(where: \.isCurrentUser)
                let mine = me != nil || e.organizer?.isCurrentUser == true
                let texts = [e.url?.absoluteString, e.location, e.notes]
                let joinURL = MeetingRules.callURL(in: texts)
                guard MeetingRules.counts(allDay: e.isAllDay, canceled: e.status == .canceled, declined: me?.participantStatus == .declined,
                                          mine: mine, others: e.hasAttendees, callLink: joinURL != nil, ownCalendar: e.calendar?.allowsContentModifications ?? false,
                                          seconds: stop.timeIntervalSince(start)) else { continue }
                let title = (e.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                list.append(Meeting(title: title, start: start, end: stop, joinURL: joinURL))
            }
            return MeetingRules.deduplicate(list).sorted { ($0.start, $0.title) < ($1.start, $1.title) }
        }.value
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
            let list: [Meeting] = found.compactMap { e -> Meeting? in
                guard let start = e.startDate, let stop = e.endDate, start >= iv.start, stop <= end else { return nil }
                let me = e.attendees?.first(where: \.isCurrentUser)
                let mine = me != nil || e.organizer?.isCurrentUser == true
                let texts = [e.url?.absoluteString, e.location, e.notes]
                let joinURL = MeetingRules.callURL(in: texts)
                guard MeetingRules.counts(allDay: e.isAllDay, canceled: e.status == .canceled, declined: me?.participantStatus == .declined,
                                          mine: mine, others: e.hasAttendees, callLink: joinURL != nil, ownCalendar: e.calendar?.allowsContentModifications ?? false,
                                          seconds: stop.timeIntervalSince(start)) else { return nil }
                return Meeting(title: (e.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines), start: start, end: stop, joinURL: joinURL)
            }
            return MeetingRules.deduplicate(list)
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

    /// Deduplicates the same meeting appearing in two calendars, keeping the copy that carries a call link.
    static func deduplicate(_ meetings: [Meeting]) -> [Meeting] {
        var indexByKey: [String: Int] = [:]
        var out: [Meeting] = []
        for m in meetings {
            let key = "\(m.title)|\(Int(m.start.timeIntervalSince1970))|\(Int(m.end.timeIntervalSince1970))"
            if let idx = indexByKey[key] {
                if out[idx].joinURL == nil, let url = m.joinURL { out[idx].joinURL = url }
            } else {
                indexByKey[key] = out.count
                out.append(m)
            }
        }
        return out
    }

    static func hasCallLink(_ s: String) -> Bool {
        callURL(in: [s]) != nil
    }

    /// Validates that a URL's scheme and host genuinely belong to a supported video-call provider (never matching paths).
    static func isCallURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = url.host?.lowercased(), !host.isEmpty else { return false }
        let path = url.path.lowercased()
        func matchesDomain(_ domain: String) -> Bool { host == domain || host.hasSuffix("." + domain) }
        if matchesDomain("zoom.us") { return path.hasPrefix("/j/") || path.hasPrefix("/wc/join/") || path.hasPrefix("/my/") }
        if host == "meet.google.com" { return path.count > 1 }
        if host == "teams.microsoft.com" || host == "teams.live.com" { return path.count > 1 }
        if matchesDomain("webex.com") { return path.count > 1 }
        if matchesDomain("whereby.com") { return path.count > 1 }
        if host == "facetime.apple.com" { return path.hasPrefix("/join") }
        return false
    }

    private static let urlRegex = try? NSRegularExpression(pattern: #"https?://[^\s<>()\[\]"']+"#, options: [.caseInsensitive])

    /// Pulls the first genuine video-call URL out of event URL, location or notes.
    static func callURL(in texts: [String?]) -> URL? {
        let trim = CharacterSet(charactersIn: ".,;:!?)>\"'")
        for raw in texts.compactMap({ $0 }) {
            let ns = raw as NSString
            let matches = urlRegex?.matches(in: raw, range: NSRange(location: 0, length: ns.length)) ?? []
            for m in matches {
                let cleaned = ns.substring(with: m.range).trimmingCharacters(in: trim)
                if let u = URL(string: cleaned), isCallURL(u) { return u }
            }
        }
        return nil
    }

    /// The meeting in progress (with >2 min left) or the next one starting within 12 hours.
    /// A long event without a call link never hides an upcoming call starting within 15 minutes.
    static func next(in meetings: [Meeting], now: Date) -> Meeting? {
        let sorted = meetings.sorted {
            if $0.start != $1.start { return $0.start < $1.start }
            return ($0.joinURL != nil ? 0 : 1) < ($1.joinURL != nil ? 0 : 1)
        }
        let inProgress = sorted.filter { $0.start <= now && $0.end > now.addingTimeInterval(120) }
        if let activeCall = inProgress.first(where: { $0.joinURL != nil }) { return activeCall }
        if let soonCall = sorted.first(where: { $0.joinURL != nil && $0.start > now && $0.start <= now.addingTimeInterval(15 * 60) }) {
            return soonCall
        }
        if let active = inProgress.first { return active }
        return sorted.first { $0.start > now && $0.start <= now.addingTimeInterval(12 * 3600) }
    }

    static func countdown(for m: Meeting, now: Date) -> String {
        if now >= m.start {
            return "Now · \(Fmt.duration(max(60, m.end.timeIntervalSince(now)))) left"
        }
        let until = m.start.timeIntervalSince(now)
        if until < 60 { return "Starting now" }
        if until < 3 * 3600 { return "In \(Fmt.duration(until))" }
        return "At \(m.start.formatted(date: .omitted, time: .shortened))"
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

/// Compact next-meeting row for the menu bar panel, with a one-click Join button.
struct MenuNextMeetingRow: View {
    @State private var store = MeetingStore.shared

    var body: some View {
        TimelineView(.everyMinute) { tl in
            if let m = MeetingRules.next(in: store.upcoming, now: tl.date) {
                let live = tl.date >= m.start
                HStack(spacing: 10) {
                    Image(systemName: m.joinURL != nil ? "video.fill" : "calendar")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(live ? Category.connect.color : ToolID.worldClock.tint)
                        .frame(width: 18)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(m.title.isEmpty ? "Untitled meeting" : m.title)
                            .font(.system(size: 12, weight: .semibold)).lineLimit(1)
                        Text(MeetingRules.countdown(for: m, now: tl.date))
                            .font(.system(size: 11)).monospacedDigit()
                            .foregroundStyle(live ? Category.connect.color : .secondary)
                    }
                    Spacer(minLength: 6)
                    if m.joinURL != nil {
                        Button("Join") { store.join(m) }
                            .accentButton(compact: true)
                            .help("Open the call link")
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 12).fill((live ? Category.connect.color : ToolID.worldClock.tint).opacity(0.1)))
            }
        }
    }
}

/// Upcoming meetings card shown beside World Clock.
struct UpcomingMeetingsCard: View {
    @State private var store = MeetingStore.shared

    var body: some View {
        TimelineView(.everyMinute) { tl in
            let list = store.upcoming.filter { $0.end > tl.date }
            ToolCard("Coming up", symbol: "calendar.badge.clock") {
                if !store.allowed && !UsageStore.shared.demo {
                    HStack(spacing: 12) {
                        Text("Connect Calendar to see today's meetings here with a Join button. Nothing leaves this Mac.")
                            .font(.system(size: 12)).foregroundStyle(Ink.o(0.6)).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Button(store.status == .notDetermined ? "Connect Calendar…" : "Open Settings") {
                            Task { await store.turnOn(enableTimesheets: false) }
                        }
                        .softButton(compact: true)
                    }
                } else if list.isEmpty {
                    Text("No meetings on your calendar for the rest of the day.")
                        .font(.system(size: 12.5)).foregroundStyle(Ink.o(0.55))
                } else {
                    VStack(spacing: 6) {
                        ForEach(list.prefix(6), id: \.self) { m in
                            let live = tl.date >= m.start
                            HStack(spacing: 12) {
                                Text(m.start.formatted(date: .omitted, time: .shortened))
                                    .font(.system(size: 12.5, weight: .semibold)).monospacedDigit()
                                    .foregroundStyle(live ? Category.connect.color : Ink.c)
                                    .frame(width: 68, alignment: .leading)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(m.title.isEmpty ? "Untitled meeting" : m.title)
                                        .font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.c).lineLimit(1)
                                    Text("\(MeetingRules.countdown(for: m, now: tl.date)) · \(Fmt.duration(m.seconds))")
                                        .font(.system(size: 11)).foregroundStyle(live ? Category.connect.color : Ink.o(0.5))
                                }
                                Spacer(minLength: 8)
                                if m.joinURL != nil {
                                    Button("Join") { store.join(m) }
                                        .accentButton(compact: true)
                                        .help("Open the call link")
                                }
                            }
                            .padding(.horizontal, 10).padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Ink.o(live ? 0.07 : 0.035)))
                        }
                    }
                }
            }
        }
        .task { await store.refreshUpcoming() }
    }
}
