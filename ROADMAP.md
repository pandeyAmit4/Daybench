# Daybench roadmap

Daybench should become one calm place for the small, everyday Mac annoyances that people usually solve with a pile of separate menu-bar utilities. This file records what people struggle with, what Daybench already covers and what comes next.

## Principles

- **Calm by default.** Each tool is a tile in the Toolbox, so the main window stays clean however many tools are added. A tool shows its controls only once you open it.
- **Permissions are optional and explained.** A setup panel lists each one with what it unlocks. macOS prompts appear only when you ask for them there or use the feature that needs them.
- **Never delete directly.** Anything that removes files goes through one shared "review, then move to Trash" sheet, so every action can be undone from the Trash.
- **No private APIs.** Screen Time history comes from macOS log files whose format is undocumented, read-only. No kernel extensions, no SMC writes, no private frameworks. When macOS already has a feature, Daybench links to it instead of rebuilding it (for example the Battery Charge Limit added in macOS 26.4).
- **Local only.** Nothing about you leaves the Mac. The daily check for a new version sends no data and can be switched off. Clipboard history, usage data and settings stay in `~/Library/Application Support/Daybench`.

## What people struggle with

This list was put together in December 2026 from r/mac, r/MacOS and r/macapps threads, Apple Community threads, "must-have Mac utility" lists (9to5Mac, Labnol, MacMost) and the most popular small utilities. It is ranked roughly by how common each problem is.

| # | Problem | People use today | Daybench |
|---|---|---|---|
| 1 | Mac sleeps during a download, a presentation or a long build | Amphetamine, KeepingYouAwake | ✅ Keep Awake |
| 2 | No clipboard history | Maccy, Paste, Raycast | ✅ Clipboard |
| 3 | Snapping windows with the keyboard | Rectangle, Magnet | ✅ Windows |
| 4 | "Disk full", and no idea what is using the space | DaisyDisk, GrandPerspective | ✅ Storage |
| 5 | Uninstalled apps leave junk behind | AppCleaner | ✅ Cleaner, including apps already removed |
| 6 | CPU, memory and network at a glance | Stats, iStat Menus | ✅ System Pulse |
| 7 | Battery health and cycle count | coconutBattery | ✅ Battery |
| 8 | Mac won't sleep, battery drains overnight | Terminal (`pmset`) | ✅ Battery (sleep blockers) |
| 9 | "The disk wasn't ejected because it's in use" | Terminal (`lsof`) | ✅ Disks |
| 10 | Converting HEIC, resizing images, shrinking PDFs | Permute, ImageOptim | ✅ Converter |
| 11 | Copying text out of an image or the screen | TextSniper | ✅ Text Grab |
| 12 | Calendar and time zones in the menu bar | Itsycal, Dato | ✅ World Clock, with your next meetings and a Join button |
| 13 | Switching audio output, connecting AirPods | SoundSource, ToothFairy | ✅ Sound. Connecting AirPods stays in Control Center |
| 14 | Separate scroll direction for mouse and trackpad | Scroll Reverser, Mos | ✅ Keyboard & Mouse |
| 15 | "Is my internet slow?" | Speedtest | ✅ Network |
| 16 | Wi-Fi or DNS acting up | Terminal | ✅ Quick Fixes (flush DNS) |
| 17 | Hidden files, path bar, desktop icons, Dock tweaks | TinkerTool, One Switch | ✅ Quick Fixes |
| 18 | "Port 3000 already in use", stuck processes | Terminal (`lsof`, `kill`) | ✅ Ports |
| 19 | Too many login items and background agents | LaunchControl, CleanMyMac | ✅ Startup Items |
| 20 | Messy Downloads folder | Hazel | ✅ Tidy Folders (your own rules, and it shows the plan first) |
| 21 | Quitting an app by accident with ⌘Q | SlowQuit | ✅ Keyboard & Mouse |
| 22 | External monitor brightness | MonitorControl | ⏸ Software dimming only (DDC needs private APIs) |
| 23 | Focus and break timers | Pomodoro apps, Time Out | ✅ Focus + Wellness |
| 24 | Color picker | ColorSlurp | ✅ Color Picker |
| 25 | Too many menu bar icons behind the notch | Bartender, Ice | ⏸ Fragile on macOS 26; revisit later |
| 26 | Hiding private details in a screenshot, or keeping one in view | CleanShot X, Shottr | ✅ Screenshots |
| 27 | Hunting for the link when a call starts | MeetingBar, Dato | ✅ Join, in the menu bar and command bar |
| 28 | Old projects full of `node_modules` and build files | npkill, Terminal | ✅ Cleaner |

## Out of scope

- **Writing SMC values** (charge limits below 80 %, fan control): needs private interfaces. macOS 26.4 has a built-in charge limit, so Daybench links to it.
- **DDC monitor brightness on Apple silicon**: needs private APIs.
- **"RAM cleaners" and one-click "clean everything" buttons**: they do little, and Apple warns against them. Daybench lists specific leftovers and large app caches for you to review instead.
- **Disabling sleep with the lid closed**: a heat risk.
- **A full Spotlight or Raycast replacement**: too large. The command bar runs Daybench's own tools.

## Next up

1. A notarized download, so it opens without a warning and keeps its permissions between updates. `release.sh` is ready; it needs a paid Apple Developer account.
2. Tidying on a schedule. Until then, the **Tidy Folder** action in Apple's Shortcuts app can do it.
3. Translations.
