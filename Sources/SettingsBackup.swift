import AppKit
import Foundation
import UniformTypeIdentifiers

/// Portable configuration snapshot for backing up or moving Daybench settings to another Mac.
/// Intentionally excludes personal history and logs (clipboard items, Screen Time logs, wellness history, AI transcripts).
struct SettingsSnapshot: Codable, Equatable {
    static let currentSchema = 1

    struct FocusConfig: Codable, Equatable {
        var limits: [AppLimit]
        var breakEnabled: Bool
        var breakInterval: Int
        var bedtimeEnabled: Bool
        var bedtimeHour: Int
        var bedtimeMinute: Int
        var goalScreenMinutes: Int
        var goalFocusMinutes: Int
        var shieldEnabled: Bool
        var shieldCategories: [Category]
        var focusMinutes: Int
    }

    struct WellnessConfig: Codable, Equatable {
        var waterEnabled: Bool
        var waterInterval: Int
        var waterGoal: Int
        var glassML: Int
        var stretchEnabled: Bool
        var stretchInterval: Int
        var eyesEnabled: Bool
        var eyesInterval: Int
    }

    var schemaVersion: Int = currentSchema
    var exportedAt: Date = Date()
    var appVersion: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"

    // Appearance & general
    var themeID: String?
    var glassSurfaces: Bool?
    var menuShowsTime: Bool?
    var defaultSource: String?

    // Reminders, calls & agents
    var nudgeStyle: String?
    var quietDuringCalls: Bool?
    var agentNotify: Bool?
    var agentMinMinutes: Int?
    var burnAlerts: Bool?
    var updatesEnabled: Bool?

    // Music
    var soundTrack: String?
    var soundVolume: Float?

    // Focus & Wellness configuration (no logs)
    var focus: FocusConfig?
    var wellness: WellnessConfig?

    // Toolbox & shortcuts
    var pinnedTools: [String]?
    var tidyRules: [Tidy.Rule]?
    var clockZones: [String]?
    var awakeAllowDisplaySleep: Bool?
    var inputQuitTwice: Bool?
    var inputFlipWheel: Bool?
    var windowsShortcutsOn: Bool?
    var shortcuts: [String: Shortcut?]?

    // Clipboard preferences (never clipboard items or images)
    var clipboardEnabled: Bool?
    var clipboardKeepDays: Int?
    var clipboardImages: Bool?
    var clipboardClearOnLock: Bool?
    var clipboardExcludedApps: [String]?

    // AI & Timesheets
    var workspaces: [Workspace]?
    var aiBudget: TokenBudget?
    var timesheetMeetingsOn: Bool?
    var timesheetRate: Double?
    var timesheetHiddenProjects: [String]?
}

enum SettingsBackupError: LocalizedError {
    case unsupportedSchema(Int)
    case unreadableFile

    var errorDescription: String? {
        switch self {
        case .unsupportedSchema(let v):
            return "This settings file uses a newer format (v\(v)). Update Daybench first."
        case .unreadableFile:
            return "That file doesn't look like a Daybench settings export."
        }
    }
}

@MainActor
enum SettingsBackup {
    static func capture() -> SettingsSnapshot {
        let d = UserDefaults.standard
        let usage = UsageStore.shared
        let tools = ToolsStore.shared.settings
        let well = WellnessStore.shared.settings
        let clip = ClipboardStore.shared
        let hot = HotKey.shared

        var shortcutMap: [String: Shortcut?] = [:]
        for action in HotAction.allCases {
            shortcutMap[action.rawValue] = hot.shortcuts[action]
        }

        let rate = d.double(forKey: "timesheet.rate")

        return SettingsSnapshot(
            themeID: usage.themeID,
            glassSurfaces: usage.glassSurfaces,
            menuShowsTime: d.object(forKey: "menubar.showTime") as? Bool ?? true,
            defaultSource: usage.savedSource?.rawValue ?? "auto",
            nudgeStyle: NudgeCenter.shared.style.rawValue,
            quietDuringCalls: CallWatch.shared.enabled,
            agentNotify: AgentWatch.shared.enabled,
            agentMinMinutes: AgentWatch.shared.minMinutes,
            burnAlerts: BurnAlerts.enabled,
            updatesEnabled: UpdateStore.shared.enabled,
            soundTrack: SoundPlayer.shared.track.rawValue,
            soundVolume: SoundPlayer.shared.volume,
            focus: SettingsSnapshot.FocusConfig(
                limits: tools.limits,
                breakEnabled: tools.breakEnabled,
                breakInterval: tools.breakInterval,
                bedtimeEnabled: tools.bedtimeEnabled,
                bedtimeHour: tools.bedtimeHour,
                bedtimeMinute: tools.bedtimeMinute,
                goalScreenMinutes: tools.goalScreenMinutes,
                goalFocusMinutes: tools.goalFocusMinutes,
                shieldEnabled: tools.shieldEnabled,
                shieldCategories: Array(tools.shieldCategories).sorted { $0.rawValue < $1.rawValue },
                focusMinutes: tools.focusMinutes
            ),
            wellness: SettingsSnapshot.WellnessConfig(
                waterEnabled: well.waterEnabled,
                waterInterval: well.waterInterval,
                waterGoal: well.waterGoal,
                glassML: well.glassML,
                stretchEnabled: well.stretchEnabled,
                stretchInterval: well.stretchInterval,
                eyesEnabled: well.eyesEnabled,
                eyesInterval: well.eyesInterval
            ),
            pinnedTools: ToolboxStore.shared.pinned.map(\.rawValue),
            tidyRules: TidyModel.shared.rules,
            clockZones: WorldClock.shared.zones,
            awakeAllowDisplaySleep: KeepAwake.shared.allowDisplaySleep,
            inputQuitTwice: InputTweaks.shared.quitTwice,
            inputFlipWheel: InputTweaks.shared.flipWheel,
            windowsShortcutsOn: hot.windowsOn,
            shortcuts: shortcutMap,
            clipboardEnabled: clip.enabled,
            clipboardKeepDays: clip.keepDays,
            clipboardImages: clip.images,
            clipboardClearOnLock: clip.clearOnLock,
            clipboardExcludedApps: Array(clip.excludedApps).sorted(),
            workspaces: StackStore.shared.workspaces,
            aiBudget: BudgetStore.shared.budget,
            timesheetMeetingsOn: MeetingStore.shared.on,
            timesheetRate: rate > 0 ? rate : nil,
            timesheetHiddenProjects: (d.stringArray(forKey: "timesheet.hidden") ?? []).sorted()
        )
    }

    nonisolated static func encode(_ snapshot: SettingsSnapshot) throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        return try enc.encode(snapshot)
    }

    nonisolated static func decode(_ data: Data) throws -> SettingsSnapshot {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard let snap = try? dec.decode(SettingsSnapshot.self, from: data) else {
            throw SettingsBackupError.unreadableFile
        }
        guard snap.schemaVersion >= 1, snap.schemaVersion <= SettingsSnapshot.currentSchema else {
            throw SettingsBackupError.unsupportedSchema(snap.schemaVersion)
        }
        return snap
    }

    /// Applies every present setting from the snapshot while leaving usage logs, wellness history and clipboard items untouched.
    @discardableResult
    static func apply(_ snap: SettingsSnapshot) -> Int {
        let d = UserDefaults.standard
        var applied = 0

        if let id = snap.themeID, Theme.all.contains(where: { $0.id == id }) {
            UsageStore.shared.themeID = id; applied += 1
        }
        if let glass = snap.glassSurfaces {
            UsageStore.shared.glassSurfaces = glass; applied += 1
        }
        if let show = snap.menuShowsTime {
            d.set(show, forKey: "menubar.showTime"); applied += 1
        }
        if let src = snap.defaultSource {
            UsageStore.shared.setDefaultSource(src == "auto" ? nil : SourceKind(rawValue: src)); applied += 1
        }

        if let raw = snap.nudgeStyle, let style = NudgeStyle(rawValue: raw) {
            NudgeCenter.shared.style = style; applied += 1
        }
        if let q = snap.quietDuringCalls { CallWatch.shared.enabled = q; applied += 1 }
        if let a = snap.agentNotify { AgentWatch.shared.enabled = a; applied += 1 }
        if let m = snap.agentMinMinutes, m > 0 { AgentWatch.shared.minMinutes = m; applied += 1 }
        if let b = snap.burnAlerts { BurnAlerts.enabled = b; applied += 1 }
        if let u = snap.updatesEnabled { UpdateStore.shared.enabled = u; applied += 1 }

        if let raw = snap.soundTrack, let track = Soundscape(rawValue: raw) {
            SoundPlayer.shared.track = track; applied += 1
        }
        if let v = snap.soundVolume {
            SoundPlayer.shared.volume = max(0, min(1, v)); applied += 1
        }

        if let f = snap.focus {
            var s = ToolsStore.shared.settings
            s.limits = f.limits
            s.breakEnabled = f.breakEnabled
            s.breakInterval = max(5, f.breakInterval)
            s.bedtimeEnabled = f.bedtimeEnabled
            s.bedtimeHour = max(0, min(23, f.bedtimeHour))
            s.bedtimeMinute = max(0, min(59, f.bedtimeMinute))
            s.goalScreenMinutes = max(30, f.goalScreenMinutes)
            s.goalFocusMinutes = max(15, f.goalFocusMinutes)
            s.shieldEnabled = f.shieldEnabled
            s.shieldCategories = Set(f.shieldCategories)
            s.focusMinutes = max(5, f.focusMinutes)
            ToolsStore.shared.settings = s
            applied += 1
        }

        if let w = snap.wellness {
            var s = WellnessStore.shared.settings
            s.waterEnabled = w.waterEnabled
            s.waterInterval = max(15, w.waterInterval)
            s.waterGoal = max(1, w.waterGoal)
            s.glassML = max(50, w.glassML)
            s.stretchEnabled = w.stretchEnabled
            s.stretchInterval = max(15, w.stretchInterval)
            s.eyesEnabled = w.eyesEnabled
            s.eyesInterval = max(10, w.eyesInterval)
            WellnessStore.shared.settings = s
            applied += 1
        }

        if let pins = snap.pinnedTools {
            ToolboxStore.shared.replacePins(pins.compactMap(ToolID.init)); applied += 1
        }
        if let rules = snap.tidyRules {
            TidyModel.shared.rules = rules; applied += 1
        }
        if let zones = snap.clockZones {
            let valid = zones.filter { TimeZone(identifier: $0) != nil }
            if !valid.isEmpty { WorldClock.shared.zones = valid; applied += 1 }
        }
        if let ds = snap.awakeAllowDisplaySleep { KeepAwake.shared.allowDisplaySleep = ds; applied += 1 }
        if let qt = snap.inputQuitTwice { InputTweaks.shared.quitTwice = qt; applied += 1 }
        if let fw = snap.inputFlipWheel { InputTweaks.shared.flipWheel = fw; applied += 1 }
        if let win = snap.windowsShortcutsOn { HotKey.shared.windowsOn = win; applied += 1 }
        if let map = snap.shortcuts {
            for (raw, shortcut) in map {
                if let action = HotAction(rawValue: raw) {
                    HotKey.shared.set(shortcut, for: action)
                }
            }
            applied += 1
        }

        if let enabled = snap.clipboardEnabled { ClipboardStore.shared.enabled = enabled; applied += 1 }
        if let days = snap.clipboardKeepDays, [1, 7, 30].contains(days) { ClipboardStore.shared.keepDays = days; applied += 1 }
        if let imgs = snap.clipboardImages { ClipboardStore.shared.images = imgs; applied += 1 }
        if let clear = snap.clipboardClearOnLock { ClipboardStore.shared.clearOnLock = clear; applied += 1 }
        if let apps = snap.clipboardExcludedApps { ClipboardStore.shared.excludedApps = Set(apps); applied += 1 }

        if let ws = snap.workspaces { StackStore.shared.workspaces = ws; applied += 1 }
        if let budget = snap.aiBudget { BudgetStore.shared.budget = budget; applied += 1 }
        if let mtg = snap.timesheetMeetingsOn { MeetingStore.shared.on = mtg; applied += 1 }
        if let rate = snap.timesheetRate, rate >= 0 { d.set(rate, forKey: "timesheet.rate"); applied += 1 }
        if let hidden = snap.timesheetHiddenProjects { d.set(hidden, forKey: "timesheet.hidden"); applied += 1 }

        return applied
    }

    static func exportWithPanel() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        let stamp = LiveTracker.dayFormatter.string(from: Date())
        panel.nameFieldStringValue = "Daybench-Settings-\(stamp).json"
        panel.title = "Export Daybench Settings"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try encode(capture())
            try data.write(to: url, options: .atomic)
            Toast.shared.show("Settings exported")
        } catch {
            Toast.shared.show("Couldn't export settings: \(error.localizedDescription)")
        }
    }

    static func importWithPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.title = "Import Daybench Settings"
        panel.prompt = "Import"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            let snap = try decode(data)
            let count = apply(snap)
            Toast.shared.show(count > 0 ? "Settings imported" : "Nothing to import in that file")
        } catch {
            Toast.shared.show(error.localizedDescription)
        }
    }
}
