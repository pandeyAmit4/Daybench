# Changelog

## 1.3 (2026-12-28)

**New**
- **A new look**: plain grays and one blue, light or dark to match your Mac. The category colors can be told apart by people with color blindness, and text on buttons is easier to read. If you picked Crimson or Eclipse, you keep it; Aurora, Nebula and Daylight are gone, and turn into Dark or Light
- **Today** opens with what stood out and how the day compares with your usual one by this time. A timeline shows the day in stretches of work, and the larger dial carries an outline of your usual day
- **Week** is a calendar of what you actually did, with what changed since the week before

**Better**
- **Focus** fits on one screen: settings you change once are behind a gear, and each limit has one menu
- **AI & Code** has two tabs, Activity and Tools & Workspaces
- **Active now** is a plain line of chips instead of a card, and leaves out the agents on AI & Code, which lists them itself
- The sidebar closes by itself when the window gets small and comes back when it grows, unless you hid it yourself. **View → Hide Sidebar** and the button at the top still work at any size
- **Cleaner** comes first among the file tools, the main buttons on Wellness share one color, and Export CSV sits at the right in Timesheets
- **Cleaner → Memory** lists apps that are open but not used for a while first. This was on AI & Code, and only covered AI and developer apps
- In Crimson and Eclipse, the sky is much quieter on every page except Today and Week, so no star shines through file names and numbers
- Card titles are in normal letters instead of spaced capitals, and score rings are one color
- The data source on Today and Week is one menu instead of five buttons, with a short note on each source
- The button at the bottom of the sidebar says **Settings**, with the connection status underneath
- **Move to Trash** is deep red with a trash icon in every theme, so it doesn't look like an ordinary button

**Fixed**
- The menu bar panel had shrunk to its bottom row, with only Open Daybench and Quit in it
- In a small window, pages and the weekly recap were cut off on both sides. They now fit from the smallest size up
- Today compared your screen time so far with whole days, so every afternoon looked quiet
- After changing the theme, the sidebar no longer slides up under the window buttons

## 1.2 (2026-12-28)

**New**
- **Cleaner** replaces the Uninstaller, with five large tabs: remove apps, leftovers, old downloads, large files and memory. It starts pinned to the sidebar
- It finds installers you no longer need, hidden folders that have grown large (AI models, package caches), and the apps using the most memory, with a Quit button. It also shows when a script has left hidden copies of an app running
- Tick several items in any Cleaner list, or all of them, and remove them together
- AI models that Python tools downloaded from Hugging Face are listed one by one, so you can remove the old ones and keep the rest
- The app list shows each app's size, and can be sorted by size or by when you last opened it
- A small mug on the menu bar icon shows that Keep Awake is on
- Clipboard privacy controls: ignore copies from chosen apps (password managers and Keychain are ignored by default) and optionally clear unpinned items when the Mac locks or sleeps
- Next meeting with a one-click **Join** button in the menu bar panel, World Clock and the command bar (once Calendar is connected)
- **Old project folders** in Cleaner → Large files finds stale `node_modules`, Rust `target` and Python virtual environments in projects you haven't touched lately
- Press **Space** in the Cleaner to Quick Look any file or folder before removing it
- Filter chips in Clipboard and the floating clipboard bar (All, Text, Images, Links, Pinned)
- Unit conversions (`120 lb to kg`, `72 f in c`, `24 px to rem`) and link tracking cleanup (`clean link` or pasting a URL) in the command bar
- **Apple Shortcuts** support via App Intents: Keep Awake, Focus sessions, ambient music, water logging, Tidy Folders, next meeting join, link cleaning, screenshot pin, Text Grab and today's Screen Time summary
- **Screenshots** tool (blur and pin only): drag boxes to blur or pixelate sensitive details, or pin any screenshot as a floating window on screen (also reachable from Clipboard image rows and optional global shortcuts)
- **Your own Tidy rules** in Tidy Folders: match loose files by name or extension and route them to a subfolder or any chosen folder on your Mac, with full undo
- **Settings export & import** in Settings → Data & Access (and the command bar) to back up or move themes, shortcuts, limits, Tidy rules and preferences without exporting clipboard history or usage logs
- **Active now** strip below the page header showing live running items (Keep Awake, Focus session, ambient music, active AI agents, pinned screenshots, call quiet mode) with one-click stop controls

**Better**
- **Wellness** tab is cleaner and more interactive: reminder intervals, goals and glass size now live behind a **⚙** button on each card; the stretch library sits behind **Browse 15 stretches**; the water glass is clickable (with Undo right beside it); **Where are you tight?** chips build a targeted stretch routine with its exact duration; 20-20-20 eye rests run inline for 20 seconds both on the Wellness page and right inside eye reminder cards; and a 1-minute **Calm breathing** (4-4-4) reset sits alongside Eyes
- New users (and anyone who hasn't connected Full Disk Access yet) now start in the **Toolbox**, where tools work right away without needing permissions first
- The main window can now shrink down to 700 px wide (small enough to snap to half a 13" or 14" MacBook screen), and the menu bar panel scrolls smoothly with Open Daybench and Quit pinned at the bottom
- Clicking a finished terminal agent card matches the project folder against open terminal and editor window titles (with Accessibility) to raise the exact window
- Honors macOS **Reduce Transparency** (automatically switching to solid surfaces) and **Increase Contrast** (crisper text and borders)
- When Claude is done, the card opens that exact chat in the Claude app, whether you click the button, the card or the macOS banner
- **Clear…** in Storage opens right away, even when the folder is large
- Sizes in the Cleaner's app list include the files each app keeps, so they match the total you see when you pick one
- Much less work in the background: only AI logs that changed are read, older Screen Time files are read once, timers slow down when no window can be seen, and pages aren't redrawn while they're hidden
- Reminder cards are real Liquid Glass, or solid if you chose Solid surfaces, with clearer buttons. The ring around the picture shows how long the card stays

**Fixed**
- Clicking the "Claude is done" card opened Daybench, and its button often did nothing
- When the same AI request was logged under two projects, it could switch between them at each refresh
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
