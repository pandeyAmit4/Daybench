import Foundation

/// A stretch of the day spent mostly on one kind of thing.
struct DayBlock: Identifiable, Hashable {
    var start: Date
    var end: Date
    var category: Category
    /// Time on screen in it, which can be less than its length.
    var seconds: TimeInterval
    /// Most used first, starting with the apps of the block's own category.
    var apps: [String]
    var id: Date { start }
    var length: TimeInterval { end.timeIntervalSince(start) }
}

/// Turns a day or week of numbers into the few things worth saying about it.
enum DayStory {

    /// An app's name in a block gets a second line when the block has room for it and no word would be cut in half.
    static func titleLines(_ name: String, width: CGFloat, height: CGFloat) -> Int {
        let words = name.split(separator: " ")
        guard height >= 42, words.count > 1 else { return 1 }
        return CGFloat(words.map(\.count).max() ?? 0) * 6.2 <= width ? 2 : 1
    }

    /// "Microsoft Teams" is "Teams" where the whole name doesn't fit.
    static func shortName(_ name: String) -> String {
        for maker in ["Microsoft ", "Google ", "Adobe "] where name.hasPrefix(maker) { return String(name.dropFirst(maker.count)) }
        return name
    }

    // MARK: Blocks

    /// Cuts the day into slots (quarter hours, or half hours for a week), gives each the category used most in it, and
    /// joins neighbors of the same kind. A single slot of something else inside a longer stretch doesn't break it.
    /// Without exact sessions it uses whole hours.
    static func blocks(_ day: DayStats, slot size: TimeInterval = 900, calendar cal: Calendar = .current) -> [DayBlock] {
        struct Slot { var apps: [String: TimeInterval] = [:]; var first: Date; var last: Date }
        let kind = Dictionary(day.apps.map { ($0.bundleID, $0.category) }, uniquingKeysWith: { a, _ in a })
        let step: TimeInterval = day.precise ? size : 3600
        var slots: [Int: Slot] = [:]
        if day.precise {
            for s in day.sessions {
                var at = s.start
                while at < s.end {
                    let i = Int(at.timeIntervalSince(day.day) / step)
                    let next = min(s.end, day.day.addingTimeInterval(Double(i + 1) * step))
                    var slot = slots[i] ?? Slot(first: at, last: next)
                    slot.apps[s.bundleID, default: 0] += next.timeIntervalSince(at)
                    slot.first = min(slot.first, at); slot.last = max(slot.last, next)
                    slots[i] = slot
                    guard next > at else { break }
                    at = next
                }
            }
        } else {
            for h in 0..<24 where day.hourTotal(h) > 0 {
                let start = cal.date(bySettingHour: h, minute: 0, second: 0, of: day.day) ?? day.day.addingTimeInterval(Double(h) * step)
                var slot = Slot(first: start, last: start.addingTimeInterval(step))
                for a in day.apps where a.hourly[h] > 0 { slot.apps[a.bundleID] = a.hourly[h] }
                slots[h] = slot
            }
        }
        guard let lo = slots.keys.min(), let hi = slots.keys.max() else { return [] }

        // A minute or two of use isn't a stretch of anything.
        let least = step * 0.13
        var kinds: [Category?] = (lo...hi).map { i in
            guard let slot = slots[i], slot.apps.values.reduce(0, +) >= least else { return nil }
            var sums: [Category: TimeInterval] = [:]
            for (id, v) in slot.apps { sums[kind[id] ?? .other, default: 0] += v }
            return sums.max { ($0.value, $1.key.rawValue) < ($1.value, $0.key.rawValue) }?.key
        }
        if kinds.count > 2 {
            for i in 1..<(kinds.count - 1) where kinds[i] != nil && kinds[i - 1] == kinds[i + 1] && kinds[i - 1] != nil { kinds[i] = kinds[i - 1] }
        }

        var out: [DayBlock] = []
        var i = 0
        while i < kinds.count {
            guard let cat = kinds[i] else { i += 1; continue }
            var j = i
            var apps: [String: TimeInterval] = [:]
            while j < kinds.count, kinds[j] == cat {
                for (id, v) in slots[lo + j]!.apps { apps[id, default: 0] += v }
                j += 1
            }
            let ranked = apps.sorted { a, b in
                let (ma, mb) = (kind[a.key] == cat, kind[b.key] == cat)
                return ma != mb ? ma : (a.value, b.key) > (b.value, a.key)
            }
            out.append(DayBlock(start: slots[lo + i]!.first, end: slots[lo + j - 1]!.last, category: cat,
                                seconds: apps.values.reduce(0, +), apps: ranked.prefix(3).map(\.key)))
            i = j
        }
        return out
    }

    /// The longest pause between two blocks. One that starts before 5 AM is the night, not a break.
    static func longestBreak(_ blocks: [DayBlock], calendar cal: Calendar = .current) -> (start: Date, length: TimeInterval)? {
        zip(blocks, blocks.dropFirst()).map { ($0.end, $1.start.timeIntervalSince($0.end)) }
            .filter { cal.component(.hour, from: $0.0) >= 5 }.max { $0.1 < $1.1 }
    }

    /// Where each hour of the day starts in a week's column, from 0 to 24. Hours that no day used, three or more in
    /// a row, take the room of one: a night shouldn't push the working day into half the height.
    static func hourPositions(used: [Bool]) -> [Double] {
        var out: [Double] = [0]
        var h = 0
        while h < used.count {
            var end = h
            while end < used.count, used[end] == used[h] { end += 1 }
            let size = !used[h] && end - h >= 3 ? 1 / Double(end - h) : 1
            for _ in h..<end { out.append(out.last! + size) }
            h = end
        }
        return out
    }

    // MARK: Your usual day

    /// Average time in each hour over the days that had any use. Empty when there were none.
    static func usualHours(_ days: [DayStats]) -> [TimeInterval] {
        let active = days.filter { $0.total > 5 * 60 }
        guard !active.isEmpty else { return [] }
        return (0..<24).map { h in active.reduce(0) { $0 + $1.hourTotal(h) } / Double(active.count) }
    }

    /// How much of a day's hours falls before this time of day, so half a day is never compared with whole ones.
    static func soFar(_ hours: [TimeInterval], at now: Date, calendar cal: Calendar = .current) -> TimeInterval {
        guard hours.count == 24 else { return 0 }
        let h = cal.component(.hour, from: now), m = cal.component(.minute, from: now)
        return hours.prefix(h).reduce(0, +) + hours[h] * Double(m) / 60
    }

    /// The same day, cut off at a time of day.
    static func clipped(_ day: DayStats, at now: Date, calendar cal: Calendar = .current) -> DayStats {
        let h = cal.component(.hour, from: now), part = Double(cal.component(.minute, from: now)) / 60
        func keep(_ i: Int) -> Double { i < h ? 1 : (i == h ? part : 0) }
        var d = day
        for i in 0..<24 { d.hourly[i] = day.hourly[i].mapValues { $0 * keep(i) } }
        d.apps = day.apps.compactMap { a in
            var a = a
            for i in 0..<24 { a.hourly[i] *= keep(i) }
            a.seconds = a.hourly.reduce(0, +)
            return a.seconds > 0 ? a : nil
        }
        d.total = d.apps.reduce(0) { $0 + $1.seconds }
        d.deepTime = d.apps.filter { $0.category.isDeep }.reduce(0) { $0 + $1.seconds }
        return d
    }

    // MARK: Words

    static func headline(_ day: DayStats, unfinished: Bool) -> String {
        guard day.total > 60 else { return unfinished ? "Today" : "A day away from the screen" }
        let soFar = unfinished ? " so far" : ""
        if day.deepTime >= 3 * 3600, day.focusScore >= 75 { return "A deep-work day" + soFar }
        guard let (cat, secs) = day.categories.first, secs / day.total >= 0.4 else { return "A mixed day" + soFar }
        let words: String
        switch cat {
        case .develop: words = "A building day"
        case .work: words = "A day of paperwork"
        case .create: words = "A creative day"
        case .ai: words = "An AI-heavy day"
        case .connect: words = "A day of calls and messages"
        case .browse: words = "A day on the web"
        case .play: words = "A day to unwind"
        case .social: words = "A social day"
        case .system, .other: words = "A mixed day"
        }
        return words + soFar
    }

    /// "40m less than usual by this time". Nil when there's nothing to compare with.
    static func comparison(_ value: TimeInterval, usual: TimeInterval, unfinished: Bool) -> String? {
        guard usual >= 5 * 60 else { return nil }
        let diff = value - usual, tail = unfinished ? " by this time" : ""
        if abs(diff) < 10 * 60 { return "About as much as usual" + tail }
        return "\(Fmt.duration(abs(diff))) \(diff > 0 ? "more" : "less") than usual" + tail
    }

    /// "Mostly Claude and Safari". Apps count when they took at least 15% of the day, up to three.
    static func mostly(_ apps: [AppUsage], total: TimeInterval, name: (String) -> String) -> String? {
        let names = apps.filter { $0.seconds >= total * 0.15 }.prefix(3).map { name($0.bundleID) }
        switch names.count {
        case 0: return nil
        case 1: return "Mostly \(names[0])"
        default: return "Mostly " + names.dropLast().joined(separator: ", ") + " and " + names.last!
        }
    }

    // MARK: Week

    /// "+1h 20m" against the week before, or nil when they're within ten minutes.
    static func change(_ now: TimeInterval, from before: TimeInterval) -> String? {
        abs(now - before) < 10 * 60 ? nil : (now > before ? "+" : "−") + Fmt.duration(abs(now - before))
    }

    /// The apps whose time changed most between two weeks.
    static func changes(_ now: [AppUsage], _ before: [AppUsage], limit: Int = 5) -> [(id: String, delta: TimeInterval)] {
        var d: [String: TimeInterval] = [:]
        for a in now { d[a.bundleID, default: 0] += a.seconds }
        for a in before { d[a.bundleID, default: 0] -= a.seconds }
        return d.filter { abs($0.value) >= 10 * 60 }
            .sorted { (abs($0.value), $1.key) > (abs($1.value), $0.key) }
            .prefix(limit).map { ($0.key, $0.value) }
    }

    static func total(_ days: [DayStats]) -> [AppUsage] {
        var sum: [String: AppUsage] = [:]
        for a in days.flatMap(\.apps) {
            guard var e = sum[a.bundleID] else { sum[a.bundleID] = a; continue }
            e.seconds += a.seconds; e.sessions += a.sessions; e.notifications += a.notifications
            for h in 0..<24 { e.hourly[h] += a.hourly[h] }
            sum[a.bundleID] = e
        }
        return sum.values.sorted { $0.seconds > $1.seconds }
    }

    /// When you usually start and stop: the middle value of each, as minutes after midnight.
    /// A few minutes after midnight belong to the evening before, so mornings start at 4.
    static func usualTimes(_ days: [[DayBlock]], calendar cal: Calendar = .current) -> (start: Int, end: Int)? {
        func minutes(_ d: Date) -> Int { cal.component(.hour, from: d) * 60 + cal.component(.minute, from: d) }
        let starts = days.compactMap { $0.first { minutes($0.start) >= 240 }.map { minutes($0.start) } }.sorted()
        // A block that runs to midnight ends at 24:00, not 0:00.
        let ends = days.compactMap { $0.last.map { b in minutes(b.end) == 0 ? 1440 : minutes(b.end) } }.sorted()
        guard starts.count >= 2, ends.count >= 2 else { return nil }
        return (starts[starts.count / 2], ends[ends.count / 2])
    }
}
