# Architecture

Daybench is one SwiftUI app of about 21,000 lines with no external dependencies. Production builds compile directly with `swiftc` via `./build.sh` (there is no Xcode project); a minimal `Package.swift` is included for editor navigation and autocomplete.

## Overview

```mermaid
flowchart LR
  subgraph Sources of data
    ST[Screen Time and Biome logs]
    LT[Live tracker]
    AI[AI tool logs]
  end
  ST --> US[UsageStore]
  LT --> US
  AI --> TS[TokenStore]
  US --> P[Pages]
  TS --> P
  US --> L[Limits and reminders]
  TS --> B[Burn meter]
  TS --> T[Timesheets]
  L --> N[Reminder cards]
  B --> N
```

State lives in a few `@MainActor @Observable` singletons. Slow work, such as reading logs or running `git`, happens in detached tasks that hand back plain values.

## Where things are

| File | Holds |
|---|---|
| `DaybenchApp.swift` | App, menus, menu bar item, window and Dock behavior |
| `Chrome.swift` | Window layout, sidebar, toolbar, data source menu |
| `UsageStore.swift` | Screen time state: chosen source, day, week, open panels |
| `DataSources.swift` | Readers for Screen Time, Knowledge and Biome |
| `LiveTracker.swift` | Records the app in front. Also the sample data |
| `Models.swift` | Categories and `StatsEngine`, which works out scores |
| `Screens.swift`, `DayViews.swift`, `Cards.swift`, `OrbitalDial.swift` | Today, Week and the menu bar panel |
| `DayStory.swift` | What the day and week pages say: stretches of work, your usual day, what changed. Plain input and output, so it's tested |
| `TokenUsage.swift` | Log parsers, `TokenStore`, sample tokens |
| `LogChanges.swift` | Which AI logs were written to, from macOS file events, so a refresh reads only those |
| `TokenCost.swift` | Model prices, estimated cost, the daily budget |
| `AgentWatch.swift` | Notices when an AI agent has finished its turn |
| `TokenCards.swift`, `BurnMeter.swift`, `StackScreen.swift` | AI & Code |
| `ToolsStore.swift`, `ToolsScreen.swift` | Focus sessions, limits, goals |
| `Wellness*.swift`, `Coach.swift`, `StretchFigure.swift` | Water, stretches, eyes |
| `Nudge.swift` | Reminder cards and banners |
| `CallWatch.swift` | Knows when you're on a call |
| `CommandBar.swift` | `FloatingBar`, the command bar, calculator, unit conversions and link cleaning |
| `Shortcuts.swift`, `AppIntents.swift` | Global keyboard shortcuts and Apple Shortcuts (App Intents) actions |
| `ActiveNow.swift` | Compact live-status strip shown when Keep Awake, Focus, music, agents or pinned shots are active |
| `SettingsBackup.swift` | Portable JSON export/import of Daybench preferences (excluding logs and clipboard history) |
| `Updates.swift` | The daily check for a new version, the only connection the app opens by itself |
| `Permissions.swift`, `SettingsView.swift` | Setup, permissions, settings |
| `Wrapped.swift` | The shareable weekly card |
| `Theme.swift`, `Brand.swift` | Colors, surfaces, name, the move from Orbit |
| `GalaxyView.swift`, `Cosmos.swift`, `Motion.swift` | The still skies of Crimson and Eclipse, and whether the window can be seen |
| `Heartbeat.swift` | The one timer that counts seconds: every second in view or in a focus session, every five otherwise |
| `Soundscape.swift` | Generated music |
| `Toolbox/` | The tools. `ToolboxCore.swift` registers them. `Screenshots.swift` handles blur/redaction and floating pins, `ClipboardImages.swift` stores copied pictures, `QuickLook.swift` previews files in Cleaner, `DevJunk.swift` finds stale project folders, and `Meetings.swift` reads the calendar |

## Things worth knowing

**The usage logs are undocumented.** Screen Time and Biome files are private formats, worked out by reading them. A macOS update can change them. Each reader reports a status instead of crashing, and live tracking always works.

**Token logs are read on, not re-read.** One session's log can reach hundreds of megabytes and change every few seconds. `TokenScanner` remembers where it stopped in each file and goes on from there. If you change `TokenRecord` or a parser, raise `Cache.version`.

**Put hover and tap modifiers before `.position()` or `.offset()`.** After them, the hit area covers the whole parent, and the last item drawn catches every click.

**The floating bars must not activate the app.** The command bar and the clipboard bar are non-activating panels that take the keyboard while your app stays in front. Calling `NSApp.activate()` there would steal focus.

**No decorative animation.** Anything that moves behind glass makes macOS blur it again for every frame, which costs battery. Backgrounds are still pictures. Move something only when it tells the person something (the stretch figure they're following, a card that just arrived, a short transition after a click), and stop when it's done or `Motion.shared.paused`.

**The key listener has its own thread.** While "Press ⌘Q twice" or the wheel switch is on, macOS sends events through `InputTap`. Slow work there would make the whole Mac feel slow, so it only compares and passes on. With both off, it doesn't exist.

**Prices go out of date.** To update them, change the table and the `checked` date in `TokenCost.swift`. An unknown model must stay unpriced, never free.

**It runs for days.** Daybench starts at login and stays in the menu bar. Handle midnight, clock changes, sleep and lock, and don't do regular work for a window nobody can see.

**One way to delete.** Anything that removes files goes through `TrashReviewSheet`. The only exception is an app that needs an administrator, which is moved to the Trash with a macOS password prompt.

**It can't be sandboxed**, so it can't be on the Mac App Store. See [SECURITY.md](../SECURITY.md).

## Sample data

`--demo`, or Settings → Data & Access → Show sample data, fills Today, Week, AI & Code, Timesheets, Wrapped, Wellness, the clipboard, the sidebar and the tool tiles with made-up content. Limits, and the system tools once you open them, still show your own. Use it for screenshots, and look at each picture for anything of yours before you share it.

## Tests

```bash
./test.sh
```

It compiles the sources with `Tests/Tests.swift` in place of the app. The first run takes about half a minute, later ones a few seconds. It covers daily stats (including days when the clocks change), the AI log parsers, prices and budgets, agents, the command bar and calculator, shortcuts, window positions, world clock, calls, leftover files, startup items, Tidy Folders and the Converter. Nothing visual has tests yet.

New tests need code that takes plain input and returns plain output. Don't touch `UsageStore.shared` or other singletons there: they read and write your real Daybench data.
