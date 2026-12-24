# Changelog

## Unreleased

**New**
- **Cleaner** replaces the Uninstaller, with five large tabs: remove apps, leftovers, old downloads, large files and memory. It starts pinned to the sidebar
- It finds installers you no longer need, hidden folders that have grown large (AI models, package caches), and the apps using the most memory, with a Quit button. It also shows when a script has left hidden copies of an app running
- Tick several items in any Cleaner list, or all of them, and remove them together
- AI models that Python tools downloaded from Hugging Face are listed one by one, so you can remove the old ones and keep the rest
- The app list shows each app's size, and can be sorted by size or by when you last opened it
- A small mug on the menu bar icon shows that Keep Awake is on

**Better**
- Reminder cards are real Liquid Glass, or solid if you chose Solid surfaces, with clearer buttons. The ring around the picture shows how long the card stays

**Fixed**
- Removing an app could also take the settings of another app with a similar ID, such as Antigravity and Antigravity IDE
- Removing a browser or an editor based on VS Code missed most of its files. Profiles and extensions are listed now, and start unticked
- Storage ticked every app cache and old download for you. Now you choose, and caches of open apps aren't offered
- Health Check could say there was no memory pressure when macOS reported some, and counted helpers that only run when needed as startup items
- Opening an app from AI & Code, or quitting it before removal, could pick a hidden copy started by a script
- Leftovers listed some files that installed apps still use, such as Microsoft's sign-in service and Adobe's updater. It now looks inside every app, and only shows files whose maker still has an app on your Mac
- Old downloads could include files you had opened recently, because macOS doesn't always update the date it relied on
- Large files, here and in Storage, missed AI models and other files that Spotlight doesn't know
- The Wellness page kept redrawing while it was open, which used far more processor time than it should. A stretch you point at now moves for 8 seconds, not for as long as the pointer is there

## 1.1 (2026-12-22)

**New**
- Clipboard history keeps pictures and screenshots too, and pastes them into any app. If you already had history on, switch on **Images too** in Clipboard
- Timesheets can count the meetings in your Mac's calendar. A meeting joins the project named in its title, or the one you choose, and time you also spent working on it counts once
- Daybench tells you when a new version is out. It asks GitHub once a day and sends nothing about you. Switch it off in Settings → About

**Better**
- Sample data fills the whole day at any hour, and no longer mixes in your own water, tools, storage or battery
- Text in a timesheet CSV can't run as a formula in a spreadsheet

## 1.0 (2026-12-22)

First public version.

**Insights**
- Today dial and Week view, with a focus score, deep work and category breakdown
- Four data sources, with a switcher on the page and a saved default
- AI token tracking for Claude Code, Codex, Antigravity and Copilot CLI, with estimated cost
- A daily AI budget with a warning at 80%
- A card when an AI agent has finished and is waiting for you
- AI burn meter with a reset estimate and a runaway-session warning
- Shareable weekly Wrapped card

**Wellbeing**
- Focus sessions, app limits, daily goals and wind-down reminders
- Water, stretch and eye-break reminders, and a stretch coach with an animated figure
- Quiet during calls
- Five generated music tracks

**Toolbox**
- 21 tools, including Windows, Sound, Converter, Startup Items, Timesheets and Health Check
- Paste from clipboard history in any app, on ⌃⌥V
- Uninstaller finds what removed apps left behind, and can remove protected apps with your password
- Command bar on ⌥Space, or keys you choose, with a built-in calculator

**App**
- Five themes, with Crimson as the default
- Liquid Glass or solid surfaces
- Keeps running from the menu bar when the window is closed
