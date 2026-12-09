import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        Updater.shared.start()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct BetterTermApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var ws = Workspace()
    @StateObject private var store = Store.shared

    var body: some Scene {
        Window("BetterTerm", id: "main") {
            MainWindow()
                .environmentObject(ws)
                .environmentObject(store)
        }
        .defaultSize(width: 1280, height: 800)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { Updater.shared.check(userInitiated: true) }
            }
            CommandGroup(replacing: .newItem) {
                Button("New Local Shell Tab") { ws.openLocalShell() }.keyboardShortcut("t")
                Button("Quick Connect…") { ws.quickConnectFocus = true }.keyboardShortcut("l")
                Button("Serial Console…") { ws.showSerialSheet = true }.keyboardShortcut("o", modifiers: [.command, .shift])
                Button("New Saved Host…") { ws.editingHost = HostEntry() }.keyboardShortcut("n", modifiers: [.command, .shift])
                Divider()
                Button("Import Hosts from ~/.ssh/config") { store.importSSHConfig() }
                Divider()
                Button("Close Pane") { ws.closeFocused() }.keyboardShortcut("w")
                Button("Close Tab") { if let t = ws.selectedTab { ws.closeTab(t) } }.keyboardShortcut("w", modifiers: [.command, .shift])
            }
            CommandMenu("Session") {
                Button("Split Right") { ws.split(horizontal: true) }.keyboardShortcut("d")
                Button("Split Down") { ws.split(horizontal: false) }.keyboardShortcut("d", modifiers: [.command, .shift])
                Divider()
                Button("Reconnect") { ws.focusedSession?.reconnect() }.keyboardShortcut("r")
                Button("Start / Stop Logging") { ws.focusedSession?.toggleLogging() }.keyboardShortcut("l", modifiers: [.command, .shift])
                Button("Clear Scrollback") { (ws.focusedSession?.view)?.clearAll() }.keyboardShortcut("k")
                Button("Send Break (serial)") { ws.focusedSession?.sendBreak() }
                Divider()
                Picker("Broadcast Typing", selection: $ws.broadcast) {
                    ForEach(BroadcastMode.allCases) { Text($0.rawValue).tag($0) }
                }
                Button(ws.broadcast == .off ? "Broadcast to This Tab" : "Stop Broadcasting") {
                    ws.broadcast = ws.broadcast == .off ? .tab : .off
                }
                .keyboardShortcut("b", modifiers: [.command, .shift])
                Divider()
                Button("Next Tab") { ws.selectTab(offset: 1) }.keyboardShortcut("]", modifiers: [.command, .shift])
                Button("Previous Tab") { ws.selectTab(offset: -1) }.keyboardShortcut("[", modifiers: [.command, .shift])
            }
            CommandMenu("Device") {
                Button("Open ConfigPad") { ws.openConfigPad() }
                    .keyboardShortcut("e", modifiers: [.command, .option])
                Button("Open Selection in ConfigPad") { ws.openSelectionInConfigPad() }
                    .keyboardShortcut("e", modifiers: [.command, .option, .shift])
                Divider()
                Button("Open Running Config in ConfigPad") { ws.openRunningConfig() }
                    .keyboardShortcut("r", modifiers: [.command, .option])
                Button("Capture Command Output…") { ws.showCaptureSheet = true }
                    .keyboardShortcut("c", modifiers: [.command, .option])
                Divider()
                Button("Back Up Running Config") { ws.backUpRunningConfig() }
                    .keyboardShortcut("b", modifiers: [.command, .option])
                Button("Compare Running Config with Last Backup") { ws.compareWithLastBackup() }
                    .keyboardShortcut("d", modifiers: [.command, .option])
                Divider()
                Button("Push Config…") {
                    ws.pushRequest = PushRequest(text: NSPasteboard.general.string(forType: .string) ?? "", source: "Clipboard")
                }
                .keyboardShortcut("p", modifiers: [.command, .option])
                Divider()
                Button("Open Backups Folder") { ws.openFolder(DeviceFiles.backupsRoot) }
                Button("Open Captures Folder") { ws.openFolder(DeviceFiles.capturesRoot) }
            }
            CommandGroup(after: .toolbar) {
                Button(ws.showSidebar ? "Hide Sidebar" : "Show Sidebar") { ws.showSidebar.toggle() }
                    .keyboardShortcut("s", modifiers: [.command, .control])
                Button("Show Snippets") { ws.showSidebar = true; ws.sidebarPage = .snippets }
                Divider()
                Button("Bigger Text") { store.settings.fontSize = min(store.settings.fontSize + 1, 36) }.keyboardShortcut("+")
                Button("Smaller Text") { store.settings.fontSize = max(store.settings.fontSize - 1, 8) }.keyboardShortcut("-")
                Button("Actual Size") { store.settings.fontSize = 13 }.keyboardShortcut("0")
            }
            CommandGroup(replacing: .help) {
                Button("BetterTerm Help") {
                    NSWorkspace.shared.open(URL(string: "https://github.com/andymerritt07/betterterm/blob/main/GUIDE.md")!)
                }
                .keyboardShortcut("?", modifiers: .command)
            }
        }
        Settings {
            SettingsView().environmentObject(store)
        }
    }
}
