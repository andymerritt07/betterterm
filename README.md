# BetterTerm

Native macOS SSH client + terminal for network engineers. SwiftUI app around [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm).

- Tabs and split panes; local shell, SSH (runs `/usr/bin/ssh` in a PTY so `~/.ssh/config`, keys and agent work), built-in Telnet, serial console (`/dev/cu.*`)
- Sidebar session manager: nested folders, search, recents, quick connect, import from `~/.ssh/config` and SecureCRT
- Keyword highlighting (IPs, MACs, interfaces, Cisco syslog severities, errors/up/down), editable; SecureCRT keyword sets importable
- 12 color themes with full ANSI palettes; window chrome and highlight colors follow the theme; per-host tab colors; font and cursor settings
- Device tools: capture command output, back up and compare running configs, push config with a review step
- Per-session plain-text logging, broadcast typing, snippets, reconnect (manual or automatic), saved passwords in the Keychain

> **New: ConfigPad, the companion editor.** [ConfigPad](https://github.com/andymerritt07/configpad) is a Mac text editor for network engineers that pairs with BetterTerm. Open a device's running config, command output or a terminal selection in it with one click; compare the running config with the last backup section by section; and send edited config back to a device through BetterTerm's review sheet. On its own it converts MAC addresses to `xx:xx:xx:xx:xx:xx` as you type, shows the vendor when you hover a MAC, and colors configs and syslog.
>
> ```bash
> curl -fsSL https://raw.githubusercontent.com/andymerritt07/configpad/main/install.sh | bash
> ```

**[Read the full help guide →](GUIDE.md)** (also in the app under Help > BetterTerm Help)

## Install or update

Paste into Terminal (Applications > Utilities > Terminal):

```bash
curl -fsSL https://raw.githubusercontent.com/andymerritt07/betterterm/main/install.sh | bash
```

After that, BetterTerm checks for new versions by itself and asks before updating. To add ConfigPad, use the installer line in the box above, or BetterTerm offers to install it the first time a Device command needs it.

## Build

Needs only the Xcode Command Line Tools.

```bash
./build.sh            # builds BetterTerm.app (ad-hoc signed)
./build.sh --install  # also copies it to /Applications
./build.sh --zip      # also makes BetterTerm.zip to share (with INSTALL.txt)
./build.sh --publish  # universal build, released on GitHub; installed copies offer the update
```
