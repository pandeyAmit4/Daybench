# Privacy

Daybench has no server, no account, no analytics and no crash reporting. What it learns about your Mac stays on your Mac.

## Network

Daybench opens one connection by itself: once a day it asks GitHub for the newest Daybench version number (`api.github.com/repos/pandeyAmit4/Daybench/releases/latest`). The request says "Daybench" and nothing about you, your Mac or your version. Like any website, GitHub sees your IP address. Daybench never downloads or installs an update by itself. Turn the check off in Settings → About.

Everything else that uses the network, you start yourself:

- The **Network** tool runs macOS's `networkQuality`, which talks to Apple's test servers.
- **Download…** and **See what's new** open the GitHub page in your browser.
- **Join** opens your meeting's own link, and only if it goes to Zoom, Google Meet, Teams, Webex, Whereby or FaceTime.
- The **Ports** tool can open `http://localhost:<port>` in your browser.

## What it reads

| Data | Where | Needs |
|---|---|---|
| App usage from now on | Which app is in front, from macOS | Nothing |
| Screen Time history | `~/Library/Biome/streams/restricted/` (`ScreenTime.AppUsage`, `App.InFocus`), `~/Library/Application Support/Knowledge/knowledgeC.db`, and Screen Time's own store where macOS allows it | Full Disk Access |
| AI token counts | `~/.claude/projects`, `~/.codex/sessions` and `archived_sessions`, `~/.copilot`, `~/.gemini/antigravity` and `antigravity-cli` | Nothing |
| Claude plan percentages | `~/Library/Application Support/Claude/plan-usage-history.json` | Nothing |
| Git commits, for Timesheets | `git log` in your project folders, filtered to your own email | Nothing |
| Leftover files, for Cleaner | Names and sizes in `~/Library`, and the IDs of the apps on your Mac | Full Disk Access for some folders |
| Large files and old project folders, for Cleaner and Storage | Names, sizes and dates of files in your home folder. Never what's in them | Nothing |
| When an AI agent finished its turn | The last part of the same AI logs, as they change | Nothing |
| Startup items | `~/Library/LaunchAgents`, `/Library/LaunchAgents` and `/Library/LaunchDaemons` | Nothing |
| Key presses, only while "Press ⌘Q twice" is on | Daybench checks each one for ⌘Q and lets the rest through. Nothing is kept | Accessibility |
| Scroll events, only while the wheel switch is on | Daybench turns the wheel's direction around | Accessibility |
| The position of the window you're using, when you move it | macOS | Accessibility |
| Clipboard, if you turn history on | The system clipboard: text and, unless you switch them off, pictures | Nothing |
| Meetings, once you connect your calendar | The next 24 hours for the Join button, and past ones if you add them to Timesheets: titles, times and whether you're taking part, from the calendars on your Mac. Daybench checks the link, place and notes of an event only for a video call address. It never adds or changes events | Calendar |
| Whether another app is using the microphone or a camera, for "Quiet during calls" | macOS's on/off state. Daybench never listens or looks | Nothing |
| Screen area, when you use Text Grab or Screenshots | The area you select | Screen Recording |
| Window titles and folders of your terminals and editors, when you click a card saying an AI tool is done | macOS. Used once to find the right window, and not kept | Accessibility |

The AI logs also contain your conversations. Daybench reads those files to find the usage records and keeps only counts, times, model names and project folder names. To see whether an agent is waiting, it also checks what kind of entry came last and whether you interrupted it. It doesn't store or show prompts or replies.

## What it stores

Everything is in `~/Library/Application Support/Daybench/`, plus preferences under `app.daybench.mac`. The preferences also hold what Tidy Folders moved last, so it can undo it, and which project you chose for a meeting. That is kept under a fingerprint of the title, not the title itself. Meetings are read again each time and never stored. Screenshots you blur or pin stay in memory until you close them or quit; the capture passes through a temporary file that's deleted straight away.

| File | Contents |
|---|---|
| `Live/` | App usage recorded by Daybench, one file per day, plus `pending.json` for the app in use right now |
| `token-cache.json` | Token counts from the last 30 days |
| `clipboard.json` | Clipboard history, only if you turned it on. **Not encrypted** |
| `clipboard-images/` | Pictures in that history, at most 60 plus the ones you pin. **Not encrypted**. Each is deleted when its item goes |
| `diagnostics.json`, `statusitem.txt` | Which data sources worked, and where the menu bar icon is |
| `Signing/` | The local signing certificate, if you built from source |

Clipboard history skips items that are marked as private, and anything you copy in an app on its ignore list. Common password managers and Keychain are on that list from the start, and you can add others under Clipboard → Privacy. Daybench goes by the app in front when it notices the copy, so if you switch apps very quickly, something can still end up in the history. You can also have it cleared, except for pinned items, when your Mac locks or sleeps.

## What can leave your Mac

Only what you send. That's a CSV you export, a summary you copy, a Wrapped card you share, a screenshot you copy or save, or a settings file you export. Wrapped cards include app names, never project names. Timesheet CSVs include project names, commit messages and the titles of the meetings you counted. A settings file holds your preferences, including Tidy rules, app limits, workspaces, your hourly rate and the names of projects you hid, but never clipboard history or usage.

## Removing it

Quit Daybench, move it to the Trash, then delete `~/Library/Application Support/Daybench`. To clear its preferences as well:

```bash
defaults delete app.daybench.mac
```
