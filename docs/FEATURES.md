# Features

Everything Daybench does, and how each number is worked out. For the short version, see the [README](../README.md).

## Insights

### Today

The title says what stood out, and how today compares with your usual day **by this time**, so an afternoon isn't measured against whole days. Your usual day is the average of the days with any use in the six before.

- **Dial:** each hour's screen time, colored by category. The thin outline is your usual day. Hover over an hour, or click an app in the list to see only its time.
- **Your day so far:** the day in stretches of one kind of work, with the app you used most in each. Every quarter hour counts toward the category it was mostly spent in, and a single quarter of something else doesn't break a stretch. Exact sessions run underneath.
- **Focus score (0 to 100):** the share of your time spent in focused apps. Each category has a weight: Build, Work and Create count fully, AI 0.9, Browse 0.45, Connect 0.4, Social 0.05 and Play 0. System time is left out. More than 20 app switches an hour lowers the score, by 18% at most.
- **Deep work:** time in Build, Work, Create and AI apps.
- **Longest run:** the longest stretch of deep work, allowing detours under 90 seconds and gaps under 2 minutes.

### Week

A calendar of what you did, with each stretch of work at the time it happened, in half hours. Click a day to open it. Three or more hours in a row that you never used are squeezed together. The week's focus score is weighted by each day's hours, so a short Sunday doesn't count as much as a long Monday.

**What changed** compares each app with the week before, up to the same time of day. macOS keeps about four weeks, so older weeks may have nothing to compare with.

### Data sources

Switch between them at the top of Today and Week. **Save as default** keeps your choice.

| Source | What it is | Good to know |
|---|---|---|
| Automatic | The most complete source available | The usual choice |
| Screen Time | macOS's own app-usage log | Needs Full Disk Access |
| Knowledge store | An older macOS usage database | Can have gaps |
| Biome focus log | Which app was in front | Counts idle time, so totals run high |
| Live tracking | Recorded by Daybench | No permission, starts the day you install |

### AI & Code

Two tabs. **Activity** has tokens, agents and the burn meter. **Tools & Workspaces** has your assistants and editors, how much you use each, and sets of apps to open together.

- **Tokens** by tool, project and model, split into new input, cache reads, cache writes and output. Requests that appear in more than one log are counted once. Covers the last 30 days.
- **Estimated cost:** what those tokens would cost at the public API prices of Anthropic and OpenAI, including cheaper cache reads, long-context rates and fast mode. The prices are in `Sources/TokenCost.swift`, last checked in December 2026. Antigravity and models without a known price are left out, never counted as free. On a subscription it's a measure of use, not your bill.
- **Daily budget:** in dollars or tokens. The suggestions come from your own last two weeks. You get a card at 80% and at 100%, once each a day. Daybench can't stop your AI tools.
- **Your turn:** when Claude Code, Codex or Copilot CLI finishes after working for 2 minutes or more, you get a card. For a chat in the Claude app, clicking it opens that exact chat. For a terminal or editor, with Accessibility enabled Daybench matches the project folder against open window titles to raise the exact window, falling back to the app if none matches. Change the minimum, or turn it off, from the bell on the Agents card.
- **AI burn:** tokens per minute over the last 10 minutes, and which sessions are running. It refreshes every minute while a tool is busy, and every five minutes otherwise.
- **Claude window:** an estimate. It assumes a 5-hour window that opens on the hour of your first request. Daybench can't see Anthropic's own limits, or use on other devices.
- **Runaway warning:** a session that has run for 45 minutes without a 5-minute pause, at 4 or more requests a minute.
- **AI ↔ code loop:** how often you move between an assistant and your editor.
- **Workspaces:** open a set of apps with one click.

| Tool | Read from |
|---|---|
| Claude Code | `~/.claude/projects` |
| Codex | `~/.codex/sessions`, `~/.codex/archived_sessions`. Compressed logs need `zstd` (`brew install zstd`) |
| Antigravity | `~/.gemini/antigravity`, `~/.gemini/antigravity-cli` |
| Copilot CLI | `~/.copilot` |

Cursor, Copilot in VS Code and the Claude chat app don't keep complete token counts on your Mac, so they aren't included.

### Your week, wrapped

A card with your screen time, focus score, longest run, AI tokens and top apps. Copy it, save it as a PNG or share it. App names appear; project names don't.

## Wellbeing

### Focus

- **Focus sessions** of any length. Distracting apps are hidden when you switch to them; choose which kinds behind the **⚙** button.
- **App limits** for one app or a whole category. You get a warning at 80%. When time's up the app is hidden each time it comes to the front, and you can take 15 more minutes. The **…** button changes, pauses or removes a limit, and turns hiding off.
- **Daily goals** for screen time and deep work, a break reminder and a wind-down nudge.
- **Reports:** a day or week as CSV, or a summary to paste into a journal.

### Wellness

- **Water:** click the glass or **Add a glass** to log against a daily goal, with Undo and a 7-day history strip. Reminder schedule, goal and glass size sit behind the **⚙** button.
- **Stretches:** 15 stretches in 5 routines, plus **Where are you tight?** chips to build a targeted reset on the spot, shown by an animated figure in time with the countdown. Reminders follow active time, and five minutes away resets the clock. If the break reminder in Focus is on too, you get one card, not two. The full 15-stretch browser stays tucked behind **Browse 15 stretches**.
- **Eyes:** inline 20-20-20 countdown (20 seconds) right on the Wellness page and inside the eye reminder card, with a soft chime when done.
- **Breathe:** inline 1-minute calm breathing reset (five 4-4-4 cycles: breathe in, hold, breathe out).

Reminders appear as cards with buttons, as macOS banners, or both (configured in Settings → Reminders).

### Quiet during calls

While another app uses your microphone or camera, reminders wait and no app gets hidden, not even one that's over its limit. They arrive a minute after the call ends, with current numbers, and water, stretch and eye reminders come one at a time. Things you ask for, like Text Grab results, still appear.

Dictation and voice recording count as a call too. If you join with your microphone released and your camera off, Daybench can't tell. Turn it off in Settings → Reminders.

### Music

Nebula Drift, Late Keys, Night Bells, Soft Rain and Brown Noise. They're generated as they play, so they never loop and there's nothing to download.

## Toolbox

| Tool | Details |
|---|---|
| **Keep Awake** | 15 minutes to 8 hours, until midnight, or until you turn it off. Can let the screen turn off. A small mug on the menu bar icon shows it's on |
| **Windows** | Halves, thirds, quarters, full, centered, next display, and put it back. Press left, right or center again to step through a half, two thirds and a third. Off until you turn it on. Needs Accessibility |
| **Sound** | Switch output and input, set the volume, and keep your chosen microphone when headphones connect |
| **Keyboard & Mouse** | ⌘Q has to be pressed twice, and the mouse wheel can scroll the other way from the trackpad. Both are off at first. The Magic Mouse counts as a trackpad. Needs Accessibility |
| **World Clock** | Drag along a day to compare another time everywhere, then copy the times. Shows your upcoming calendar meetings with a **Join** button once Calendar is connected. Pin it to see the clocks in the menu bar |
| **Battery** | Charge, health, cycles, temperature, charger, and which apps are stopping sleep |
| **Clipboard** | Text and pictures, with search, filter chips (All, Text, Images, Links, Pinned), one-click **Blur** and **Pin** on copied images, and pins. Off by default. Keeps up to 60 pictures, plus the ones you pin. Skips items marked concealed or transient, ignores chosen apps (password managers and Keychain by default), and can clear unpinned items when your Mac locks or sleeps. See [Paste from history](#paste-from-history) |
| **Screenshots** | Blur or pixelate sensitive details by dragging boxes on a screenshot, or pin a screenshot as a floating always-on-top window while you work (double-click to toggle opacity) |
| **Text Grab** | From a selected area, a copied screenshot or an image file. Uses Apple's Vision on your Mac |
| **Color Picker** | HEX, RGB, HSL, SwiftUI and Tailwind |
| **Storage** | Space by folder, large files, old downloads |
| **Cleaner** | See below |
| **Tidy Folders** | Sorts loose files using your own custom rules first (by name or extension, to a subfolder or any chosen folder), then into Images, Documents, Audio & Video, Installers & Archives and Other. You see the plan first. Folders, new files and unfinished downloads stay put, nothing is overwritten, and you can undo it later |
| **Converter** | Images to JPEG, PNG or HEIC, with a size limit; smaller PDFs; videos to MP4. The original stays, and location and camera details are left out |
| **Startup Items** | Every helper that starts at login or with your Mac, and which ones belong to apps that are gone. It marks those that only run when needed. Switching one off is remembered by macOS and can be undone. Ones for the whole Mac need your password |
| **Disks** | Eject one or all, and see what's using a disk that won't eject |
| **Quick Fixes** | Restart Finder, the Dock or the menu bar; flush DNS; fix lost sound; rebuild Spotlight; hidden Finder, Dock and screenshot settings |
| **System Pulse** | CPU, memory and network with the busiest processes |
| **Network** | macOS's own speed and responsiveness test, Wi-Fi signal, local addresses |
| **Ports** | What's listening, from which folder, with buttons to open or stop it |
| **Timesheets** | See below |
| **Health Check** | See below |

### Cleaner

Five tabs, each showing what it found. Tick several rows, or a whole list with **Select All**, and remove them together from the bar at the bottom. It starts pinned to the sidebar.

**Remove apps** lists your apps with their size, including the files each one keeps (a "…" means those are still being added up). Sort them by size, or by when you last opened them. Pick one and it finds the settings, caches and helpers stored under the app's own ID or name, and shows them all before anything moves. It also knows where the main browsers and editors based on VS Code keep profiles and extensions; those start unticked. A few apps keep files in other places too. Apps from the App Store or an administrator's installer need your password. Daybench says so, and offers to move the app with a macOS password prompt or show it in Finder.

**Leftovers** has these lists:

- *Left behind by apps you've removed:* files named after an app Daybench can't find.
- *Possibly still in use:* files from the maker of an app you still have. Makers share data between their apps, so these are only shown, never removed.
- *Caches of installed apps:* over 20 MB, for apps that aren't running.

It's cautious by design:

- Only files named with an app's ID (`com.maker.app`) are considered, so some leftovers with plain names won't be found.
- Apple's files are never listed, nor is a background job whose program still exists.
- It looks inside every app for extensions and services at any depth, since those keep data under names of their own.
- A lone settings file isn't listed. It takes no space, and may belong to a command-line tool.
- Everything goes to the Trash.

**Old downloads** has two lists:

- *Installers:* disk images, packages and zipped apps in Downloads and on the Desktop. **Select Suggested** ticks one if its app is installed and newer than the download, or if it's a package or zipped app over a month old. An unknown disk image is never suggested, because it could hold your own files.
- *Downloads you never open:* anything else in Downloads not opened for 90 days.

**Large files** has four lists (press **Space** on any row to preview it in Quick Look):

- *Large files:* everything in your home folder over the size you pick. Your Library, and files inside photo, music and video libraries and virtual machines, are left out.
- *Old project folders:* `node_modules`, Rust `target` and Python `.venv`/`venv` folders in projects you haven't touched for at least 30 days (adjustable from 14 to 90 days). Projects with newer changes, or too many files to check, are left out.
- *AI models from Hugging Face:* each model and dataset in `~/.cache/huggingface`, with its size and last known use. macOS doesn't record every use, so the date can be too early. Models can share files; one that another model uses stays. Files left by models that are already gone are listed too.
- *Hidden folders:* other folders over 250 MB that Finder doesn't show, such as downloaded packages. Only folders in `~/.cache` and `~/.npm` can be removed here, because tools can download them again. **Select All** skips caches Daybench doesn't recognize, so look inside those first. The rest can hold settings or history.

**Memory** shows memory pressure and the apps using the most, each with its helpers. Apps over 400 MB that haven't been in front for 45 minutes come first, because they're the easiest to quit. Quit one from the list, or right-click for Force Quit. If a script has started hidden copies of an app, it says so and can quit those too. With hidden copies around, clicking the app's icon may do nothing. It doesn't "free" memory in other ways, because macOS already does that itself.

Moving something to the Trash frees space only once you empty it. Without Full Disk Access, the downloads and large files tabs start looking when you open them.

### Timesheets

Active time joins your AI requests and your git commits into stretches of work. Anything less than 20 minutes apart is one stretch, and each stretch gets 5 minutes added for getting started. It doesn't count reading or coding without AI between commits, so check it before you invoice.

**Meetings** come from the calendars on your Mac, once you click **Add Meetings…**. A meeting counts when it's over, has a time, and either has other people and you didn't decline it, or sits in your own calendar with a video call link. It joins the project whose name is in its title. The others wait under **Which project are these?** until you pick one or leave them out, and Daybench remembers that for the next meeting with the same title. Work and a meeting on the same project at the same time count once.

Commits are the ones made with your own git email. AI activity goes back 30 days, and Daybench says when a range starts earlier than that. The CSV has one row per project per day.

### Health Check

A score out of 100 from storage, memory, busy processes, startup items, time since restart and battery, with a fix where there is one. It also runs once a week and sends you the result.

## Command bar

<kbd>⌥</kbd> <kbd>Space</kbd> from any app, or <kbd>⌘</kbd> <kbd>K</kbd> in Daybench. Your app stays in front while you use it.

| Type | To |
|---|---|
| `keep awake 2h`, `awake 45m` | Keep the Mac awake for that long |
| `focus 40` | Start a 40-minute focus session |
| `kill port 3000` | Stop what's listening on that port |
| `grab text`, `pick a color` | Start that tool |
| `blur a screenshot`, `pin a screenshot` | Capture an area to blur or float on screen (or `pin copied screenshot`) |
| `export settings`, `import settings` | Back up or restore Daybench preferences as JSON |
| `eject all` | Eject every external disk |
| `left half`, `center`, `next display` | Move the window you're using |
| `18% of 240`, `(12+7)*3` | Work it out. <kbd>↩</kbd> copies the answer |
| `120 lb to kg`, `72 f in c`, `24 px to rem` | Convert units offline. <kbd>↩</kbd> copies the answer |
| `clean link` or paste a URL | Strip tracking parameters (`utm_*`, `fbclid`, `gclid`, etc.) and copy the clean link |
| `join` | Open the call link for your next meeting |
| the name of a speaker or microphone | Switch to it |
| `flush dns`, `restart finder` | Run that fix |
| any page or tool name | Open it |

Before you type anything, it shows what you used last.

**Change the keys** in Settings → Shortcuts, along with those for clipboard history, Text Grab and Color Picker: click them, then press the ones you want. Daybench refuses keys macOS already uses, plain letters, and combinations like <kbd>⌘</kbd> <kbd>C</kbd> that other apps need. It can't see what other apps have claimed, so if another launcher opens too, pick different keys. You can also turn the shortcut off; <kbd>⌘</kbd> <kbd>K</kbd> still works inside Daybench.

In many keyboard layouts <kbd>⌥</kbd> <kbd>Space</kbd> types a non-breaking space. While that's the shortcut, it opens the command bar instead.

## Paste from history

<kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>V</kbd> opens what you copied over the app you're in. Type to search, then press <kbd>↩</kbd> to paste, <kbd>⌥</kbd> <kbd>↩</kbd> to only copy, or <kbd>⌘</kbd> <kbd>1</kbd> to <kbd>9</kbd> to paste that one right away. Pasting needs Accessibility. Without it, your pick is copied and you press <kbd>⌘</kbd> <kbd>V</kbd>.

## Apple Shortcuts

Daybench exposes native actions to macOS **Shortcuts** (App Intents): Keep Mac Awake, Let Mac Sleep, Start/End Focus Session, Play/Pause Ambient Music, Log a Glass of Water, Get Today's Screen Time, Join Next Meeting, Tidy Folder (including your custom Tidy rules), Clean Tracking Link, Pin Screenshot and Grab Text from Screen.

## Settings backup

Settings → Data & Access includes **Export…** and **Import…** to back up or move your Daybench preferences (theme, surfaces, pinned tools, shortcuts, focus limits, wellness schedule, custom Tidy rules, world clock cities, workspaces and clipboard privacy settings) as JSON. Clipboard history and usage logs are never exported.

## Active now

When Keep Awake, a focus session, ambient music, active AI agents, pinned screenshots or call quiet mode are running, a compact **Active now** line appears below the page header with one-click jump and stop controls. When nothing is running, it stays hidden.

## New versions

Daybench asks GitHub once a day for the newest version number. When there's a new one, you get one card, and a line at the bottom of the sidebar that opens the download page. It never installs anything by itself. The switch and **Check Now** are in Settings → About.

## Menu bar

Closing the window leaves Daybench in the menu bar without a Dock icon. The panel has today's time, focus sessions, water, stretching, Keep Awake, your AI agents, the burn meter and the tools you pinned. Pinned tools that can do their job on the spot, like Text Grab, do it right there. **Quit** stops everything, including tracking and limits.

## Appearance

The sidebar closes by itself when the window gets small, and comes back when it grows. The button at the top left, or **View → Show Sidebar**, opens it at any size. If you hide it yourself in a large window, it stays hidden.

Daybench matches your Mac: light when it's light, dark when it's dark, in plain grays with one blue. You can also keep it always light or always dark, or pick **Crimson** or **Eclipse**, two dark themes with a night sky behind the pages. The category colors in Light and Dark were chosen by measuring them, so people with color blindness can tell them apart too.

Surfaces can be Liquid Glass or solid, and automatically switch to solid when macOS **Reduce Transparency** is enabled, with crisper text and borders when **Increase Contrast** is on. In Light and Dark, cards are always solid, and glass is for the toolbar, main buttons and reminders. The skies are still pictures, to save battery: Today and Week show them in full, and every other page dims them, so names and numbers stay easy to read. Buttons that move files to the Trash are deep red with a trash icon in every theme.
