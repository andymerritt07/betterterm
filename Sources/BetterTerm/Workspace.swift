import AppKit
import SwiftUI

/// Layout of panes inside a tab.
indirect enum PaneTree: Identifiable {
    case leaf(TermSession)
    case split(id: UUID, horizontal: Bool, children: [PaneTree])

    var id: UUID {
        switch self {
        case .leaf(let s): return s.id
        case .split(let id, _, _): return id
        }
    }

    var sessions: [TermSession] {
        switch self {
        case .leaf(let s): return [s]
        case .split(_, _, let c): return c.flatMap(\.sessions)
        }
    }

    /// Puts `new` next to `target`. `horizontal` = side by side.
    func inserting(_ new: TermSession, nextTo target: TermSession, horizontal: Bool) -> PaneTree {
        switch self {
        case .leaf(let s):
            guard s === target else { return self }
            return .split(id: UUID(), horizontal: horizontal, children: [.leaf(s), .leaf(new)])
        case .split(let id, let h, let children):
            if h == horizontal, let i = children.firstIndex(where: { if case .leaf(let s) = $0 { return s === target }; return false }) {
                var c = children
                c.insert(.leaf(new), at: i + 1)
                return .split(id: id, horizontal: h, children: c)
            }
            return .split(id: id, horizontal: h, children: children.map { $0.inserting(new, nextTo: target, horizontal: horizontal) })
        }
    }

    func removing(_ target: TermSession) -> PaneTree? {
        switch self {
        case .leaf(let s): return s === target ? nil : self
        case .split(let id, let h, let children):
            let c = children.compactMap { $0.removing(target) }
            if c.isEmpty { return nil }
            if c.count == 1 { return c[0] }
            return .split(id: id, horizontal: h, children: c)
        }
    }
}

@MainActor
final class TerminalTab: ObservableObject, Identifiable {
    let id = UUID()
    @Published var root: PaneTree
    @Published var focused: TermSession

    init(session: TermSession) {
        root = .leaf(session)
        focused = session
    }

    var sessions: [TermSession] { root.sessions }
}

enum BroadcastMode: String, CaseIterable, Identifiable {
    case off = "Off"
    case tab = "All panes in this tab"
    case all = "All open sessions"
    var id: String { rawValue }
}

enum OpenPlacement { case newTab, splitRight, splitDown }

@MainActor
final class Workspace: ObservableObject {
    @Published var tabs: [TerminalTab] = []
    @Published var selectedTabID: UUID?
    @Published var broadcast: BroadcastMode = .off
    @Published var showSidebar = true
    @Published var sidebarPage: SidebarPage = .hosts

    // Sheets
    @Published var editingHost: HostEntry?
    @Published var editingSnippet: Snippet?
    @Published var showSerialSheet = false
    @Published var quickConnectFocus = false
    @Published var showCaptureSheet = false
    @Published var pushRequest: PushRequest?

    let store = Store.shared
    private var clickMonitor: Any?

    enum SidebarPage: String, CaseIterable { case hosts = "Sessions", snippets = "Snippets" }

    init() {
        clickMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            MainActor.assumeIsolated {
                if let self, let window = event.window, let hit = window.contentView?.hitTest(event.locationInWindow) {
                    var v: NSView? = hit
                    while let cur = v, !(cur is BTTerminalView) { v = cur.superview }
                    if let tv = v as? BTTerminalView, let s = tv.session { self.focus(s, makeFirstResponder: false) }
                }
            }
            return event
        }
    }

    var selectedTab: TerminalTab? { tabs.first { $0.id == selectedTabID } }
    var focusedSession: TermSession? { selectedTab?.focused }
    var allSessions: [TermSession] { tabs.flatMap(\.sessions) }

    // MARK: Opening

    func openLocalShell(placement: OpenPlacement = .newTab) {
        var h = HostEntry(); h.kind = .local; h.name = "Local Shell"
        open(h, placement: placement)
    }

    func open(_ host: HostEntry, placement: OpenPlacement = .newTab) {
        if host.kind == .serial && (host.serialDevice.isEmpty || !FileManager.default.fileExists(atPath: host.serialDevice)) {
            // No usable port (e.g. a COM port imported from Windows/SecureCRT): let the user pick one.
            if store.hosts.contains(where: { $0.id == host.id }) { editingHost = host } else { showSerialSheet = true }
            return
        }
        let s = TermSession(host: host, settings: store.settings)
        s.workspace = self
        switch placement {
        case .newTab:
            let t = TerminalTab(session: s)
            tabs.append(t)
            selectedTabID = t.id
        case .splitRight, .splitDown:
            guard let tab = selectedTab else { return open(host, placement: .newTab) }
            tab.root = tab.root.inserting(s, nextTo: tab.focused, horizontal: placement == .splitRight)
            tab.focused = s
            objectWillChange.send()
        }
        if host.kind != .local { store.addRecent(host) }
        // Start once the view has a real size so the remote side gets correct rows/columns.
        DispatchQueue.main.async {
            s.start()
            self.focus(s)
        }
    }

    func connectQuick(_ text: String) {
        guard let h = HostEntry.quickConnect(text) else { return }
        // Reuse a saved host with the same target so its password/options apply.
        if let saved = store.hosts.first(where: { $0.kind == .ssh && $0.hostname == h.hostname && ($0.username == h.username || h.username.isEmpty) && $0.port == h.port }) {
            open(saved)
        } else {
            open(h)
        }
    }

    /// Opens a copy of the focused session beside it.
    func split(horizontal: Bool) {
        guard let s = focusedSession else { return openLocalShell() }
        open(s.host, placement: horizontal ? .splitRight : .splitDown)
    }

    func recordConnected(_ s: TermSession) {}

    // MARK: Focus & closing

    func focus(_ s: TermSession, makeFirstResponder: Bool = true) {
        guard let tab = tabs.first(where: { $0.sessions.contains { $0 === s } }) else { return }
        if selectedTabID != tab.id { selectedTabID = tab.id }
        if tab.focused !== s {
            tab.focused = s
            objectWillChange.send()   // toolbar & status bar follow the focused pane
        }
        if makeFirstResponder {
            DispatchQueue.main.async { s.view.window?.makeFirstResponder(s.view) }
        }
    }

    func selectTab(_ tab: TerminalTab) {
        selectedTabID = tab.id
        focus(tab.focused)
    }

    func close(_ s: TermSession) {
        guard let tab = tabs.first(where: { $0.sessions.contains { $0 === s } }) else { return }
        if store.settings.confirmCloseConnected, s.host.kind != .local, s.state.isLive {
            let a = NSAlert()
            a.messageText = "Disconnect from \(s.host.displayName)?"
            a.informativeText = "The session is still connected."
            a.addButton(withTitle: "Disconnect")
            a.addButton(withTitle: "Cancel")
            if a.runModal() != .alertFirstButtonReturn { return }
        }
        s.close()
        if let newRoot = tab.root.removing(s) {
            tab.root = newRoot
            if tab.focused === s, let first = newRoot.sessions.first { tab.focused = first; focus(first) }
        } else {
            closeTab(tab, confirm: false)
        }
    }

    func closeTab(_ tab: TerminalTab, confirm: Bool = true) {
        if confirm, store.settings.confirmCloseConnected {
            let live = tab.sessions.filter { $0.host.kind != .local && $0.state.isLive }
            if !live.isEmpty {
                let a = NSAlert()
                a.messageText = live.count == 1 ? "Disconnect from \(live[0].host.displayName)?" : "Disconnect \(live.count) sessions?"
                a.addButton(withTitle: "Disconnect")
                a.addButton(withTitle: "Cancel")
                if a.runModal() != .alertFirstButtonReturn { return }
            }
        }
        tab.sessions.forEach { $0.close() }
        guard let i = tabs.firstIndex(where: { $0 === tab }) else { return }
        tabs.remove(at: i)
        if selectedTabID == tab.id {
            let next = tabs.isEmpty ? nil : tabs[min(i, tabs.count - 1)]
            selectedTabID = next?.id
            if let next { focus(next.focused) }
        }
    }

    func closeFocused() {
        if let s = focusedSession { close(s) }
    }

    func selectTab(offset: Int) {
        guard let cur = tabs.firstIndex(where: { $0.id == selectedTabID }), !tabs.isEmpty else { return }
        selectTab(tabs[(cur + offset + tabs.count) % tabs.count])
    }

    // MARK: Input routing

    func recipients(for s: TermSession) -> [TermSession] {
        switch broadcast {
        case .off: return [s]
        case .tab: return tabs.first(where: { $0.sessions.contains { $0 === s } })?.sessions ?? [s]
        case .all: return allSessions
        }
    }

    func dispatchInput(from s: TermSession, _ data: ArraySlice<UInt8>) {
        for r in recipients(for: s) { r.sendToRemote(data) }
    }

    func isBroadcastTarget(_ s: TermSession) -> Bool {
        guard broadcast != .off, let f = focusedSession else { return false }
        return recipients(for: f).contains { $0 === s }
    }

    func sendSnippet(_ snippet: Snippet) {
        guard let s = focusedSession else { return }
        s.sendText(snippet.text.hasSuffix("\n") ? snippet.text : snippet.text + "\n")
        focus(s)
    }

    func applySettings() {
        allSessions.forEach { $0.apply(settings: store.settings) }
    }
}
