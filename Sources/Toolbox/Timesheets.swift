import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Model

/// Builds a timesheet from what already happens on this Mac: the times your AI tools worked in each project folder,
/// the commits you made there and, if you want, your meetings. Activity less than 20 minutes apart counts as one stretch of work.
struct TimesheetRow: Identifiable, Hashable {
    var project: String
    var path: String?
    var seconds: TimeInterval
    var days: Int
    var tokens: Int
    var commits: [Commit]
    var perDay: [Date: Day]
    var id: String { project }

    struct Commit: Hashable { var date: Date; var subject: String }
    struct Day: Hashable { var seconds: TimeInterval = 0; var tokens = 0; var commits: [Commit] = []; var meetings: [Meeting] = [] }
    var meetingCount: Int { perDay.values.reduce(0) { $0 + $1.meetings.count } }
}

enum TimesheetRange: String, CaseIterable, Identifiable {
    case thisWeek, lastWeek, thisMonth, lastMonth
    var id: String { rawValue }

    var title: String {
        switch self {
        case .thisWeek: "This week"
        case .lastWeek: "Last week"
        case .thisMonth: "This month"
        case .lastMonth: "Last month"
        }
    }

    var interval: DateInterval {
        let cal = Calendar.current
        let now = Date()
        switch self {
        case .thisWeek: return cal.dateInterval(of: .weekOfYear, for: now)!
        case .lastWeek: return cal.dateInterval(of: .weekOfYear, for: cal.date(byAdding: .weekOfYear, value: -1, to: now)!)!
        case .thisMonth: return cal.dateInterval(of: .month, for: now)!
        case .lastMonth: return cal.dateInterval(of: .month, for: cal.date(byAdding: .month, value: -1, to: now)!)!
        }
    }
}

@MainActor @Observable
final class TimesheetModel {
    var range: TimesheetRange = .thisWeek { didSet { Task { await load() } } }
    private(set) var rows: [TimesheetRow] = []
    private(set) var loading = false
    private(set) var gitAvailable = true

    /// Meetings with the same title, that have no project or were left out.
    struct MeetingGroup: Identifiable, Hashable { var title: String; var count: Int; var seconds: TimeInterval; var id: String { MeetingRules.key(title) } }
    private(set) var loose: [MeetingGroup] = []
    private(set) var ignored: [MeetingGroup] = []
    /// Projects to choose from: everything your AI tools worked on lately.
    private(set) var choices: [String] = []
    private var latest = 0
    var hiddenProjects: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "timesheet.hidden") ?? []) {
        didSet { UserDefaults.standard.set(Array(hiddenProjects), forKey: "timesheet.hidden") }
    }

    nonisolated static let gap: TimeInterval = 20 * 60
    nonisolated static let pad: TimeInterval = 5 * 60

    var visible: [TimesheetRow] { rows.filter { !hiddenProjects.contains($0.project) } }
    var totalSeconds: TimeInterval { visible.reduce(0) { $0 + $1.seconds } }

    /// Starts before the AI history Daybench keeps, so AI time there is missing.
    var beyondHistory: Bool {
        range.interval.start < Calendar.current.startOfDay(for: Date().addingTimeInterval(-Double(TokenScanner.windowDays) * 86_400))
    }

    func load() async {
        loading = true
        latest += 1
        let mine = latest
        let iv = range.interval
        let records = TokenStore.shared.records.filter { $0.t >= iv.start.timeIntervalSince1970 && $0.t < iv.end.timeIntervalSince1970 && $0.project != nil }
        let demo = UsageStore.shared.demo
        let known = Set(TokenStore.shared.records.compactMap(\.project))
        var meetings: [String: [Meeting]] = [:], none: [Meeting] = [], out: [Meeting] = []
        for m in await MeetingStore.shared.meetings(in: iv) {
            switch MeetingStore.shared.project(for: m.title, among: known) {
            case nil: none.append(m)
            case MeetingStore.ignored?: out.append(m)
            case let p?: meetings[p, default: []].append(m)
            }
        }
        let byProject = meetings
        let names = Set(records.compactMap(\.project)).union(byProject.keys)
        let result = await Task.detached(priority: .userInitiated) { () -> ([TimesheetRow], Bool) in
            let paths = demo ? [:] : ProjectPaths.resolve(names)
            let git = demo || GitLog.available
            var commitsBy: [String: [TimesheetRow.Commit]] = [:]
            if demo {
                // Sample mode: a made-up commit every so often, alongside the made-up AI sessions.
                let subjects = ["Add sign-in flow", "Fix flaky upload test", "Speed up first load", "Refactor settings screen", "Update onboarding copy", "Handle empty search results"]
                for name in names {
                    let times = records.filter { $0.project == name }.map(\.t).sorted()
                    commitsBy[name] = stride(from: 20, to: times.count, by: 45).enumerated().map { i, k in
                        .init(date: Date(timeIntervalSince1970: times[k]), subject: subjects[(i + name.count) % subjects.count])
                    }
                }
            } else if git {
                for (name, path) in paths { commitsBy[name] = GitLog.commits(in: path, during: iv) }
            }
            var rows: [TimesheetRow] = []
            for name in names {
                let times = records.filter { $0.project == name }.map(\.t)
                let commits = commitsBy[name] ?? []
                rows.append(Self.build(name: name, path: paths[name], times: times, tokens: records.filter { $0.project == name }, commits: commits, meetings: byProject[name] ?? []))
            }
            rows.sort { $0.seconds > $1.seconds }
            return (rows, git)
        }.value
        // A newer request (the range or a meeting's project changed meanwhile) owns the screen; drop this one.
        guard mine == latest else { return }
        loose = Self.groups(none)
        ignored = Self.groups(out)
        choices = known.union(byProject.keys).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        rows = result.0
        gitAvailable = result.1
        loading = false
    }

    private static func groups(_ m: [Meeting]) -> [MeetingGroup] {
        Dictionary(grouping: m) { MeetingRules.key($0.title) }.values
            .map { MeetingGroup(title: $0[0].title, count: $0.count, seconds: $0.reduce(0) { $0 + $1.seconds }) }
            .sorted { ($1.seconds, $0.title) < ($0.seconds, $1.title) }
    }

    nonisolated static func build(name: String, path: String?, times: [Double], tokens: [TokenRecord], commits: [TimesheetRow.Commit], meetings: [Meeting] = []) -> TimesheetRow {
        let cal = Calendar.current
        let points = (times + commits.map { $0.date.timeIntervalSince1970 }).sorted()
        var perDay: [Date: TimesheetRow.Day] = [:]
        // Merge activity into stretches of work; each stretch gets a little time before its first event.
        var spans = meetings.map { Stretches.Span(start: $0.start.timeIntervalSince1970, end: $0.end.timeIntervalSince1970, anchor: $0.start.timeIntervalSince1970) }
        var i = 0
        while i < points.count {
            var end = points[i]
            let start = points[i]
            var j = i + 1
            while j < points.count, points[j] - end <= gap { end = points[j]; j += 1 }
            spans.append(.init(start: start - pad, end: end, anchor: start))
            i = j
        }
        // Coding during a meeting for the same project counts once.
        for s in Stretches.merged(spans) { perDay[cal.startOfDay(for: Date(timeIntervalSince1970: s.anchor)), default: .init()].seconds += s.end - s.start }
        for m in meetings.sorted(by: { $0.start < $1.start }) { perDay[cal.startOfDay(for: m.start), default: .init()].meetings.append(m) }
        for r in tokens { perDay[cal.startOfDay(for: Date(timeIntervalSince1970: r.t)), default: .init()].tokens += r.total }
        for c in commits { perDay[cal.startOfDay(for: c.date), default: .init()].commits.append(c) }
        return TimesheetRow(project: name, path: path,
                            seconds: perDay.values.reduce(0) { $0 + $1.seconds },
                            days: perDay.values.filter { $0.seconds > 0 }.count,
                            tokens: tokens.reduce(0) { $0 + $1.total },
                            commits: commits.sorted { $0.date < $1.date },
                            perDay: perDay)
    }

    /// Quoted, and never a formula: a meeting title can come from someone else, and spreadsheets run cells that start with = + - or @.
    nonisolated static func cell(_ s: String) -> String {
        let safe = s.first.map { "=+-@\t\r".contains($0) } == true ? "'" + s : s
        return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    /// One line per project per day: ready for a spreadsheet or an invoice.
    func csv() -> String {
        let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"
        let esc = Self.cell
        var lines = ["Date,Project,Hours,AI tokens,Commits,Commit messages,Meetings,Meeting titles"]
        for row in visible.sorted(by: { $0.project < $1.project }) {
            for (day, d) in row.perDay.sorted(by: { $0.key < $1.key }) where d.seconds > 0 || !d.commits.isEmpty {
                lines.append([df.string(from: day), esc(row.project), String(format: "%.2f", d.seconds / 3600),
                              String(d.tokens), String(d.commits.count), esc(d.commits.map(\.subject).joined(separator: "; ")),
                              String(d.meetings.count), esc(d.meetings.map(\.title).joined(separator: "; "))].joined(separator: ","))
            }
        }
        lines.append(",Total,\(String(format: "%.2f", totalSeconds / 3600)),\(visible.reduce(0) { $0 + $1.tokens }),\(visible.reduce(0) { $0 + $1.commits.count }),,\(visible.reduce(0) { $0 + $1.meetingCount }),")
        return lines.joined(separator: "\n") + "\n"
    }

    func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"
        panel.nameFieldStringValue = "Timesheet \(df.string(from: range.interval.start)).csv"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try csv().write(to: url, atomically: true, encoding: .utf8)
            Toast.shared.show("Timesheet saved")
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            Toast.shared.show("Couldn't save the timesheet")
        }
    }
}

// MARK: - Finding project folders and commits

enum ProjectPaths {
    /// Maps a project folder name to its full path, using the paths AI tools recorded and common code folders.
    static func resolve(_ names: Set<String>) -> [String: String] {
        var out: [String: String] = [:]
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        // Claude Code keeps one folder per project; its logs carry the working directory.
        let claude = home.appendingPathComponent(".claude/projects")
        for dir in (try? fm.contentsOfDirectory(at: claude, includingPropertiesForKeys: nil)) ?? [] {
            guard let file = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil))?.first(where: { $0.pathExtension == "jsonl" }),
                  let h = try? FileHandle(forReadingFrom: file) else { continue }
            let head = String(decoding: h.readData(ofLength: 64 * 1024), as: UTF8.self)
            try? h.close()
            guard let r = head.range(of: "\"cwd\":\"") else { continue }
            let rest = head[r.upperBound...]
            guard let end = rest.firstIndex(of: "\"") else { continue }
            let cwd = String(rest[..<end])
            let name = (cwd as NSString).lastPathComponent
            if names.contains(name), out[name] == nil, fm.fileExists(atPath: cwd) { out[name] = cwd }
        }
        // Then look in the usual places for anything still missing.
        let roots = ["Desktop/workspace", "Developer", "Projects", "projects", "Code", "code", "src", "repos", "workspace", "Documents", "Desktop", "GitHub", ""]
        for name in names where out[name] == nil {
            for root in roots {
                let p = home.appendingPathComponent(root).appendingPathComponent(name).path
                if fm.fileExists(atPath: p) { out[name] = p; break }
            }
        }
        return out
    }
}

enum GitLog {
    /// Only when developer tools are installed, so macOS never pops an install prompt.
    static var available: Bool {
        let fm = FileManager.default
        return fm.fileExists(atPath: "/Library/Developer/CommandLineTools/usr/bin/git") || fm.fileExists(atPath: "/Applications/Xcode.app/Contents/Developer/usr/bin/git")
    }

    static func commits(in path: String, during iv: DateInterval) -> [TimesheetRow.Commit] {
        guard FileManager.default.fileExists(atPath: path + "/.git") else { return [] }
        let email = run(["-C", path, "config", "user.email"]).trimmingCharacters(in: .whitespacesAndNewlines)
        var args = ["-C", path, "log", "--all", "--no-merges", "--since=@\(Int(iv.start.timeIntervalSince1970))",
                    "--until=@\(Int(iv.end.timeIntervalSince1970))", "--pretty=format:%at%x09%s"]
        if !email.isEmpty { args.append("--author=\(email)") }
        return run(args).split(separator: "\n").compactMap { line in
            let parts = line.split(separator: "\t", maxSplits: 1)
            guard parts.count == 2, let t = Double(parts[0]) else { return nil }
            return .init(date: Date(timeIntervalSince1970: t), subject: String(parts[1]))
        }
    }

    private static func run(_ args: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
}

// MARK: - View

struct TimesheetView: View {
    @Environment(\.narrowLayout) private var narrow
    @State private var model = TimesheetModel()
    @State private var meetings = MeetingStore.shared
    @State private var expanded: String?
    @State private var rate: Double = UserDefaults.standard.double(forKey: "timesheet.rate")

    @ViewBuilder private var choices: some View {
        Picker("", selection: $model.range) {
            ForEach(TimesheetRange.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented).tint(Theme.current.accentFill).labelsHidden().fixedSize()
        HStack(spacing: 6) {
            Text("Hourly rate").font(.system(size: 12)).foregroundStyle(Ink.o(0.6))
            TextField("0", value: $rate, format: .number).textFieldStyle(.roundedBorder).frame(width: 70)
                .onChange(of: rate) { UserDefaults.standard.set(rate, forKey: "timesheet.rate") }
        }
    }

    private var export: some View {
        Button { model.export() } label: { Label("Export CSV", systemImage: "square.and.arrow.up") }
            .accentButton(compact: true)
            .disabled(model.visible.isEmpty)
    }

    var body: some View {
        let t = Theme.current
        VStack(alignment: .leading, spacing: 16) {
            if narrow {
                FlowRow(spacing: 10) { choices; export }
            } else {
                HStack(spacing: 14) { choices; Spacer(minLength: 12); export }
            }

            FlowRow(spacing: 24) {
                BigStat(value: Fmt.duration(model.totalSeconds), caption: "Active time")
                BigStat(value: "\(model.visible.count)", caption: "Projects")
                BigStat(value: Fmt.tokens(model.visible.reduce(0) { $0 + $1.tokens }), caption: "AI tokens")
                BigStat(value: "\(model.visible.reduce(0) { $0 + $1.commits.count })", caption: "Commits")
                if meetings.active { BigStat(value: "\(model.visible.reduce(0) { $0 + $1.meetingCount })", caption: "Meetings") }
                if rate > 0 {
                    BigStat(value: (model.totalSeconds / 3600 * rate).formatted(.number.precision(.fractionLength(0))), caption: "To invoice", tint: Category.connect.color)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard()

            if model.beyondHistory {
                Label("Daybench keeps \(TokenScanner.windowDays) days of AI history, so AI time before then is missing from this range. Commits are complete.",
                      systemImage: "exclamationmark.triangle")
                    .font(.system(size: 11.5)).foregroundStyle(Category.social.color)
            }
            if model.loading && model.rows.isEmpty {
                ProgressView().frame(maxWidth: .infinity).padding(40)
            } else if model.rows.isEmpty {
                Text("No project activity in this period. Daybench builds timesheets from your AI coding tools' logs and your git commits.")
                    .font(.system(size: 13)).foregroundStyle(Ink.o(0.55)).frame(maxWidth: .infinity).padding(40)
            }

            MeetingsCard(model: model)

            VStack(alignment: .leading, spacing: 8) {
                ForEach(model.rows) { row in projectRow(row, t) }
                Text("Active time joins your AI tools' requests and your commits into stretches of work (anything under 20 minutes apart counts as one stretch). \(meetings.active ? "Meetings count from start to end, and once when you also worked on the same project." : "It covers coding with AI and committing, not meetings.") Reading and thinking aren't counted.\(model.gitAvailable ? "" : " Install the Xcode command line tools to include git commits.")")
                    .font(.system(size: 11)).foregroundStyle(Ink.o(0.45)).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4).padding(.top, 4)
                if meetings.active, !UsageStore.shared.demo {
                    Button("Stop counting meetings") { meetings.on = false }
                        .buttonStyle(.plain).font(.system(size: 11, weight: .medium)).foregroundStyle(t.accent)
                        .padding(.horizontal, 4)
                }
            }
            .glassCard(padding: 14)
        }
        .task { await model.load() }
        .onChange(of: meetings.on) { Task { await model.load() } }
        .onChange(of: TokenStore.shared.lastScan) { Task { await model.load() } }
    }

    private func projectRow(_ row: TimesheetRow, _ t: Theme) -> some View {
        let hidden = model.hiddenProjects.contains(row.project)
        let open = expanded == row.project
        let maxSecs = max(model.rows.first?.seconds ?? 1, 1)
        let toggle = Toggle("", isOn: Binding(get: { !hidden }, set: { on in
            if on { model.hiddenProjects.remove(row.project) } else { model.hiddenProjects.insert(row.project) }
        }))
        .toggleStyle(.checkbox).labelsHidden().help("Include in totals and export")

        return VStack(alignment: .leading, spacing: 10) {
            if narrow {
                HStack(spacing: 12) {
                    Button { withAnimation(.smooth) { expanded = open ? nil : row.project } } label: {
                        Image(systemName: "chevron.right").rotationEffect(.degrees(open ? 90 : 0)).foregroundStyle(Ink.o(0.5))
                    }
                    .buttonStyle(.plain)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(row.project).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                        GeometryReader { g in
                            Capsule().fill(ToolID.timesheets.tint.gradient).frame(width: max(4, g.size.width * row.seconds / maxSecs))
                        }
                        .frame(height: 5)
                    }
                    Spacer(minLength: 8)
                    toggle
                }
                FlowRow(spacing: 14) {
                    stat(Fmt.duration(row.seconds), "time", align: .leading)
                    stat("\(row.days)", row.days == 1 ? "day" : "days", align: .leading)
                    stat(Fmt.tokens(row.tokens), "tokens", align: .leading)
                    stat("\(row.commits.count)", "commits", align: .leading)
                    if meetings.active { stat("\(row.meetingCount)", row.meetingCount == 1 ? "meeting" : "meetings", align: .leading) }
                    if rate > 0 { stat((row.seconds / 3600 * rate).formatted(.number.precision(.fractionLength(0))), "amount", align: .leading) }
                }
                .padding(.leading, 22)
            } else {
                HStack(spacing: 14) {
                    Button { withAnimation(.smooth) { expanded = open ? nil : row.project } } label: {
                        Image(systemName: "chevron.right").rotationEffect(.degrees(open ? 90 : 0)).foregroundStyle(Ink.o(0.5))
                    }
                    .buttonStyle(.plain)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(row.project).font(.system(size: 13.5, weight: .semibold))
                        GeometryReader { g in
                            Capsule().fill(ToolID.timesheets.tint.gradient).frame(width: max(4, g.size.width * row.seconds / maxSecs))
                        }
                        .frame(height: 5)
                    }
                    .frame(maxWidth: 360, alignment: .leading)
                    Spacer()
                    stat(Fmt.duration(row.seconds), "time")
                    stat("\(row.days)", row.days == 1 ? "day" : "days")
                    stat(Fmt.tokens(row.tokens), "tokens")
                    stat("\(row.commits.count)", "commits")
                    if meetings.active { stat("\(row.meetingCount)", row.meetingCount == 1 ? "meeting" : "meetings") }
                    if rate > 0 { stat((row.seconds / 3600 * rate).formatted(.number.precision(.fractionLength(0))), "amount") }
                    toggle
                }
            }
            if open {
                VStack(alignment: .leading, spacing: 6) {
                    if let p = row.path {
                        Text(p).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(Ink.o(0.4)).lineLimit(1).truncationMode(.middle)
                    }
                    ForEach(row.perDay.sorted(by: { $0.key > $1.key }), id: \.key) { day, d in
                        HStack(alignment: .top, spacing: 12) {
                            Text(day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                                .font(.system(size: 11.5, weight: .medium)).frame(width: 90, alignment: .leading)
                            Text(Fmt.duration(d.seconds)).font(.system(size: 11.5)).monospacedDigit().frame(width: 64, alignment: .leading)
                            Text(d.commits.isEmpty ? "—" : d.commits.map(\.subject).joined(separator: " · "))
                                .font(.system(size: 11)).foregroundStyle(Ink.o(0.55)).lineLimit(2)
                        }
                        ForEach(d.meetings, id: \.self) { m in
                            HStack(spacing: 8) {
                                Image(systemName: "person.2.fill").font(.system(size: 9)).foregroundStyle(ToolID.timesheets.tint)
                                Text("\(m.title.isEmpty ? "Untitled meeting" : m.title) · \(Fmt.duration(m.seconds))").font(.system(size: 11)).foregroundStyle(Ink.o(0.7)).lineLimit(1)
                                MeetingMenu(title: m.title, model: model, label: "Change")
                            }
                            .padding(.leading, narrow ? 16 : 102)
                        }
                    }
                }
                .padding(.leading, narrow ? 14 : 30)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Ink.o(0.04)))
        .opacity(hidden ? 0.45 : 1)
    }

    private func stat(_ v: String, _ c: String, align: HorizontalAlignment = .trailing) -> some View {
        VStack(alignment: align, spacing: 1) {
            Text(v).font(.system(size: 13, weight: .semibold)).monospacedDigit()
            Text(c).font(.system(size: 10)).foregroundStyle(Ink.o(0.45))
        }
        .frame(minWidth: align == .trailing ? 58 : 44, alignment: align == .trailing ? .trailing : .leading)
    }
}
