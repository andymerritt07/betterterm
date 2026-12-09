# BetterTerm Help Guide

BetterTerm is an SSH client and terminal for the Mac, built for network work. It puts tabs and split panes in one window and keeps your saved hosts in a sidebar of folders. It covers SSH, Telnet and serial console, one-click session logging, colored keywords, ready-made command snippets for Cisco switches and wireless controllers, typing into several sessions at once, and device tools that capture, back up, compare and push configs together with the ConfigPad editor.

**Contents**

1. [Installing and updating](#1-installing-and-updating)
2. [The window at a glance](#2-the-window-at-a-glance)
3. [Connecting](#3-connecting)
4. [Saved hosts and folders](#4-saved-hosts-and-folders)
5. [Tabs and split panes](#5-tabs-and-split-panes)
6. [Snippets (saved commands)](#6-snippets-saved-commands)
7. [Broadcast typing](#7-broadcast-typing)
8. [Logging sessions to a file](#8-logging-sessions-to-a-file)
9. [Working with live devices and ConfigPad](#9-working-with-live-devices-and-configpad)
10. [Serial console](#10-serial-console)
11. [Saved passwords](#11-saved-passwords)
12. [Moving from SecureCRT or ~/.ssh/config](#12-moving-from-securecrt-or-sshconfig)
13. [Look and feel: themes, fonts, keyword colors](#13-look-and-feel-themes-fonts-keyword-colors)
14. [Settings reference](#14-settings-reference)
15. [Keyboard shortcuts](#15-keyboard-shortcuts)
16. [Troubleshooting](#16-troubleshooting)
17. [Where your data is kept](#17-where-your-data-is-kept)

---

## 1. Installing and updating

**Install or update** by opening Terminal (Applications > Utilities > Terminal), pasting this line, and pressing Return:

```bash
curl -fsSL https://raw.githubusercontent.com/andymerritt07/betterterm/main/install.sh | bash
```

The command downloads the latest version, checks it, quits BetterTerm if it's running, puts the new copy in Applications, and opens it. It asks for your Mac password only if your account can't write to the Applications folder.

**Install by hand:** download `BetterTerm.zip` from the [latest release](https://github.com/andymerritt07/betterterm/releases/latest), unzip it, and open it.

- If you open BetterTerm straight from Downloads, it offers **Install & Relaunch**. That copies it into Applications so it can keep itself up to date.
- The first time, macOS may refuse to open it because it isn't from the App Store. Fix that either way:
  - Run `xattr -dr com.apple.quarantine /Applications/BetterTerm.app` in Terminal.
  - Or go to System Settings > Privacy & Security and click **Open Anyway**.

**Automatic updates:**

- **When it checks:** BetterTerm checks for a new version a few seconds after it opens, every 2 hours, and when you come back to it, at most every 15 minutes.
- **The prompt:** when a newer version exists, it shows *"A new version of BetterTerm is available"* with what's new.
  - **Update & Relaunch** installs it. BetterTerm quits and reopens. Your hosts, passwords, snippets and settings are kept.
  - **Later** stops reminding you about that version. A newer one will still be offered.
- **Check now:** choose **BetterTerm > Check for Updates…** at any time.

**Local network permission:** the first time you connect to a device on your network, macOS asks *"BetterTerm would like to find and connect to devices on your local network."* Click **Allow**. Without it, connections fail with "No route to host". You can change this later in System Settings > Privacy & Security > Local Network.

---

## 2. The window at a glance

From top to bottom:

| Area | What it's for |
|---|---|
| **Toolbar** | Sidebar, New Tab ▾, Quick Connect box, Split Right, Split Down, Reconnect, Log to File, Broadcast ▾, Snippets, ConfigPad, Theme ▾, Settings |
| **Sidebar** (left) | **Sessions** (saved hosts, folders, recent connections) and **Snippets** (saved commands) |
| **Tab strip** | One tab per session. A colored dot shows its state. Click **+** for a new local shell |
| **Terminal** | The session itself. A tab can hold several panes |
| **Status bar** | The focused session's state, type, address and size (columns×rows), the log file if logging, broadcast status, and the number of tabs |

**Status dots** (in tabs, pane headers and the status bar):

- 🟢 **Green:** connected
- 🟡 **Yellow:** connecting
- ⚪ **Gray:** ended
- 🔴 **Red:** failed

When there are no tabs, the window shows **New Local Shell**, **Serial Console…** and **Add Saved Host…** buttons. BetterTerm opens a local shell tab automatically when it starts.

Messages from BetterTerm itself appear in the terminal in gray, starting with **[BetterTerm]**, for example "Connecting to…" or "Disconnected". They are only shown to you and never sent to the device.

---

## 3. Connecting

### Quick Connect

Click the **Quick connect** box in the toolbar (or press **⌘L**), type an address, and press **Return** or click **Connect**. Quick Connect always opens an **SSH** session. These forms all work:

| You type | Result |
|---|---|
| `sw1` | SSH to sw1 with your Mac username |
| `admin@10.1.1.1` | SSH as admin |
| `admin@10.1.1.1:2222` | SSH as admin on port 2222 |
| `10.1.1.1:2222` | SSH on port 2222 |
| `ssh -p 2222 -l admin sw1` | A pasted ssh command works too (`-p` and `-l` are understood) |
| `[2001:db8::1]:22` or a plain IPv6 address | IPv6 |

If the address matches a saved host (same address and port, and the same username or none typed), BetterTerm opens **that saved host**, so its saved password, "Older device" setting and other options apply.

To reach a Telnet or serial device, save it as a host (see [section 4](#4-saved-hosts-and-folders)) or use **Serial Console** ([section 10](#10-serial-console)).

### Opening a saved host

- **Double-click** it in the sidebar, or select it and press **Return**, or click **Connect** at the bottom of the sidebar.
- Right-click it for **Connect in New Tab**, **Connect in Split Right** or **Connect in Split Down**.

### Reconnecting

When a session ends, the terminal shows *"Press Enter to reconnect, or close the tab."*

- **Press Return** in that tab, or click **Reconnect** in the toolbar, or press **⌘R**.
- Reconnecting a logged session keeps writing to the same log file.

**Automatic reconnect:** edit a host and switch on **Reconnect automatically if the connection drops**.

- **Wait time:** if the connection drops unexpectedly, BetterTerm waits 5 seconds and tries again. Each try waits longer, up to 30 seconds, for up to 50 tries.
- **Countdown:** it shows in the corner of the pane.
- **Esc** cancels the retries. **Return** reconnects right away.

### Older switches and controllers

Old IOS switches and older wireless controllers often only speak old SSH algorithms. You then get *"Unable to negotiate … no matching key exchange method found"*.

- **Automatic fix:** BetterTerm notices this, turns on **Older device** for that host, saves the setting, and tries again by itself. You'll see *"This device only supports older SSH algorithms… retrying"*.
- **Manual setting:** you can also tick **Older device** when you create or edit a host.

### How SSH works in BetterTerm

BetterTerm runs the Mac's own `ssh` program inside the terminal.

- **Your existing setup works as is:** your SSH keys, `~/.ssh/config`, ssh-agent, and "known hosts" prompts all behave as they do in Terminal.
- **Keepalives:** it sends a keepalive every 30 seconds, so idle sessions don't silently drop.
- **Telnet** is built in, because macOS no longer includes a telnet program.

---

## 4. Saved hosts and folders

### Adding a host

Click **New Host** at the bottom of the sidebar, or press **⌘⇧N**, or use **New Tab ▾ > New Saved Host…**. The host editor has these parts:

**General:**

- **Name** is how it's shown in the sidebar, for example "Core Switch 1". If you leave it blank, the address is used.
- **Folder** puts the host in a folder. Use `/` for folders inside folders, e.g. `Hospital / IDF-2`.
- **Tab color** gives every tab for this host a colored stripe, for example red for production gear. It also tints the host's icon in the sidebar.
- **Connection type** is one of SSH, Telnet, Serial console or Local shell.

**SSH:**

- **Host name or IP**, **Port** (22) and **Username**.
- **Save password in Keychain** makes BetterTerm type the password for you at the password prompt. See [section 11](#11-saved-passwords).
- **Older device:** allows the legacy algorithms that old IOS and WLCs need.
- **Extra ssh options** are passed straight to ssh, for example `-o ProxyJump=jumphost` to go through a jump host, or `-i ~/.ssh/lab_key` to use a particular key.

**Telnet:**

- **Host name or IP**, **Port** (23) and **Username** (the username is only for your reference).
- Saved passwords work for Telnet too.
- An orange warning reminds you that Telnet is not encrypted.

**Serial:**

- Choose the **Port** and **Speed (baud)**. Click **Refresh ports** after plugging in a cable.

**Options:**

- **Log this session to a file automatically:** starts logging every time you connect.
- **Reconnect automatically if the connection drops:** see [section 3](#reconnecting).
- **Notes:** anything you like. Notes are searchable.

When you're done:

- **Save** keeps the host.
- **Save & Connect** keeps it and opens it; pressing Return does the same.
- **Cancel** or Esc closes the editor without saving.

### The Sessions sidebar

- **Search hosts:** type in the box at the top to search by name, address, username, folder or notes.
- **SecureCRT banner:** if SecureCRT is on your Mac and you haven't imported yet, a banner offers **Import SecureCRT Sessions**. See [section 12](#12-moving-from-securecrt-or-sshconfig).
- **Recent:** shows your last 6 connections and how long ago you used them.
- **Saved Sessions:** your folders and hosts, sorted by name. Each folder shows how many hosts it holds, counting its subfolders.
  - BetterTerm remembers which folders you had open.
- **Icons on a host:** a 🔴 record icon means the host logs automatically. A 🔑 key means a password is saved in the Keychain.

**Right-click a host:**

- **Connect in New Tab**, **Connect in Split Right**, **Connect in Split Down**
- **Edit…**
- **Duplicate** makes a copy named "… copy". The saved password is not copied.
- **Delete** removes the host and its saved password, after asking you.

**Right-click a recent connection that isn't saved:** **Save as Host…** or **Remove from Recent**.

**Right-click a folder:**

- **Folder Color** gives the folder a color.
  - Subfolders use their parent's color unless you give them their own.
  - **Clear Colors of Subfolders** resets subfolders so they follow the parent again.
- **New Host in "folder"…** adds a host straight into that folder.

**The More menu** at the bottom of the sidebar has:

- **Import from SecureCRT**
- **Import from ~/.ssh/config**
- **Serial Console…**
- **Collapse All Folders**
- **Clear Recent**

> Tip: folders are created by typing a folder name on a host. To rename or remove a folder, change the **Folder** field on the hosts inside it.

---

## 5. Tabs and split panes

**Tabs:**

- **⌘T** or **+** opens a new local shell tab.
- **⌘⇧]** and **⌘⇧[** move to the next and previous tab.
- **Right-click a tab** for **Duplicate Tab** (a new connection to the same host), **Reconnect** or **Close Tab**.
- A tab that holds several panes shows how many. A red record icon means it's logging.

**Split panes:**

- **Split Right** (**⌘D**) or **Split Down** (**⌘⇧D**) opens a second connection to the same host next to, or under, the one you're in.
  - From a local shell, it opens another local shell.
  - You can keep splitting panes in either direction.
- Click a pane to make it the active one. The toolbar buttons, menus and status bar always act on the active pane.
- With more than one pane, each pane gets a small title bar with its status and a **×** to close it.

**Closing:**

- **⌘W** closes the active pane.
- **⌘⇧W** closes the whole tab.
- If a session is still connected, BetterTerm asks *"Disconnect from …?"* first. Local shells close without asking. You can turn the question off in Settings > General.

**Inside the terminal:**

- **Right-click menu:** Copy, Paste, Select All, **Send Snippet ▸**, Clear Scrollback, Start/Stop Logging, Reconnect, and Send Break (serial only).
- **⌘K** clears the scrollback and redraws the prompt.
- **⌘+**, **⌘-** and **⌘0** make the text bigger, smaller, or back to normal (13 pt).
- Clicking a web link opens it in your browser.

---

## 6. Snippets (saved commands)

Snippets are commands you send with one click, so you don't have to type `show ap summary` for the hundredth time.

**To open them,** click **Snippets** in the toolbar, or choose **View > Show Snippets**.

**To send one:**

- Click ▶ next to a snippet, or double-click it, or right-click it and choose **Send**.
- Or right-click inside the terminal and choose **Send Snippet ▸**.

What happens when you send:

- The snippet goes to the **active session**, followed by Return.
- If broadcast is on, it goes to every broadcast target instead.
- A snippet can hold several commands, one per line. Each line is sent as its own command.

### Built-in snippets

BetterTerm comes with ready-made sets. Snippets marked **(edit …)** contain a placeholder, such as `aaaa.bbbb.cccc`, `GigabitEthernet1/0/1`, `AP-NAME` or `SSID-NAME`. Duplicate and edit them, or fix the placeholder at the prompt before pressing Return.

The **Cisco 9800** wireless controller is the preferred platform. Its folders are listed first and are the most complete. The older **AireOS** set is kept for legacy controllers and starts folded up.

| Folder | What's in it |
|---|---|
| **Cisco – Basics** | No paging (`terminal length 0`), version/uptime, running config, save config, inventory/serials, clock & NTP, last 50 log lines, CPU, memory, environment/power, logged-in users |
| **Cisco – Interfaces** | Interface status, err-disabled ports, IP interface brief, descriptions, errors, trunks, optics, PoE, port-channels |
| **Cisco – Switching** | VLANs, MAC table, spanning tree (summary, root & blocked, per port, topology changes), CDP/LLDP neighbors, stack members, interface detail and config (edit port), port counters, 802.1X/MAB sessions and per-port detail, device-tracking table, DHCP snooping, port security, err-disable recovery, storm control, UDLD, IGMP snooping groups, VTP status, PoE per port, MAC count per VLAN |
| **Cisco – Catalyst 9000** | Stack ports, StackWise Virtual, redundancy (stack/SVL), installed software, boot settings, licenses, CPU/memory/temps (`show platform resources`), TCAM usage |
| **Cisco – Routing** | Routing table, ARP, OSPF/BGP/EIGRP neighbors, HSRP/VRRP, ACLs, DHCP snooping bindings |
| **Wireless – 9800 WLC** | Controller summary, AP summary/uptime/CDP, client summary and detail (edit MAC), clients on one AP (edit name), AP config and tags (edit name), WLANs and WLAN detail (edit SSID), RF summaries and channel/power for 2.4/5/6 GHz, RRM groups, rogue APs, policy/site/RF tags, policy profiles, AP join profiles, RF profiles, AP join stats, AP image pre-download, mobility peers, country codes, HA (redundancy and chassis), installed software, client stats |
| **Wireless – 9800 WLC Troubleshooting** | Rogue clients, client trace to a file (edit MAC), radioactive trace (edit MAC), deauthenticate a client (edit MAC), reboot an AP (edit name) |
| **Wireless – AireOS WLC (legacy)** | No paging, AP/client/WLAN summaries, client detail, radio summaries, system info, message log |
| **Wireless – Cisco AP (CLI)** | Commands to run on an AP's own console: config, join status, radio clients, controller IP |
| **Troubleshooting** | Ping ×100, traceroute, find a MAC, find an IP in ARP, clear counters, tech-support to flash |
| **Mac / Linux** | For local shells: your IP addresses, Wi-Fi info, default gateway, DNS servers, ping the gateway, listening ports, serial ports |

> ⚠️ A few snippets change things on the device: **Save config**, **Clear counters**, **Deauthenticate client** and **Reboot an AP**. Read them before you click.

### Making your own

**To create a snippet,** click **New Snippet** at the bottom of the Snippets page. Then:

- **Name:** what's shown in the list.
- **Folder:** groups it with others. Snippets without a folder appear under **General**.
- **Commands:** one per line; each line is sent followed by Return.

**Right-click a snippet** to **Edit…**, **Duplicate** or **Delete** it. Delete happens straight away, without asking.

**Getting built-ins back:** **Add Built-ins** at the bottom brings back any built-in snippets you've deleted. Your own snippets are not touched. When a BetterTerm update adds new built-ins, they appear by themselves.

**Search snippets** with the box at the top. It searches names and commands.

---

## 7. Broadcast typing

Broadcast sends what you type to several sessions at once, for example to run the same command on four switches.

Open **Broadcast ▾** in the toolbar, or the **Session** menu, and choose:

- **All panes in this tab:** every pane in the current tab gets your typing. A good way to work is to split a tab into the switches you want, then broadcast.
- **All open sessions:** every connected session in every tab.
- **Off**

**⌘⇧B** turns broadcast on for this tab, and the same keys turn it off again.

While broadcasting:

- The toolbar reads **Broadcast ON** in orange.
- Every pane receiving your typing has an **orange outline** and an orange "Broadcast" label.
- The status bar says who's receiving.
- Snippets you send go to all the targets too.
- Sessions that aren't connected are skipped.

---

## 8. Logging sessions to a file

- **One session:** click **Log to File** in the toolbar, or press **⌘⇧L**, or right-click in the terminal and choose **Start Logging**.
  - While logging, the button reads **Logging…**, the tab shows a red record icon, and the status bar shows the file name.
  - Click the file name in the status bar to show the file in Finder.
  - Click the button again to stop.
- **One host, every time:** edit the host and tick **Log this session to a file automatically**.
- **Everything:** Settings > Logging > **Log every session automatically**.

About the log files:

- **Where:** in **Documents > BetterTerm Logs** unless you pick another folder in Settings > Logging.
- **One file per session**, named after the host and the time, e.g. `Core Switch 1_2026-12-08_09-30-00.log`.
- **Plain text:** colors and control codes are removed. Backspaces and redrawn lines are cleaned up, so the file reads like what you saw on screen.
- **Markers:** each file has a header and footer, and connect and disconnect lines with times.
- **Passwords** you type don't appear, because devices don't echo them.
- **Privacy:** files are created readable only by your Mac account.

---

## 9. Working with live devices and ConfigPad

The **Device** menu reads, backs up, compares and changes a device's config straight from a session. It works on the focused SSH, Telnet or serial session, which must be sitting at a CLI prompt such as `WLC-01#`. Most items are also in the terminal's right-click menu.

**[ConfigPad](https://github.com/andymerritt07/configpad)** is the companion text editor for network work: it converts MAC addresses, colors configs and syslog, looks up MAC vendors and compares configs. BetterTerm hands text to it, and it can hand config back to BetterTerm to push to a device.

### Opening ConfigPad

- Click **ConfigPad** in the toolbar, or choose **Device > Open ConfigPad** (⌥⌘E), to open a new blank document.
- Select text in the terminal and choose **Open Selection in ConfigPad** (⇧⌥⌘E, or right-click). The text opens in a new ConfigPad document, exactly as the device printed it.
- Documents save as plain `.txt` files by default. Type another extension, such as `.cfg`, in the Save dialog if you prefer.

**Installing ConfigPad.** ConfigPad is a separate free app ([github.com/andymerritt07/configpad](https://github.com/andymerritt07/configpad)). If it isn't installed when you use a ConfigPad command, BetterTerm offers **Install ConfigPad**: it opens a local shell tab and runs ConfigPad's one-line installer for you. When ConfigPad opens, try the command again. To install it yourself, paste this into Terminal:

```bash
curl -fsSL https://raw.githubusercontent.com/andymerritt07/configpad/main/install.sh | bash
```

ConfigPad keeps itself up to date, the same way BetterTerm does. Its own help is under **Help > ConfigPad Help** in ConfigPad.

Without ConfigPad, **Open Running Config** and **Capture Command Output** still work: the output opens in your Mac's default text editor. **Compare** needs ConfigPad.

### Reading output

| Menu item | What it does |
|---|---|
| **Open Running Config in ConfigPad** (⌥⌘R) | Runs `show running-config` and opens just the output in ConfigPad |
| **Capture Command Output…** (⌥⌘C) | The same for any command you type, for example `show wireless client summary` |

How it works:

1. BetterTerm presses Return to find the prompt.
2. The first time on each connection, it sends `terminal length 0` so output doesn't stop at `--More--`. Paging then stays off for that session. If a device ignores the command, BetterTerm answers `--More--` itself.
3. It runs the command, waits for the prompt to come back, and keeps only the command's output. The echoed command and the prompt are left out.

You see everything happen in the terminal as usual. Captured files are kept in **Documents > BetterTerm Captures**, in a folder per host.

### Backing up and comparing

- **Back Up Running Config** (⌥⌘B) saves the running config to **Documents > BetterTerm Backups > *host name***. Each backup is a separate `.cfg` file with the date and time in its name.
- **Compare Running Config with Last Backup** (⌥⌘D) reads the config now and opens a comparison against the newest backup in ConfigPad. If there's no backup yet, it offers to make one.

The comparison works **section by section**:

- `hostname` and other single-line settings are listed under **Global settings**.
- Other changes are grouped under the `interface`, `wlan` or other section they belong to, as changed, added or removed.
- Comments, blank lines, the "Building configuration…" header and line order inside a section are ignored. MAC addresses are compared regardless of notation.
- Added lines are green and removed lines are red.

Comparing doesn't make a new backup. Use **Back Up Running Config** when you want a new baseline.

### Pushing config to a device

**Device > Push Config…** (⌥⌘P) opens a review sheet, filled with whatever is on the clipboard. Nothing is sent until you click **Send**.

- Edit the lines in the sheet if needed. Comment (`!`) and blank lines are skipped.
- **Send to:** pick any connected device session. The focused one is chosen by default.
- **Enter configuration mode first** wraps the lines in `configure terminal` … `end`. It's on by default unless the text already starts with `conf`.
- **Save afterwards** runs `write memory` at the end. It's off by default.

BetterTerm sends one line at a time and waits for the prompt after each. At the end, it lists any line the device rejected, for example "% Invalid input detected". Push only goes to the session you picked, even when broadcast typing is on.

**From ConfigPad:** select config and choose **Network > Send to BetterTerm…** (⌥⌘P in ConfigPad). BetterTerm comes forward with the same review sheet. ConfigPad converts MAC addresses to Cisco format (`aabb.ccdd.eeff`) first, because IOS commands expect it.

### When a Device command won't run

| Message | What to do |
|---|---|
| "Couldn't find the device prompt" | Get the session to a normal CLI prompt (`name#` or `name>`) and try again. |
| "The device is in configuration mode" | Type `end` first. |
| "This needs privileged mode" | Type `enable` first: `show running-config` and pushes need a `#` prompt. |
| "Another device command is still running" | Wait for the first one to finish. |
| "Timed out waiting for …" | The prompt never came back (for example, a very long `show tech`). Use **Capture** with a shorter command, or log the session instead. |

---

## 10. Serial console

1. Plug in your USB console cable.
2. Choose **File > Serial Console…** (**⌘⇧O**), or **New Tab ▾ > Serial Console…**.
3. Pick the **Port** (USB adapters are picked automatically) and the **Speed (baud)**.
   - Cisco consoles use **9600**, the default.
   - Settings are always 8 data bits, no parity, 1 stop bit, no flow control.
   - Tick **Log to file** if you want a log.
4. Click **Connect**, then press **Return** to wake the console.

Other things you can do:

- **Save as Host…** keeps this port and speed as a saved host in a "Serial" folder.
- **Session > Send Break (serial)**, or right-click > **Send Break**, sends a break signal, for example for ROMMON or password recovery.
- **If no ports are listed,** plug the adapter in and click **Refresh**. Some adapters, such as Prolific or FTDI, need a driver from their maker.
- **"Could not open …"** means another app (for example SecureCRT or `screen`) is using the port, or the cable was unplugged.

---

## 11. Saved passwords

When you tick **Save password in Keychain** on an SSH or Telnet host and enter the password:

- **Where it's kept:** only in the **macOS Keychain**, under the name "BetterTerm". It is never kept in BetterTerm's own files.
- **When it's typed:** BetterTerm types it for you once per connection, when the device shows a `Password:` prompt within the first 2 minutes.
- **Key passphrases** are never typed for you.
- **If the saved password is wrong,** the device asks again and you type it yourself. Edit the host to fix the saved one.
- **Leaving the field blank** while editing keeps the saved password.
- **Removing it:** unticking the box, or deleting the host, removes the password from the Keychain.
- **In the sidebar,** a key icon 🔑 marks hosts with a saved password.

If you use SSH keys, you don't need a saved password. ssh uses your keys and ssh-agent automatically.

---

## 12. Moving from SecureCRT or ~/.ssh/config

### SecureCRT

If SecureCRT is installed, the sidebar shows **Import SecureCRT Sessions**. It's also under **More > Import from SecureCRT**.

What comes across, into a **SecureCRT** folder:

- session names
- your folder structure
- host names
- usernames
- ports
- protocol (SSH, Telnet or Serial, with COM port and baud rate)
- the "log on connect" setting

What happens to SecureCRT:

- SecureCRT itself is not changed.
- Running the import again only adds sessions that are new.

**Passwords are not copied,** because SecureCRT locks them with its own passphrase. Edit a host and tick **Save password in Keychain** where you want one.

**Serial sessions:** imported serial sessions that pointed at a Windows COM port ask you to choose the Mac port the first time you open them.

**Keyword colors:** go to Settings > Highlighting > **Import SecureCRT Keywords** to bring your SecureCRT keyword lists across.

### ~/.ssh/config

**File > Import Hosts from ~/.ssh/config**, or **More > Import from ~/.ssh/config**, adds each named `Host` entry to an **SSH Config** folder.

- Wildcard entries are skipped.
- These hosts connect with `ssh <alias>`, so everything in your ssh config still applies (jump hosts, keys, users).
- In the host editor, **Stop using ~/.ssh/config entry** turns one into a normal host.

---

## 13. Look and feel: themes, fonts, keyword colors

### Color themes

Click **Theme ▾** in the toolbar to switch instantly, or open Settings > Appearance to see previews.

- **Dark:** Midnight (default), Tokyo Night, Catppuccin Mocha, Dracula, One Dark, Nord, Gruvbox, Solarized Dark, Phosphor Green
- **Light:** Paper, Solarized Light, Sand

**Match the window to the theme** (on by default) colors the sidebar, tabs and toolbar to match, and switches the window between light and dark.

### Text and cursor

Settings > Appearance:

- **Font:** any of the installed coding fonts, such as Menlo (the default), SF Mono, JetBrains Mono, Fira Code or Cascadia Code.
- **Size:** you can also use ⌘+ and ⌘-.
- **Cursor:** Block, Bar or Underline, and whether it blinks.

### Folder colors

- **Default for all folders:** Settings > Appearance > **Folder color** (default yellow).
- **One folder:** right-click a folder in the sidebar.

### Keyword highlighting

BetterTerm colors useful words in device output as it arrives:

- **Cisco syslog messages** by severity: critical in red, warnings in orange, info in blue.
- **Errors and failures** (error, failed, denied, CRC, drops…) and **down** states in red.
- **Warnings** (warning, degraded, flapping…) in yellow.
- **Up / OK** states (up, connected, established, forwarding, joined…) in green.
- **Addresses:** MAC addresses in pink, IPv4 in cyan, IPv6 in teal.
- **Interface names and VLAN IDs** in blue.
- **Wireless terms** (SSID, RSSI, SNR, channel) in purple.

What it leaves alone:

- Text the device already colors.
- Full-screen programs such as `vi` or `top`.

To customize it, go to Settings > Highlighting:

- Switch rules on or off, rename them, change their pattern (a regular expression), color or bold.
- Rules are checked from the top, and the first match wins.
- **Add Rule** adds your own keyword.
- **Reset to Defaults** restores the built-in rules.
- **Import SecureCRT Keywords** replaces the rules with your SecureCRT keyword list. The built-in rules are kept, switched off.
- The switch at the top turns highlighting off entirely.

---

## 14. Settings reference

Open Settings with **⌘,**, the **Settings** button in the toolbar, or **Theme ▾ > More Appearance Settings…**.

| Tab | Setting | Default |
|---|---|---|
| **Appearance** | Color theme | Midnight |
| | Match the window (sidebar, tabs, toolbar) to the theme | On |
| | Folder color | Yellow |
| | Font / Size | Menlo, 13 pt |
| | Cursor / Blink | Block, on |
| **General** | Scrollback (lines kept for scrolling back) | 20,000 |
| | Copy text as soon as it is selected (like PuTTY) | Off |
| | Ask before closing a connected session | On |
| **Logging** | Log every session automatically | Off |
| | Log folder (**Change…** / **Open**) | Documents > BetterTerm Logs |
| **Highlighting** | Color keywords in terminal output | On |
| | Rules list, Add Rule, Reset to Defaults, Import SecureCRT Keywords | Built-in rules |

---

## 15. Keyboard shortcuts

| Shortcut | Action |
|---|---|
| ⌘T | New local shell tab |
| ⌘L | Go to Quick Connect |
| ⌘⇧N | New saved host |
| ⌘⇧O | Serial console |
| ⌘D / ⌘⇧D | Split right / split down |
| ⌘W / ⌘⇧W | Close pane / close tab |
| ⌘R | Reconnect |
| ⌘⇧L | Start / stop logging |
| ⌘K | Clear scrollback |
| ⌘⇧B | Broadcast to this tab (again to stop) |
| ⌘⇧] / ⌘⇧[ | Next / previous tab |
| ⌥⌘E | Open ConfigPad |
| ⇧⌥⌘E | Open the terminal selection in ConfigPad |
| ⌥⌘R | Open running config in ConfigPad |
| ⌥⌘C | Capture command output |
| ⌥⌘B | Back up running config |
| ⌥⌘D | Compare running config with last backup |
| ⌥⌘P | Push config |
| ⌃⌘S | Show / hide sidebar |
| ⌘+ / ⌘- / ⌘0 | Bigger / smaller / normal text |
| ⌘, | Settings |
| Return (in an ended session) | Reconnect |
| Esc (during auto-reconnect countdown) | Cancel auto-reconnect |

---

## 16. Troubleshooting

**"No route to host" to a device on your network.**
macOS is blocking BetterTerm from the local network. Go to System Settings > Privacy & Security > Local Network, switch on **BetterTerm**, and press Return in the tab to retry.

**"no matching key exchange method", "no matching host key type" or "no matching cipher".**
BetterTerm normally fixes this itself by turning on **Older device** and retrying. If it still fails, edit the host and make sure **Older device** is ticked.

**"Host key verification failed" / "REMOTE HOST IDENTIFICATION HAS CHANGED".**
The device's key changed, for example after a replacement or reload. If you expected that, run `ssh-keygen -R <address>` in a local shell tab and connect again.

**The saved password isn't typed.**
- It's only typed at a prompt ending in `Password:`, once per connection, within 2 minutes of connecting.
- Some devices ask for a username first: set **Username** on the host.
- If the password is wrong, edit the host and type it again.

**The serial port doesn't appear or won't open.**
- Click **Refresh**.
- Install the adapter's driver.
- Close other apps that may be using the port.

**Text is hard to read.**
- Try another theme.
- Turn off keyword highlighting in Settings > Highlighting.
- Make the text bigger with ⌘+.

**The Settings button does nothing.**
Update BetterTerm. This was fixed in version 0.2.11.

**"BetterTerm is damaged and can't be opened."**
Run `xattr -dr com.apple.quarantine /Applications/BetterTerm.app` in Terminal, or reinstall with the one-line installer.

---

## 17. Where your data is kept

| What | Where |
|---|---|
| Hosts, folders, snippets, recents, settings | `~/Library/Application Support/BetterTerm/library.json`, readable only by your Mac account. It contains **no passwords**. |
| Saved passwords | macOS Keychain, items named "BetterTerm" |
| Session logs | Documents > BetterTerm Logs (or the folder you chose) |
| Config backups | Documents > BetterTerm Backups, one folder per host |
| Captured command output | Documents > BetterTerm Captures, one folder per host |
| SSH keys and ssh config | Your own `~/.ssh` folder, used as-is and never copied |

**To move to a new Mac,** copy `library.json` across. Re-enter any saved passwords on the new Mac.

**To remove BetterTerm:**

1. Quit it.
2. Drag it from Applications to the Trash.
3. Optionally, delete the `~/Library/Application Support/BetterTerm` folder and the "BetterTerm" items in the Keychain Access app.
