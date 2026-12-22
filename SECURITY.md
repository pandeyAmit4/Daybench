# Security

## Reporting a problem

Please don't open a public issue for a security problem. Use **Report a vulnerability** on the repository's Security tab, and say what you found, how to reproduce it and what it could lead to.

Only the latest version gets fixes.

## What to know about the design

- **Not sandboxed.** Reading Screen Time history, removing apps and listing ports aren't possible in the App Sandbox. With Full Disk Access, Daybench can read most files in your account, so only run builds you trust.
- **Administrator actions.** Flushing DNS, restarting audio, rebuilding Spotlight and removing a protected app need your password. macOS draws the prompt, and Daybench never sees what you type.
- **Accessibility.** With this permission an app can press keys and see key presses. Daybench uses it to press ⌘V, to move the window you're using, and to notice ⌘Q. The key listener runs only while "Press ⌘Q twice" is on, and keeps nothing. See `Sources/Toolbox/InputTools.swift`.
- **Startup items.** Switching off one that belongs to the whole Mac needs your password. It's switched off in macOS, never deleted.
- **Deleting.** Files go to the Trash after you review them. Nothing is erased directly.
- **Local signing certificate.** `Tools/make-signing-identity.sh` makes a self-signed certificate whose keychain password is in the script. Anything running as you could use it to sign another app as Daybench and inherit the permissions you gave it. It's meant for building on your own Mac. Never publish it, and never ship a release signed with it.
- **Downloads** are built by GitHub Actions from a tagged commit, with a signed record of where they came from. They have no Developer ID signature yet, so macOS can't tell you who made them. Check one with `gh attestation verify Daybench.dmg --repo pandeyAmit4/Daybench`, and only download from this repository.
- **Clipboard history**, pictures included, is stored unencrypted in your Library folder. Only your user account can read it.
- **New versions.** Daybench only accepts a plain version number from GitHub and opens a fixed address for the download. It never downloads or runs anything by itself.
