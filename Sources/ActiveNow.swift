import SwiftUI

/// Snapshot of live background activities Daybench is currently holding open.
/// Stays empty (and hidden) when nothing is running.
struct ActiveNowEntry: Identifiable, Equatable {
    enum Kind: String, Equatable {
        case keepAwake, focus, music, agents, call, pinnedShots
    }
    var id: String { kind.rawValue }
    var kind: Kind
    var label: String
    var symbol: String
    var stopHelp: String?
}

enum ActiveNow {
    nonisolated static func entries(
        awakeOn: Bool,
        awakeRemaining: TimeInterval?,
        focusRemaining: TimeInterval?,
        musicTrack: String?,
        workingAgents: Int,
        pinnedShots: Int,
        quietOnCall: Bool
    ) -> [ActiveNowEntry] {
        var out: [ActiveNowEntry] = []
        if awakeOn {
            let text = awakeRemaining.map { "Awake · \(Fmt.clock($0))" } ?? "Staying awake"
            out.append(ActiveNowEntry(kind: .keepAwake, label: text, symbol: "cup.and.heat.waves.fill", stopHelp: "Let Mac sleep"))
        }
        if let left = focusRemaining {
            out.append(ActiveNowEntry(kind: .focus, label: "Focus · \(Fmt.duration(max(0, left))) left", symbol: "scope", stopHelp: "End focus session"))
        }
        if let track = musicTrack {
            out.append(ActiveNowEntry(kind: .music, label: track, symbol: "waveform", stopHelp: "Pause music"))
        }
        if workingAgents > 0 {
            out.append(ActiveNowEntry(kind: .agents, label: "\(workingAgents) agent\(workingAgents == 1 ? "" : "s") working", symbol: "sparkles", stopHelp: nil))
        }
        if pinnedShots > 0 {
            out.append(ActiveNowEntry(kind: .pinnedShots, label: "\(pinnedShots) pinned shot\(pinnedShots == 1 ? "" : "s")", symbol: "pin.fill", stopHelp: "Close all pinned screenshots"))
        }
        if quietOnCall {
            out.append(ActiveNowEntry(kind: .call, label: "On a call · reminders paused", symbol: "video.fill", stopHelp: nil))
        }
        return out
    }
}

/// One line of chips below the page header showing what Daybench is actively running right now.
/// Renders nothing when all live activities are idle.
struct ActiveNowStrip: View {
    @Environment(UsageStore.self) private var store
    @State private var awake = KeepAwake.shared
    @State private var tools = ToolsStore.shared
    @State private var player = SoundPlayer.shared
    @State private var agents = AgentWatch.shared
    @State private var calls = CallWatch.shared
    @State private var shots = ScreenshotPinStore.shared

    private var items: [ActiveNowEntry] {
        let focusLeft = tools.session.map { max(0, $0.end.timeIntervalSince(tools.now)) }
        let working = agents.current.filter { $0.state == .working }.count
        return ActiveNow.entries(
            awakeOn: awake.isOn,
            awakeRemaining: awake.remaining,
            focusRemaining: focusLeft,
            musicTrack: player.isPlaying ? player.track.title : nil,
            // AI & Code lists the agents itself. Its whole page, not only that tab: the tabs would jump as you switch.
            workingAgents: store.mode == .stack ? 0 : working,
            pinnedShots: shots.pins.count,
            quietOnCall: calls.isQuiet
        )
    }

    var body: some View {
        let list = items
        if !list.isEmpty {
            HStack(alignment: .center, spacing: 8) {
                Text("Active now")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Ink.o(0.45))
                    .fixedSize()
                FlowRow(spacing: 6) {
                    ForEach(list) { entry in
                        pill(entry)
                    }
                }
                Spacer(minLength: 0)
            }
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }

    private func tint(for kind: ActiveNowEntry.Kind) -> Color {
        switch kind {
        case .keepAwake: ToolID.keepAwake.tint
        case .focus: Theme.current.accent
        case .music: Theme.hex(0xFF9F43)
        case .agents: Category.ai.color
        case .pinnedShots: ToolID.screenshots.tint
        case .call: Theme.hex(0x30B0C7)
        }
    }

    private func open(_ kind: ActiveNowEntry.Kind) {
        switch kind {
        case .keepAwake: ToolboxStore.shared.show(.keepAwake)
        case .focus: store.mode = .tools
        case .music: store.openSettings(.music)
        case .agents: StackTab.showActivity()
        case .pinnedShots: ToolboxStore.shared.show(.screenshots)
        case .call: store.openSettings(.reminders)
        }
    }

    private func stop(_ kind: ActiveNowEntry.Kind) {
        switch kind {
        case .keepAwake: awake.stop(); Toast.shared.show("Mac sleeps normally again")
        case .focus: tools.finishSession(completed: false)
        case .music: player.stop()
        case .pinnedShots: shots.closeAll()
        case .agents, .call: break
        }
    }

    private func pill(_ entry: ActiveNowEntry) -> some View {
        let color = tint(for: entry.kind)
        return HStack(spacing: 5) {
            Button { open(entry.kind) } label: {
                HStack(spacing: 5) {
                    Circle().fill(color).frame(width: 6, height: 6)
                    Image(systemName: entry.symbol).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(color)
                    Text(entry.label).font(.system(size: 11.5, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.c)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if let stopHelp = entry.stopHelp {
                Button { stop(entry.kind) } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Ink.o(0.55))
                        .frame(width: 16, height: 16)
                        .background(Circle().fill(Ink.o(0.08)))
                }
                .buttonStyle(.plain)
                .help(stopHelp)
                .accessibilityLabel(stopHelp)
            }
        }
        .padding(.leading, 9)
        .padding(.trailing, entry.stopHelp == nil ? 9 : 5)
        .padding(.vertical, 4)
        .background(Capsule().fill(color.opacity(Surface.highContrast ? 0.22 : 0.12)))
        .overlay(Capsule().strokeBorder(color.opacity(Surface.highContrast ? 0.6 : 0.25), lineWidth: 1))
    }
}
