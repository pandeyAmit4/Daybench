# Contributing to Daybench

Thanks for helping. Daybench aims to be the one app people reach for when their Mac does something small and annoying. Each contribution should keep it calm, safe and fast.

## Adding a tool

1. Pick a problem from [ROADMAP.md](ROADMAP.md), or open an issue describing a new one: what annoys people, and how they solve it today.
2. In `Sources/Toolbox/ToolboxCore.swift`, add a case to `ToolID` and its entry in `info`: name, SF Symbol, section, `blurb` (one sentence, plain words), `keywords` (for search) and the view. The Toolbox, sidebar, search, command bar and menu bar all pick it up from there.
3. Build the view in a file under `Sources/Toolbox/`. If the tool can do its job without its page, like Text Grab, set `quick` too.
4. Use the shared pieces so every tool feels the same:
   - `ToolCard`, `InfoRow`, `SwitchRow` and `BigStat` for layout. `glassCard()` and `pillSurface()` follow the person's Liquid Glass or Solid setting, so never draw glass directly. For buttons use `.softButton()` and `.accentButton()`, which are Apple's own `.glass` and `.glassProminent` styles (bordered when Solid is chosen). Page controls go in the window toolbar through `DetailToolbar`, where macOS draws them as Liquid Glass; settings go in `SettingsView`.
   - `Shell.run` for command-line tools, called with an absolute path and run off the main thread
   - `Shell.runAsAdmin` when something truly needs admin rights. macOS draws the password prompt, and Daybench never sees the password.
   - `TrashReviewSheet` for anything that removes files
   - `Toast.shared.show` for short confirmations
5. Optionally, add a live status line for the tile in `ToolboxStore.status`.

## Rules for tools

- **Never delete outright.** Move files to the Trash through `TrashReviewSheet`.
- **Ask before stopping things.** Quitting apps or killing processes needs a clear button, and force-quitting needs a confirmation.
- **Request permissions only when needed.** If a tool needs Accessibility, Screen Recording or Full Disk Access, explain why on its page and request it only when it's first used. Add it to `Permissions.swift` and [PRIVACY.md](PRIVACY.md) too.
- **No private APIs, SMC writes or kernel extensions.**
- **Keep data local.** Anything a tool stores goes in `~/Library/Application Support/Daybench`. Nothing is sent over the network unless the person starts it. The daily version check in `Updates.swift` is the only exception.
- **Don't interrupt calls.** Send reminders through `NudgeCenter.post`, which holds them during a call. Pass `answering: true` only for something the person just asked for.
- **Stay light.** Don't add timers that run while the tool isn't on screen. Don't add decorative animation: moving things behind glass costs battery.

## Writing

Interface text is short, plain and specific. Say what will happen ("Moves 3 items to the Trash"), not how clever it is.

## Building

```bash
./build.sh --fast
```

`--fast` skips optimization and compiles only what changed, so it takes seconds. `./install.sh` makes the optimized build and puts it in `/Applications`. Run `Tools/make-signing-identity.sh` once first, or macOS will forget Daybench's permissions after every build.

Before you open a pull request, run `./test.sh`, check that `./build.sh` has no new warnings, and try your change in both Light and Dark (Settings → Appearance). For screenshots, use sample data:

```bash
open -a Daybench --args --demo
```

[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) explains how the code fits together. By contributing, you agree that your work is released under the [MIT license](LICENSE).
