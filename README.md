<p align="center">
  <a href="https://github.com/pandeyAmit4/Daybench/releases/latest/download/Daybench.dmg"><img alt="Download for Mac" height="44" src="https://img.shields.io/badge/Download_for_Mac-E11D48?style=for-the-badge&logo=apple&logoColor=white"></a>
  <br>
  <sub>Free · macOS 26 or later · Apple silicon · <a href="#install">opening it the first time</a></sub>
</p>

<p align="center">
  <img src="docs/images/hero.webp" width="920" alt="Daybench showing a 24-hour dial of the day's screen time, top apps, a focus score and a category breakdown">
</p>

<p align="center">
  <img alt="macOS 26 or later" src="https://img.shields.io/badge/macOS-26%2B-111111?logo=apple">
  <img alt="Apple silicon" src="https://img.shields.io/badge/Apple%20silicon-arm64-111111">
  <img alt="Swift and SwiftUI" src="https://img.shields.io/badge/Swift-SwiftUI-F05138?logo=swift&logoColor=white">
  <img alt="No dependencies" src="https://img.shields.io/badge/dependencies-none-2EA44F">
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/license-MIT-E11D48"></a>
</p>

<p align="center">
  <a href="https://github.com/pandeyAmit4/Daybench/releases/latest/download/Daybench.dmg"><b>Download</b></a> ·
  <a href="#what-it-does">What it does</a> ·
  <a href="#install">Install</a> ·
  <a href="#shortcuts">Shortcuts</a> ·
  <a href="PRIVACY.md">Privacy</a> ·
  <a href="docs/FEATURES.md">All features</a> ·
  <a href="CONTRIBUTING.md">Contribute</a>
</p>

Daybench is a free, native Mac app that shows where your day went and fixes the small things macOS makes harder than they should be. It replaces a drawer of single-purpose menu bar utilities with one calm window. Everything stays on your Mac: no account, no telemetry, no uploads. The one thing it asks the internet by itself is whether there's a new version, and you can switch that off.

*Every screenshot here uses the built-in sample data.*

## What it does

### See where the week went

A 24-hour dial for today and seven days side by side, with a focus score, deep-work streaks and a breakdown by category. Click an app to see only its hours, or a day to open it.

<img src="docs/images/week.webp" alt="Week page: seven stacked bars, one per day, with top apps, a focus score and a category breakdown">

### Know what your AI tools are using

Tokens and estimated cost from Claude Code, Codex, Antigravity and Copilot CLI, read from the logs those tools already keep on your Mac.

- **Your turn:** a card when an agent that worked for a while has finished and is waiting for you.
- **Daily budget:** in tokens or dollars, with a warning at 80%.
- **Burn meter:** tokens per minute, when Claude's 5-hour window should reset, and a warning when a session looks stuck in a loop.

<img src="docs/images/ai-and-code.webp" alt="AI and Code page: tokens and estimated cost today, a seven-day chart, agents waiting for you, and the live burn meter">

### Turn work into a timesheet

Active time, tokens, git commits and meetings per project, with an hourly rate and a CSV export for invoicing. Meetings come from your Mac's calendar, if you want them.

<img src="docs/images/timesheets.webp" alt="Timesheets: hours, tokens, commits and meetings for five projects, with an Export CSV button">

### Run anything from the keyboard

<table>
  <tr>
    <td width="58%"><img src="docs/images/command-bar.webp" alt="Command bar with keep awake typed and matching commands listed"></td>
    <td>
      Press <kbd>⌥</kbd> <kbd>Space</kbd> anywhere and type:
      <br><br>
      <code>keep awake 2h</code><br>
      <code>kill port 3000</code><br>
      <code>focus 40</code><br>
      <code>grab text</code><br>
      <code>left half</code><br>
      <code>18% of 240</code><br><br>
      or the name of any page or tool. Change the keys in Settings → Shortcuts.
    </td>
  </tr>
</table>

### Paste anything you copied

<table>
  <tr>
    <td>
      Press <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>V</kbd> in any app, pick some text or a picture you copied earlier, and it's pasted where you were typing.
      <br><br>
      History is off until you turn it on. It stays on your Mac, and skips anything a password manager marks as private.
    </td>
    <td width="55%"><img src="docs/images/clipboard-bar.webp" alt="Clipboard bar listing recently copied links, a picture, text and a color, each with a quick-paste number"></td>
  </tr>
</table>

### Fix the small stuff

Twenty-one tools, one tile each. Pin the ones you use to the sidebar and the menu bar.

<img src="docs/images/toolbox.webp" alt="Toolbox: a grid of tool tiles in five groups, from everyday tools to system and projects">

| Tool | What it does |
|---|---|
| **Keep Awake** | Stops your Mac sleeping for 15 minutes, until midnight, or until you turn it off |
| **Clipboard** | Searchable history of text and pictures with pins, pasted into any app |
| **Text Grab** | Copies text out of the screen or an image, on device |
| **Color Picker** | Picks any pixel as HEX, RGB, HSL, SwiftUI or Tailwind |
| **Windows** | Moves windows to halves, thirds and corners, or to the next display |
| **Sound** | Switches speakers and microphone, and stops headphones from taking over your mic |
| **Keyboard & Mouse** | Asks for ⌘Q twice, and flips the mouse wheel but not the trackpad |
| **World Clock** | Compares times across cities, and shows good moments to call |
| **Storage** | Shows what's filling the disk and clears it through a review sheet |
| **Uninstaller** | Removes an app with its files, and finds what already-removed apps left behind |
| **Tidy Folders** | Sorts loose files in Downloads or on the Desktop. Shows the plan first, and can undo it |
| **Disks** | Ejects drives, and names the app that's blocking an eject |
| **Converter** | Turns HEIC into JPEG, shrinks images, PDFs and videos, and leaves out location data |
| **Health Check** | One score for storage, memory, CPU, startup items and battery, with fixes |
| **Startup Items** | Lists the helpers that start by themselves, and switches off the ones you don't need |
| **Battery** | Health, cycles, charger, and what's keeping your Mac awake |
| **Quick Fixes** | Restarts Finder or the Dock, flushes DNS, fixes lost sound, and switches hidden settings |
| **System Pulse** | CPU, memory and network now, and what's using them |
| **Network** | Speed and responsiveness test, Wi-Fi signal, local addresses |
| **Ports** | What's listening on each port, from which folder, with a stop button |
| **Timesheets** | Hours, tokens, commits and meetings per project, as a CSV |

### Look after yourself

Water and stretch reminders, 20-20-20 eye breaks, and a coach whose animated figure shows each of 15 stretches. Focus sessions hide distracting apps, and app limits hide an app once its time is up. While you're on a call, all of it waits.

<img src="docs/images/wellness.webp" alt="Wellness page: water tracker, suggested stretch routine and a library of illustrated stretches">

### Make it yours

<table>
  <tr>
    <td width="62%"><img src="docs/images/settings.webp" alt="Settings: five themes, with Crimson selected"></td>
    <td><img src="docs/images/wrapped.webp" alt="Weekly Wrapped card: The Deep Diver, 52 hours 22 minutes, focus score 74"></td>
  </tr>
  <tr>
    <td align="center">Five themes, on Liquid Glass or solid surfaces</td>
    <td align="center">Your week as a card to share</td>
  </tr>
</table>

There's background music too: five tracks generated live on your Mac, with nothing to download.

## Install

You need **macOS 26 or later on Apple silicon**.

1. **[Download Daybench.dmg](https://github.com/pandeyAmit4/Daybench/releases/latest/download/Daybench.dmg)**, open it and drag Daybench onto Applications.
2. Open Daybench. macOS says it can't check it. Click **Done**.
3. Go to System Settings → Privacy & Security, scroll down and click **Open Anyway**.

Step 3 is needed because Daybench isn't notarized by Apple yet, which takes a paid developer account. GitHub builds the download from the code in this repository, and you can check that with `gh attestation verify Daybench.dmg --repo pandeyAmit4/Daybench`.

Daybench tells you when there's a new version, with a link to the download. When you install it, macOS treats it as a new app and forgets the permissions you gave the old one. If one doesn't work after an update, remove Daybench from that list in Privacy & Security and add it again.

### Or build it yourself

This skips the warning and keeps your permissions between updates. You need Apple's command line tools (`xcode-select --install`). There's no Xcode project and no package to fetch, and it takes a couple of minutes.

```bash
git clone https://github.com/pandeyAmit4/Daybench.git
cd Daybench
Tools/make-signing-identity.sh   # once per Mac, see below
./install.sh                     # builds, copies to /Applications and opens it
```

`make-signing-identity.sh` creates a self-signed certificate on your Mac. Without it, macOS sees every rebuild as a new app and forgets the permissions you gave it.

To look around with made-up data, quit Daybench and run:

```bash
open -a Daybench --args --demo
```

### Permissions

On first launch, Daybench lists what it can use and what each permission unlocks. All of them are optional.

| Permission | Unlocks | Without it |
|---|---|---|
| Full Disk Access | Screen Time history from before you installed Daybench | Live tracking from now on |
| Notifications | macOS banners | In-app reminder cards |
| Screen Recording | Selecting an area of the screen in Text Grab | Reading text from an image or the clipboard |
| Accessibility | Pasting from history, moving windows, and the ⌘Q and scroll wheel switches | Picking from history copies it, and you press ⌘V |
| Calendar | Counting your meetings in Timesheets | Timesheets from coding and commits only |

Daybench also **opens at login** from the first launch, so tracking and limits keep working. The same panel has a switch to turn that off, and so does Settings → Permissions. [PRIVACY.md](PRIVACY.md) lists every file it reads and writes.

## Shortcuts

| Keys | Action |
|---|---|
| <kbd>⌥</kbd> <kbd>Space</kbd> | Command bar, from any app |
| <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>V</kbd> | Paste from clipboard history, from any app |
| <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>O</kbd> | Text Grab, from any app |
| <kbd>⌃</kbd> <kbd>⌥</kbd> + arrows, <kbd>↩</kbd>, <kbd>C</kbd> and more | Move windows, once you turn that on in Toolbox → Windows |
| <kbd>⌘</kbd> <kbd>K</kbd> | Command bar, inside Daybench |
| <kbd>⌘</kbd> <kbd>1</kbd> to <kbd>6</kbd> | Today, Week, AI & Code, Focus, Wellness, Toolbox |
| <kbd>⌘</kbd> <kbd>←</kbd> / <kbd>→</kbd> / <kbd>T</kbd> | Previous day, next day, today |
| <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>A</kbd> | Keep the Mac awake |
| <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>V</kbd> | Clipboard history |
| <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>W</kbd> / <kbd>S</kbd> | Log a glass of water, start a stretch |
| <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>Y</kbd> | Your week, wrapped |
| <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>M</kbd> | Play or pause music |
| <kbd>⌘</kbd> <kbd>,</kbd> | Settings |

You can change or turn off every shortcut that works from any app. The others work while Daybench is in front.

## Common questions

**Why does macOS show such a strong warning for Full Disk Access?** It shows the same one for every app. You can skip it: only older history needs it.

**I can't find the menu bar icon.** Open System Settings → Menu Bar → **Menu Bar Controls…** at the bottom and check that Daybench is on. On a MacBook with a notch, macOS hides icons that don't fit; Settings → Appearance has a smaller "Icon only" version.

**Are the token numbers what I'll be billed?** No. They're counts from each tool's own logs, and the cost is what those tokens would cost at public API prices. If you pay for a plan, treat it as a measure of use, not a bill.

**Can I trust the uninstaller?** It shows every file before it moves anything, and items go to the Trash so you can put them back.

## Learn more

- [All features](docs/FEATURES.md), with how each number is worked out
- [Architecture](docs/ARCHITECTURE.md): how the code fits together
- [Privacy](PRIVACY.md) and [Security](SECURITY.md)
- [Roadmap](ROADMAP.md) and [Changelog](CHANGELOG.md)
- [Making a release](docs/RELEASING.md)
- [Contributing](CONTRIBUTING.md): adding a tool takes one registry entry and one view

## License

[MIT](LICENSE). Daybench isn't affiliated with Apple, Anthropic, OpenAI, Google, GitHub or the other makers of the apps it can read or manage. Their names belong to them.
