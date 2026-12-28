import AppIntents
import AppKit
import Foundation

// MARK: - App Intents (Apple Shortcuts & Siri)

enum SoundscapeChoice: String, AppEnum {
    case drift, keys, bells, rain, brown

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Ambient Track")
    static let caseDisplayRepresentations: [SoundscapeChoice: DisplayRepresentation] = [
        .drift: "Nebula Drift",
        .keys: "Late Keys",
        .bells: "Night Bells",
        .rain: "Soft Rain",
        .brown: "Brown Noise",
    ]

    var soundscape: Soundscape {
        switch self {
        case .drift: .drift
        case .keys: .keys
        case .bells: .bells
        case .rain: .rain
        case .brown: .brown
        }
    }
}

enum TidyFolderChoice: String, AppEnum {
    case downloads, desktop

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Folder")
    static let caseDisplayRepresentations: [TidyFolderChoice: DisplayRepresentation] = [
        .downloads: "Downloads",
        .desktop: "Desktop",
    ]

    var url: URL {
        switch self {
        case .downloads: FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        case .desktop: FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
        }
    }
}

struct KeepAwakeIntent: AppIntent {
    static let title: LocalizedStringResource = "Keep Mac Awake"
    static let description = IntentDescription("Prevent your Mac from going to sleep for a set duration or until turned off.")

    @Parameter(title: "Minutes", description: "Leave empty or 0 to stay awake until you turn it off.")
    var minutes: Int?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        KeepAwake.shared.stopForRestart()
        if let m = minutes, m > 0 {
            let secs = TimeInterval(m * 60)
            KeepAwake.shared.start(seconds: secs)
            return .result(dialog: "Keeping your Mac awake for \(Fmt.duration(secs)).")
        }
        KeepAwake.shared.start(seconds: nil)
        return .result(dialog: "Keeping your Mac awake until you turn it off.")
    }
}

struct LetMacSleepIntent: AppIntent {
    static let title: LocalizedStringResource = "Let Mac Sleep"
    static let description = IntentDescription("Turn off Daybench Keep Awake so your Mac sleeps normally.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        KeepAwake.shared.stop()
        return .result(dialog: "Keep Awake is off. Your Mac sleeps normally again.")
    }
}

struct StartFocusIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Focus Session"
    static let description = IntentDescription("Start a timed Daybench focus session.")

    @Parameter(title: "Minutes", default: 25)
    var minutes: Int

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let clamped = max(1, min(240, minutes))
        ToolsStore.shared.startSession(minutes: clamped)
        return .result(dialog: "Started a \(clamped)-minute focus session.")
    }
}

struct EndFocusIntent: AppIntent {
    static let title: LocalizedStringResource = "End Focus Session"
    static let description = IntentDescription("Stop the current Daybench focus session.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard ToolsStore.shared.session != nil else {
            return .result(dialog: "No focus session is running.")
        }
        ToolsStore.shared.finishSession(completed: false)
        return .result(dialog: "Ended your focus session.")
    }
}

struct PlayAmbientMusicIntent: AppIntent {
    static let title: LocalizedStringResource = "Play Ambient Music"
    static let description = IntentDescription("Play live-generated ambient background sound in Daybench.")

    @Parameter(title: "Track")
    var track: SoundscapeChoice?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        if let choice = track {
            SoundPlayer.shared.play(choice.soundscape)
            return .result(dialog: "Playing \(choice.soundscape.title).")
        }
        SoundPlayer.shared.play()
        return .result(dialog: "Playing \(SoundPlayer.shared.track.title).")
    }
}

struct PauseAmbientMusicIntent: AppIntent {
    static let title: LocalizedStringResource = "Pause Ambient Music"
    static let description = IntentDescription("Pause Daybench's background music.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        SoundPlayer.shared.stop()
        return .result(dialog: "Paused ambient music.")
    }
}

struct LogWaterIntent: AppIntent {
    static let title: LocalizedStringResource = "Log a Glass of Water"
    static let description = IntentDescription("Record one glass of water in Daybench Wellness.")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let w = WellnessStore.shared
        w.logGlass()
        let count = w.glassesToday
        let goal = w.settings.waterGoal
        return .result(value: count, dialog: "\(count) of \(goal) glasses today.")
    }
}

struct GetScreenTimeIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Today's Screen Time"
    static let description = IntentDescription("Returns a short summary of today's screen time, deep work and focus score.")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        await UsageStore.shared.reload(routine: true)
        let d = UsageStore.shared.today
        let summary = Self.formatSummary(total: d.total, deep: d.deepTime, focusScore: d.focusScore)
        return .result(value: summary, dialog: "\(summary)")
    }

    nonisolated static func formatSummary(total: TimeInterval, deep: TimeInterval, focusScore: Double) -> String {
        guard total > 0 else { return "No screen time recorded yet today." }
        return "\(Fmt.duration(total)) total · \(Fmt.duration(deep)) deep work · focus score \(Int(focusScore.rounded()))"
    }
}

struct JoinNextMeetingIntent: AppIntent {
    static let title: LocalizedStringResource = "Join Next Meeting"
    static let description = IntentDescription("Open the video call link for your next upcoming calendar meeting.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        await MeetingStore.shared.refreshUpcoming()
        guard let m = MeetingStore.shared.nextMeeting, m.joinURL != nil else {
            return .result(dialog: "No upcoming meeting with a call link found.")
        }
        MeetingStore.shared.join(m)
        let title = m.title.isEmpty ? "your next meeting" : m.title
        return .result(dialog: "Opening \(title).")
    }
}

struct TidyFolderIntent: AppIntent {
    static let title: LocalizedStringResource = "Tidy Folder"
    static let description = IntentDescription("Sort loose files in Downloads or Desktop using your Tidy rules and file kinds.")

    @Parameter(title: "Folder", default: .downloads)
    var folder: TidyFolderChoice

    @Parameter(title: "Older Than (Days)", default: 7)
    var olderThanDays: Int

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let days = max(0, olderThanDays)
        let moved = await TidyModel.shared.tidyNow(folder: folder.url, olderThan: days)
        if moved == 0 {
            return .result(value: 0, dialog: "Nothing to tidy in \(folder.url.lastPathComponent).")
        }
        return .result(value: moved, dialog: "Sorted \(moved) file\(moved == 1 ? "" : "s") in \(folder.url.lastPathComponent).")
    }
}

struct CleanTrackingLinkIntent: AppIntent {
    static let title: LocalizedStringResource = "Clean Tracking Link"
    static let description = IntentDescription("Strip tracking parameters like utm_source, fbclid and gclid from a URL.")

    @Parameter(title: "URL")
    var url: String

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        guard let result = LinkCleaner.clean(url.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return .result(value: url, dialog: "That doesn't look like a web link.")
        }
        if result.removed == 0 {
            return .result(value: result.url, dialog: "No tracking parameters found.")
        }
        return .result(value: result.url, dialog: "Removed \(result.removed) tracking parameter\(result.removed == 1 ? "" : "s").")
    }
}

struct PinScreenshotIntent: AppIntent {
    static let title: LocalizedStringResource = "Pin Screenshot"
    static let description = IntentDescription("Pin an image from your clipboard, or capture an area to float on screen.")

    @Parameter(title: "Use Clipboard Image", default: false)
    var fromClipboard: Bool

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        if fromClipboard {
            ScreenshotPinStore.shared.pinFromClipboard()
            return .result(dialog: "Pinned screenshot from clipboard.")
        }
        ScreenshotPinStore.shared.captureAndPin()
        return .result(dialog: "Select an area of the screen to pin.")
    }
}

struct GrabTextIntent: AppIntent {
    static let title: LocalizedStringResource = "Grab Text from Screen"
    static let description = IntentDescription("Select an area of the screen and copy its text using OCR.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        TextGrabModel.shared.grabFromScreen()
        return .result(dialog: "Select an area of the screen to grab text.")
    }
}

struct DaybenchShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: KeepAwakeIntent(),
            phrases: [
                "Keep Mac awake with \(.applicationName)",
                "Stay awake in \(.applicationName)",
            ],
            shortTitle: "Keep Mac Awake",
            systemImageName: "cup.and.heat.waves.fill"
        )
        AppShortcut(
            intent: StartFocusIntent(),
            phrases: [
                "Start a focus session in \(.applicationName)",
                "Start focus with \(.applicationName)",
            ],
            shortTitle: "Start Focus",
            systemImageName: "scope"
        )
        AppShortcut(
            intent: LogWaterIntent(),
            phrases: [
                "Log water in \(.applicationName)",
                "Log a glass of water in \(.applicationName)",
            ],
            shortTitle: "Log Water",
            systemImageName: "drop.fill"
        )
        AppShortcut(
            intent: GetScreenTimeIntent(),
            phrases: [
                "Today's screen time in \(.applicationName)",
                "Check screen time in \(.applicationName)",
            ],
            shortTitle: "Today's Screen Time",
            systemImageName: "clock"
        )
        AppShortcut(
            intent: JoinNextMeetingIntent(),
            phrases: [
                "Join next meeting with \(.applicationName)",
            ],
            shortTitle: "Join Next Meeting",
            systemImageName: "video.fill"
        )
        AppShortcut(
            intent: PlayAmbientMusicIntent(),
            phrases: [
                "Play ambient music in \(.applicationName)",
            ],
            shortTitle: "Play Music",
            systemImageName: "music.note"
        )
        AppShortcut(
            intent: TidyFolderIntent(),
            phrases: [
                "Tidy Downloads with \(.applicationName)",
            ],
            shortTitle: "Tidy Folder",
            systemImageName: "folder.fill.badge.gearshape"
        )
    }
}
