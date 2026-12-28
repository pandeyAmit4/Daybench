import SwiftUI

@MainActor @Observable
final class WorldClock {
    static let shared = WorldClock()

    /// Time zone identifiers, in the person's order. The Mac's own zone is always shown first and isn't in here.
    var zones: [String] = UserDefaults.standard.stringArray(forKey: "clock.zones") ?? ["America/New_York", "Europe/London", "Asia/Tokyo"] {
        didSet { UserDefaults.standard.set(zones, forKey: "clock.zones") }
    }
    /// A moment picked on the timeline; nil follows the clock.
    var picked: Date?

    nonisolated static func city(_ id: String) -> String {
        (id.split(separator: "/").last.map(String.init) ?? id).replacingOccurrences(of: "_", with: " ")
    }

    /// Cities people look for that macOS files under a bigger neighbour.
    nonisolated private static let aliases: [(String, String)] = [
        ("San Francisco", "America/Los_Angeles"), ("Seattle", "America/Los_Angeles"), ("Boston", "America/New_York"), ("Washington", "America/New_York"),
        ("Miami", "America/New_York"), ("Austin", "America/Chicago"), ("Dallas", "America/Chicago"), ("Mumbai", "Asia/Kolkata"), ("Delhi", "Asia/Kolkata"),
        ("Bangalore", "Asia/Kolkata"), ("Bengaluru", "Asia/Kolkata"), ("Hyderabad", "Asia/Kolkata"), ("Beijing", "Asia/Shanghai"), ("Shenzhen", "Asia/Shanghai"),
        ("Abu Dhabi", "Asia/Dubai"), ("Geneva", "Europe/Zurich"), ("Barcelona", "Europe/Madrid"), ("Munich", "Europe/Berlin"), ("Hamburg", "Europe/Berlin"),
        ("Milan", "Europe/Rome"), ("Edinburgh", "Europe/London"), ("Osaka", "Asia/Tokyo"), ("Hanoi", "Asia/Bangkok"), ("Rio de Janeiro", "America/Sao_Paulo"),
        ("Cape Town", "Africa/Johannesburg"), ("UTC", "UTC"),
    ]

    nonisolated static func search(_ text: String) -> [(name: String, zone: String)] {
        let q = text.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let all = aliases + TimeZone.knownTimeZoneIdentifiers.map { (city($0), $0) }
        let hits = all.filter { fold($0.0).contains(fold(q)) }
        return Array(hits.sorted { (fold($0.0).hasPrefix(fold(q)) ? 0 : 1, $0.0) < (fold($1.0).hasPrefix(fold(q)) ? 0 : 1, $1.0) }.prefix(6)).map { (name: $0.0, zone: $0.1) }
    }

    /// "+5h 30m", "−6h", or "same time", at that moment, so summer time is counted.
    nonisolated static func difference(_ zone: TimeZone, from home: TimeZone, at d: Date) -> String {
        let m = (zone.secondsFromGMT(for: d) - home.secondsFromGMT(for: d)) / 60
        if m == 0 { return "same time" }
        let h = abs(m) / 60, r = abs(m) % 60
        return (m > 0 ? "+" : "−") + [h > 0 ? "\(h)h" : nil, r > 0 ? "\(r)m" : nil].compactMap { $0 }.joined(separator: " ")
    }

    /// "Tomorrow", "Yesterday" or nil, compared with the date at home.
    nonisolated static func dayNote(_ zone: TimeZone, home: TimeZone, at d: Date) -> String? {
        var a = Calendar(identifier: .gregorian), b = a
        a.timeZone = home; b.timeZone = zone
        let x = a.dateComponents([.year, .month, .day], from: d), y = b.dateComponents([.year, .month, .day], from: d)
        var utc = Calendar(identifier: .gregorian); utc.timeZone = .gmt
        let days = utc.dateComponents([.day], from: utc.date(from: x)!, to: utc.date(from: y)!).day ?? 0
        return days == 0 ? nil : (days > 0 ? "Tomorrow" : "Yesterday")
    }

    nonisolated static func time(_ d: Date, _ zone: TimeZone) -> String {
        var f = Date.FormatStyle(date: .omitted, time: .shortened)
        f.timeZone = zone
        return d.formatted(f)
    }

    nonisolated static func hour(_ d: Date, _ zone: TimeZone) -> Double {
        var c = Calendar(identifier: .gregorian); c.timeZone = zone
        let p = c.dateComponents([.hour, .minute], from: d)
        return Double(p.hour ?? 0) + Double(p.minute ?? 0) / 60
    }

    /// "10:00 Brussels · 14:30 Kolkata", ready to paste into a message.
    func text(at d: Date) -> String {
        ([TimeZone.current.identifier] + zones).compactMap { id in TimeZone(identifier: id).map { "\(Self.time(d, $0)) \(Self.city(id))" } }.joined(separator: " · ")
    }
}

struct WorldClockView: View {
    @State private var clock = WorldClock.shared
    @State private var query = ""

    var body: some View {
        TimelineView(.everyMinute) { tl in
            let at = clock.picked ?? tl.date
            VStack(spacing: 18) {
                ToolCard(clock.picked == nil ? "Now" : "At \(WorldClock.time(at, .current)) here", symbol: "globe", accessory: {
                    HStack(spacing: 8) {
                        if clock.picked != nil { Button("Back to Now") { clock.picked = nil }.softButton(compact: true) }
                        Button("Copy Times") { Pasteboard.copy(clock.text(at: at)) }.softButton(compact: true).help("Copies every city's time, ready to paste into a message")
                    }
                }) {
                    VStack(spacing: 10) {
                        row(TimeZone.current, home: true, at: at, now: tl.date)
                        ForEach(clock.zones, id: \.self) { id in
                            if let z = TimeZone(identifier: id) { row(z, home: false, at: at, now: tl.date) }
                        }
                    }
                    Text("Drag along any day to compare another time. Bright hours are 9 to 6, a good moment to call.")
                        .font(.system(size: 11.5)).foregroundStyle(Ink.o(0.55))
                }
                UpcomingMeetingsCard()
                ToolCard("Add a city", symbol: "plus") {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(Ink.o(0.5))
                        TextField("Search for a city", text: $query).textFieldStyle(.plain).onSubmit { if let f = hits.first { add(f.zone) } }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8).pillSurface(glass: false)
                    if !query.isEmpty {
                        VStack(spacing: 2) {
                            ForEach(hits, id: \.name) { h in
                                Button { add(h.zone) } label: {
                                    HStack {
                                        Text(h.name).font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.c)
                                        if WorldClock.city(h.zone) != h.name { Text("uses \(WorldClock.city(h.zone)) time").font(.system(size: 11.5)).foregroundStyle(Ink.o(0.5)) }
                                        Spacer()
                                        Text(WorldClock.time(at, TimeZone(identifier: h.zone) ?? .current)).font(.system(size: 12.5)).monospacedDigit().foregroundStyle(Ink.o(0.6))
                                        Image(systemName: clock.zones.contains(h.zone) ? "checkmark" : "plus").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.current.accent)
                                    }
                                    .padding(.horizontal, 10).padding(.vertical, 7).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                            if hits.isEmpty { Text("No city with that name. Try a bigger one nearby.").font(.system(size: 12)).foregroundStyle(Ink.o(0.5)).padding(8) }
                        }
                    }
                }
            }
        }
    }

    private var hits: [(name: String, zone: String)] { WorldClock.search(query) }
    private func add(_ zone: String) {
        if !clock.zones.contains(zone), zone != TimeZone.current.identifier { withAnimation(.smooth) { clock.zones.append(zone) } }
        query = ""
    }

    private func row(_ z: TimeZone, home: Bool, at: Date, now: Date) -> some View {
        let hour = WorldClock.hour(at, z)
        return HStack(spacing: 16) {
            Image(systemName: hour >= 7 && hour < 19 ? "sun.max.fill" : "moon.fill").font(.system(size: 13))
                .foregroundStyle(hour >= 7 && hour < 19 ? Theme.hex(0xF5A524) : Theme.hex(0x7C8CFF)).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(WorldClock.city(z.identifier)).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Ink.c).lineLimit(1)
                Text(home ? "Here" : [WorldClock.difference(z, from: .current, at: at), WorldClock.dayNote(z, home: .current, at: at)].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 11)).foregroundStyle(Ink.o(0.55))
            }
            .frame(width: 150, alignment: .leading)
            DayStrip(hour: hour) { h in clock.picked = moment(h, z, at) }
            Text(WorldClock.time(at, z)).font(.system(size: 20, weight: .regular, design: Theme.current.numeralDesign)).monospacedDigit().foregroundStyle(Ink.c)
                .frame(width: 92, alignment: .trailing)
            Menu {
                Button("Move Up") { move(z.identifier, -1) }.disabled(clock.zones.first == z.identifier)
                Button("Move Down") { move(z.identifier, 1) }.disabled(clock.zones.last == z.identifier)
                Divider()
                Button("Remove", role: .destructive) { withAnimation(.smooth) { clock.zones.removeAll { $0 == z.identifier } } }
            } label: { Image(systemName: "ellipsis") }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).foregroundStyle(Ink.o(0.5)).frame(width: 20)
                .opacity(home ? 0 : 1).disabled(home).accessibilityLabel("More for \(WorldClock.city(z.identifier))")
        }
    }

    /// That hour on the same local day, to the nearest quarter.
    private func moment(_ h: Double, _ z: TimeZone, _ at: Date) -> Date {
        let quarter = (h * 4).rounded() / 4
        return at.addingTimeInterval((quarter - WorldClock.hour(at, z)) * 3600)
    }
    private func move(_ id: String, _ by: Int) {
        guard let i = clock.zones.firstIndex(of: id), clock.zones.indices.contains(i + by) else { return }
        withAnimation(.smooth) { clock.zones.swapAt(i, i + by) }
    }
}

/// 24 hours of one place's day with a marker you can drag.
private struct DayStrip: View {
    var hour: Double
    var pick: (Double) -> Void

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                HStack(spacing: 2) {
                    ForEach(0..<24, id: \.self) { h in
                        RoundedRectangle(cornerRadius: 3)
                            .fill((9..<18).contains(h) ? ToolID.worldClock.tint.opacity(0.85) : (7..<22).contains(h) ? ToolID.worldClock.tint.opacity(0.35) : Ink.o(0.09))
                    }
                }
                Capsule().fill(Ink.c).frame(width: 3, height: 30).offset(x: g.size.width * hour / 24 - 1.5)
                    .shadow(color: .black.opacity(0.4), radius: 2)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in pick(max(0, min(23.75, v.location.x / g.size.width * 24))) })
        }
        .frame(height: 30)
        .accessibilityElement()
        .accessibilityLabel("Time of day").accessibilityValue("\(Int(hour)):00")
        .accessibilityAdjustableAction { d in pick(max(0, min(23.75, hour + (d == .increment ? 1 : -1)))) }
    }
}

/// A few cities in the menu bar panel, when World Clock is pinned.
struct MenuClockRows: View {
    @State private var clock = WorldClock.shared
    var body: some View {
        TimelineView(.everyMinute) { tl in
            VStack(spacing: 6) {
                ForEach(clock.zones.prefix(4), id: \.self) { id in
                    if let z = TimeZone(identifier: id) {
                        HStack {
                            Text(WorldClock.city(id)).font(.system(size: 12))
                            if let n = WorldClock.dayNote(z, home: .current, at: tl.date) { Text(n).font(.system(size: 10.5)).foregroundStyle(.secondary) }
                            Spacer()
                            Text(WorldClock.time(tl.date, z)).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                        }
                    }
                }
            }
        }
    }
}
