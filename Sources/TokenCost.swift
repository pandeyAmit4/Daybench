import SwiftUI

// MARK: - Prices

/// What a request would cost at the maker's public API prices, in US dollars per million tokens.
/// This is an estimate for comparison: people on a subscription don't pay per token.
///
/// Checked in December 2026 against platform.claude.com/docs/en/about-claude/pricing and developers.openai.com/api/docs/pricing.
/// To update: change `checked` and the rows. A model that isn't listed counts as unpriced, never as free.
struct TokenPrice: Equatable {
    var input: Double, cacheRead: Double, cacheWrite: Double, cacheWriteLong: Double, output: Double
    /// Requests with a prompt longer than this many tokens pay `long` instead.
    var threshold: Int? = nil
    var long: [Double]? = nil          // input, cache read, cache write, long cache write, output

    static let checked = "December 2026"

    private static func claude(_ input: Double, _ read: Double, _ output: Double) -> TokenPrice {
        TokenPrice(input: input, cacheRead: read, cacheWrite: input * 1.25, cacheWriteLong: input * 2, output: output)
    }
    /// OpenAI doubles input prices and adds half to output past 272,000 prompt tokens, on the models that support it.
    private static func openAI(_ input: Double, _ read: Double, _ output: Double, long: Bool = true) -> TokenPrice {
        TokenPrice(input: input, cacheRead: read, cacheWrite: input * 1.25, cacheWriteLong: input * 2.5, output: output, threshold: long ? 272_000 : nil,
                   long: long ? [input * 2, read * 2, input * 2.5, input * 5, output * 1.5] : nil)
    }

    private static let table: [String: TokenPrice] = [
        "claude-fable-5-2": claude(8, 0.20, 40), "claude-mythos-5-2": claude(8, 0.20, 40),
        "claude-fable-5-1": claude(10, 0.25, 50), "claude-mythos-5-1": claude(10, 0.25, 50),
        "claude-fable-5": claude(10, 1, 50), "claude-mythos-5": claude(10, 1, 50),
        "claude-opus-5-6": claude(4, 0.20, 20), "claude-opus-5-5": claude(4, 0.20, 20), "claude-opus-5": claude(5, 0.50, 25),
        "claude-opus-4-8": claude(5, 0.50, 25), "claude-opus-4-7": claude(5, 0.50, 25), "claude-opus-4-6": claude(5, 0.50, 25), "claude-opus-4-5": claude(5, 0.50, 25),
        "claude-sonnet-5-6": claude(2, 0.10, 10), "claude-sonnet-5-5": claude(2, 0.10, 10), "claude-sonnet-5": claude(2, 0.20, 10),
        "claude-sonnet-4-6": claude(3, 0.30, 15), "claude-sonnet-4-5": claude(3, 0.30, 15), "claude-sonnet-4": claude(3, 0.30, 15),
        "claude-haiku-5-5": TokenPrice(input: 0.10, cacheRead: 0.01, cacheWrite: 0.125, cacheWriteLong: 0.20, output: 0.50,
                                       threshold: 100_000, long: [0.50, 0.05, 0.625, 1, 2.50]),
        "claude-haiku-4-5": claude(1, 0.10, 5),

        "gpt-6-3-astra": openAI(8, 0.40, 40), "gpt-6-2-astra": openAI(8, 0.40, 40), "gpt-6-astra": openAI(10, 1, 50),
        "gpt-6-2-sol": openAI(2, 0.10, 10), "gpt-6-1-sol": openAI(2, 0.10, 10), "gpt-6-sol": openAI(2, 0.20, 10),
        "gpt-6-1-terra": openAI(1, 0.05, 5), "gpt-6-luna": openAI(0.10, 0.01, 0.50),
        "gpt-5-6-sol": openAI(5, 0.50, 30), "gpt-5-6-terra": openAI(2, 0.20, 12), "gpt-5-6-luna": openAI(0.20, 0.02, 1.20),
        "gpt-5-5": openAI(5, 0.50, 30), "gpt-5-4": openAI(2.50, 0.25, 15),
        "gpt-5-4-mini": openAI(0.75, 0.075, 4.50, long: false), "gpt-5-4-nano": openAI(0.20, 0.02, 1.25, long: false),
        "gpt-5-3-codex": openAI(1.75, 0.175, 14, long: false), "gpt-5-2": openAI(1.75, 0.175, 14, long: false), "gpt-5-1": openAI(1.25, 0.125, 10, long: false),
    ]

    /// Tools write the same model differently: "claude-sonnet-5.5", "claude-haiku-4-5-20251001", "claude-opus-5-6[1m]".
    static func of(_ model: String) -> TokenPrice? {
        lock.lock(); defer { lock.unlock() }
        if let known = looked[model] { return known }
        let p = find(model)
        looked[model] = .some(p)
        return p
    }
    // Asked for every request of a month, about a handful of names.
    nonisolated(unsafe) private static var looked: [String: TokenPrice?] = [:]
    private static let lock = NSLock()

    private static func find(_ model: String) -> TokenPrice? {
        var m = model.lowercased().replacingOccurrences(of: ".", with: "-")
        if let b = m.firstIndex(of: "[") { m = String(m[..<b]) }
        if let r = m.range(of: #"-\d{8}$"#, options: .regularExpression) { m.removeSubrange(r) }
        return table[m]
    }

    func cost(_ r: TokenRecord) -> Double {
        let longWrite = min(r.cacheWriteLong ?? 0, r.cacheWrite)
        let counts = [r.input, r.cacheRead, r.cacheWrite - longWrite, longWrite, r.output].map(Double.init)
        let isLong = threshold.map { r.input + r.cacheRead + r.cacheWrite > $0 } ?? false
        let rates = (isLong ? long : nil) ?? [input, cacheRead, cacheWrite, cacheWriteLong, output]
        let sum = zip(counts, rates).reduce(0) { $0 + $1.0 * $1.1 } / 1_000_000
        return r.fast == true ? sum * 2 : sum      // fast mode is twice the price on every model that has it
    }
}

extension Fmt {
    /// "$0.42", "$18", "$1,240"
    static func usd(_ v: Double) -> String {
        if v > 0 && v < 0.01 { return "<$0.01" }
        return v.formatted(.currency(code: "USD").locale(Locale(identifier: "en_US")).precision(.fractionLength(v < 10 ? 2 : 0)))
    }
}

// MARK: - Daily budget

/// A daily ceiling for AI use, in tokens or estimated dollars. It warns; it can't stop another app from working.
struct TokenBudget: Codable, Equatable {
    enum Unit: String, Codable, CaseIterable { case tokens, dollars }
    var unit: Unit = .tokens
    var amount: Double

    func used(_ t: TokenTotals) -> Double { unit == .tokens ? Double(t.total) : t.cost }
    func text(_ v: Double) -> String { unit == .tokens ? "\(Fmt.tokens(Int(v))) tokens" : Fmt.usd(v) }

    /// The alert to show now, if any: "over" past the budget, "warn" from 80%. One of each a day.
    func alert(used: Double, already: Set<String>) -> String? {
        guard amount > 0 else { return nil }
        if used >= amount { return already.contains("over") ? nil : "over" }
        if used >= amount * 0.8 { return already.isEmpty ? "warn" : nil }
        return nil
    }

    /// Two significant digits, so a suggestion reads like something you'd choose.
    static func round(_ v: Double) -> Double {
        guard v > 0 else { return 0 }
        let step = pow(10, floor(log10(v)) - 1)
        return (v / step).rounded(.up) * step
    }
}

@MainActor @Observable
final class BudgetStore {
    static let shared = BudgetStore()
    private static let key = "ai.budget", sentKey = "ai.budget.sent"

    var budget: TokenBudget? = UserDefaults.standard.data(forKey: key).flatMap({ try? JSONDecoder().decode(TokenBudget.self, from: $0) }) {
        didSet {
            UserDefaults.standard.set(budget.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.key)
            // A new number starts over, so raising it can warn again today.
            if budget != oldValue { UserDefaults.standard.removeObject(forKey: Self.sentKey) }
        }
    }

    func check(_ today: TokenTotals) {
        // During a call nothing is marked as sent, so the card comes afterwards with current numbers.
        guard let b = budget, !CallWatch.shared.isQuiet else { return }
        let day = LiveTracker.dayFormatter.string(from: Date())
        var sent = Set((UserDefaults.standard.stringArray(forKey: Self.sentKey) ?? []).filter { $0.hasPrefix(day) })
        let used = b.used(today)
        guard let level = b.alert(used: used, already: Set(sent.map { String($0.dropFirst(day.count + 1)) })) else { return }
        sent.insert("\(day) \(level)")
        UserDefaults.standard.set(Array(sent), forKey: Self.sentKey)
        let over = level == "over"
        NudgeCenter.shared.post(Nudge(kind: .limit,
            title: over ? "Today's AI budget is used up" : "\(Int(used / b.amount * 100))% of today's AI budget used",
            body: over ? "\(b.text(used)) so far, against a budget of \(b.text(b.amount)). Your AI tools keep working."
                       : "\(b.text(used)) of \(b.text(b.amount)). \(b.text(b.amount - used)) left.",
            actions: [NudgeAction(id: "open.ai", title: "See What's Using It", primary: true), NudgeAction(id: "dismiss", title: "OK")]),
            systemID: "ai.budget.\(day).\(level)")
    }

    /// Quarter steps above a typical day, from the days you actually used AI in the last two weeks.
    func suggestions(_ unit: TokenBudget.Unit) -> [Double] {
        let cal = Calendar.current
        let days = (1...14).compactMap { cal.date(byAdding: .day, value: -$0, to: Date()) }
            .map { TokenStore.shared.totals(on: $0) }.filter { $0.total > 0 }
        let empty = TokenBudget(unit: unit, amount: 0)
        let typical = days.isEmpty ? (unit == .tokens ? 50_000_000 : 20) : days.map(empty.used).reduce(0, +) / Double(days.count)
        guard typical > 0 else { return unit == .tokens ? [50_000_000] : [20] }
        return [0.5, 0.75, 1, 1.5, 2].map { TokenBudget.round(typical * $0) }
    }
}

/// Used against budget, with a menu to set it. Sits in the Tokens card.
struct BudgetBar: View {
    @State private var store = BudgetStore.shared
    @State private var editing = false
    var today: TokenTotals

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let b = store.budget {
                let used = b.used(today), frac = b.amount > 0 ? used / b.amount : 0
                let tint = frac >= 1 ? Category.play.color : (frac >= 0.8 ? Category.social.color : Category.connect.color)
                HStack {
                    Text("Daily budget").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Ink.o(0.8))
                    Spacer()
                    Button("Change") { editing = true }.softButton(compact: true).popover(isPresented: $editing) { BudgetEditor(budget: b) }
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Ink.o(0.1))
                        Capsule().fill(tint.gradient).frame(width: max(6, g.size.width * min(1, frac)))
                        // Where the warning comes.
                        Rectangle().fill(Ink.o(0.35)).frame(width: 1).offset(x: g.size.width * 0.8)
                    }
                }
                .frame(height: 8)
                Text(frac >= 1 ? "\(b.text(used)), \(b.text(used - b.amount)) over" : "\(b.text(used)) of \(b.text(b.amount)) · \(Int(frac * 100))%")
                    .font(.system(size: 11)).monospacedDigit().foregroundStyle(frac >= 0.8 ? tint : Ink.o(0.6))
            } else {
                Button { editing = true } label: { Label("Set a daily budget", systemImage: "gauge.with.dots.needle.50percent") }
                    .softButton(compact: true)
                    .help("Get a warning at 80% and when it's used up")
                    .popover(isPresented: $editing) { BudgetEditor(budget: nil) }
            }
        }
    }
}

private struct BudgetEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var unit: TokenBudget.Unit
    @State private var text: String
    private let existing: Bool

    init(budget: TokenBudget?) {
        _unit = State(initialValue: budget?.unit ?? .dollars)
        _text = State(initialValue: budget.map { Self.show($0.amount, $0.unit) } ?? "")
        existing = budget != nil
    }

    /// Tokens are typed in millions: nobody counts the zeros in 250000000.
    private static func show(_ v: Double, _ u: TokenBudget.Unit) -> String {
        (u == .tokens ? v / 1_000_000 : v).formatted(.number.grouping(.never).precision(.fractionLength(0...2)))
    }
    private var amount: Double? {
        let f = NumberFormatter(); f.numberStyle = .decimal
        guard let v = f.number(from: text)?.doubleValue ?? Double(text), v > 0, v < 1_000_000 else { return nil }
        return unit == .tokens ? v * 1_000_000 : v
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Daily AI budget").font(.system(size: 14, weight: .semibold))
            Picker("Count in", selection: $unit) {
                Text("Estimated cost").tag(TokenBudget.Unit.dollars); Text("Tokens").tag(TokenBudget.Unit.tokens)
            }
            .pickerStyle(.segmented).tint(Theme.current.accentFill).labelsHidden()
            HStack {
                if unit == .dollars { Text("$") }
                TextField("Amount", text: $text).textFieldStyle(.roundedBorder).frame(width: 100).onSubmit(save)
                Text(unit == .dollars ? "a day, at API prices" : "million tokens a day").foregroundStyle(.secondary)
            }
            .font(.system(size: 12.5))
            HStack(spacing: 6) {
                ForEach(BudgetStore.shared.suggestions(unit), id: \.self) { v in
                    Button(unit == .dollars ? Fmt.usd(v) : Fmt.tokens(Int(v))) { text = Self.show(v, unit) }.softButton(compact: true)
                }
            }
            Text("Suggestions run from half to double your typical day. You get a card at 80% and at 100%. Daybench can't stop your AI tools.")
                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                if existing { Button("Remove") { BudgetStore.shared.budget = nil; dismiss() }.softButton(compact: true) }
                Spacer()
                Button("Save", action: save).accentButton(compact: true).disabled(amount == nil)
            }
        }
        .padding(16).frame(width: 370)
        .onChange(of: unit) { text = "" }
    }

    private func save() {
        guard let a = amount else { return }
        BudgetStore.shared.budget = TokenBudget(unit: unit, amount: a)
        BudgetStore.shared.check(TokenStore.shared.totals(on: Date()))
        dismiss()
    }
}
