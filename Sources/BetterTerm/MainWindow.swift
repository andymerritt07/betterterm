import AppKit
import SwiftUI

struct MainWindow: View {
    @EnvironmentObject var ws: Workspace
    @EnvironmentObject var store: Store

    var body: some View {
        let theme = store.settings.terminalTheme
        VStack(spacing: 0) {
            ToolbarRow()
            Divider()
            HSplitView {
                if ws.showSidebar {
                    Sidebar()
                        .frame(minWidth: 220, idealWidth: 270, maxWidth: 420)
                }
                VStack(spacing: 0) {
                    TabStrip()
                    ZStack {
                        theme.bg
                        if let tab = ws.selectedTab {
                            TabContent(tab: tab).id(tab.id)
                        } else {
                            EmptyState()
                        }
                    }
                }
                .frame(minWidth: 400)
            }
            Divider()
            StatusBar()
        }
        .frame(minWidth: 900, minHeight: 520)
        .environment(\.termTheme, theme)
        .tint(theme.accentColor)
        .preferredColorScheme(store.settings.matchWindowToTheme ? (theme.isDark ? .dark : .light) : nil)
        .sheet(item: $ws.editingHost) { host in HostEditor(host: host) }
        .sheet(item: $ws.editingSnippet) { snip in SnippetEditor(snippet: snip) }
        .sheet(isPresented: $ws.showSerialSheet) { SerialConnectSheet() }
        .sheet(isPresented: $ws.showCaptureSheet) { CaptureCommandSheet() }
        .sheet(item: $ws.pushRequest) { req in PushConfigSheet(request: req) }
        .onOpenURL { ws.handle(url: $0) }
        .onChange(of: store.settings) { _, _ in ws.applySettings() }
        .onAppear { if ws.tabs.isEmpty { ws.openLocalShell() } }
    }
}

// MARK: - Toolbar (labeled, Windows-style)

struct ToolbarButton: View {
    let title: String
    let icon: String
    var tint: Color? = nil
    var active = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: icon).font(.system(size: 15)).foregroundStyle(tint ?? .primary)
                Text(title).font(.system(size: 11))
            }
            .frame(minWidth: 56)
            .padding(.horizontal, 4).padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 6).fill(active ? Color.accentColor.opacity(0.18) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
    }
}

struct ThemeMenu: View {
    @EnvironmentObject var store: Store
    @Environment(\.openSettings) private var openSettings
    var body: some View {
        Menu {
            Picker("Color Theme", selection: $store.settings.themeID) {
                Section("Dark") { ForEach(TerminalTheme.all.filter(\.isDark)) { Text($0.name).tag($0.id) } }
                Section("Light") { ForEach(TerminalTheme.all.filter { !$0.isDark }) { Text($0.name).tag($0.id) } }
            }
            .pickerStyle(.inline)
            Divider()
            Button("Bigger Text") { store.settings.fontSize = min(store.settings.fontSize + 1, 36) }
            Button("Smaller Text") { store.settings.fontSize = max(store.settings.fontSize - 1, 8) }
            Divider()
            Button("More Appearance Settings…") { NSApp.activate(); openSettings() }
        } label: {
            VStack(spacing: 2) {
                Image(systemName: "paintpalette").font(.system(size: 15))
                    .foregroundStyle(TerminalTheme.color(store.settings.terminalTheme.accent))
                HStack(spacing: 2) {
                    Text("Theme").font(.system(size: 11))
                    Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold)).foregroundStyle(.secondary)
                }
            }
            .foregroundStyle(Color.primary)
        }
        .menuStyle(.button).buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .frame(minWidth: 64)
        .help("Change the color theme")
    }
}

struct ToolbarRow: View {
    @EnvironmentObject var ws: Workspace
    @Environment(\.termTheme) var theme
    @Environment(\.openSettings) private var openSettings
    @State private var quick = ""
    @FocusState private var quickFocused: Bool

    var body: some View {
        HStack(spacing: 4) {
            ToolbarButton(title: "Sidebar", icon: "sidebar.left", active: ws.showSidebar) { ws.showSidebar.toggle() }
            Divider().frame(height: 34)
            Menu {
                Button("Local Shell") { ws.openLocalShell() }
                Button("Serial Console…") { ws.showSerialSheet = true }
                Button("New Saved Host…") { ws.editingHost = HostEntry() }
            } label: {
                VStack(spacing: 2) {
                    Image(systemName: "plus.rectangle.on.rectangle").font(.system(size: 15))
                    HStack(spacing: 2) {
                        Text("New Tab").font(.system(size: 11))
                        Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold)).foregroundStyle(.secondary)
                    }
                }
            }
            .menuStyle(.button).buttonStyle(.plain)
            .fixedSize()
            .frame(minWidth: 64)
            .help("New local shell tab (click the arrow for serial or a saved host)")

            HStack(spacing: 4) {
                Image(systemName: "bolt.horizontal.circle").foregroundStyle(.secondary)
                TextField("Quick connect:  user@host:port", text: $quick)
                    .textFieldStyle(.plain)
                    .focused($quickFocused)
                    .onSubmit { connect() }
                Button("Connect") { connect() }
                    .controlSize(.small)
                    .disabled(quick.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 8).fill(theme.bg))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(quickFocused ? theme.accentColor : theme.divider, lineWidth: quickFocused ? 1.5 : 1))
            .frame(minWidth: 240, maxWidth: 340)
            .padding(.horizontal, 6)

            Divider().frame(height: 34)
            ToolbarButton(title: "Split Right", icon: "rectangle.split.2x1") { ws.split(horizontal: true) }
            ToolbarButton(title: "Split Down", icon: "rectangle.split.1x2") { ws.split(horizontal: false) }
            ToolbarButton(title: "Reconnect", icon: "arrow.clockwise") { ws.focusedSession?.reconnect() }
            FocusedLogButton()
            Menu {
                Picker("Broadcast typing to", selection: $ws.broadcast) {
                    ForEach(BroadcastMode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.inline)
            } label: {
                VStack(spacing: 2) {
                    Image(systemName: "dot.radiowaves.left.and.right").font(.system(size: 15))
                        .foregroundStyle(ws.broadcast == .off ? Color.primary : Color.orange)
                    HStack(spacing: 2) {
                        Text(ws.broadcast == .off ? "Broadcast" : "Broadcast ON").font(.system(size: 11))
                        Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold)).foregroundStyle(.secondary)
                    }
                    .foregroundStyle(ws.broadcast == .off ? Color.primary : Color.orange)
                }
            }
            .menuStyle(.button).buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .frame(minWidth: 64)
            .help("Type into several sessions at once")
            ToolbarButton(title: "Snippets", icon: "text.badge.plus", active: ws.showSidebar && ws.sidebarPage == .snippets) {
                if ws.showSidebar && ws.sidebarPage == .snippets { ws.sidebarPage = .hosts } else { ws.showSidebar = true; ws.sidebarPage = .snippets }
            }
            ToolbarButton(title: "ConfigPad", icon: "doc.text") { ws.openConfigPad() }
            Spacer()
            ThemeMenu()
            ToolbarButton(title: "Settings", icon: "gearshape") {
                NSApp.activate(); openSettings()
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(theme.chromeDeep)
        .onChange(of: ws.quickConnectFocus) { _, v in if v { quickFocused = true; ws.quickConnectFocus = false } }
    }

    private func connect() {
        ws.connectQuick(quick)
        quick = ""
    }
}

/// Log button that reflects the focused session's logging state.
struct FocusedLogButton: View {
    @EnvironmentObject var ws: Workspace
    var body: some View {
        if let s = ws.focusedSession {
            LogButton(session: s)
        } else {
            ToolbarButton(title: "Log", icon: "doc.text") {}.disabled(true)
        }
    }
}

struct LogButton: View {
    @ObservedObject var session: TermSession
    var body: some View {
        ToolbarButton(title: session.isLogging ? "Logging…" : "Log to File",
                      icon: session.isLogging ? "record.circle.fill" : "doc.text",
                      tint: session.isLogging ? .red : nil,
                      active: session.isLogging) { session.toggleLogging() }
    }
}

// MARK: - Tabs

struct TabStrip: View {
    @EnvironmentObject var ws: Workspace
    @Environment(\.termTheme) var theme

    var body: some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(ws.tabs) { tab in
                        TabButton(tab: tab, selected: tab.id == ws.selectedTabID)
                    }
                }
            }
            Button { ws.openLocalShell() } label: {
                Image(systemName: "plus").frame(width: 28, height: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("New local shell tab (⌘T)")
            Spacer(minLength: 0)
        }
        .frame(height: 34)
        .background(theme.chromeDeep)
    }
}

struct TabButton: View {
    @EnvironmentObject var ws: Workspace
    @ObservedObject var tab: TerminalTab
    let selected: Bool
    @State private var hover = false

    var body: some View {
        TabLabel(session: tab.focused, paneCount: tab.sessions.count, selected: selected, hover: hover) {
            ws.closeTab(tab)
        }
        .onTapGesture { ws.selectTab(tab) }
        .onHover { hover = $0 }
        .contextMenu {
            Button("Duplicate Tab") { ws.open(tab.focused.host) }
            Button("Reconnect") { tab.focused.reconnect() }
            Divider()
            Button("Close Tab") { ws.closeTab(tab) }
        }
    }
}

struct TabLabel: View {
    @Environment(\.termTheme) var theme
    @ObservedObject var session: TermSession
    let paneCount: Int
    let selected: Bool
    let hover: Bool
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            StatusDot(state: session.state)
            Image(systemName: session.host.kind.icon)
                .font(.system(size: 11)).foregroundStyle(.secondary)
            Text(session.title).lineLimit(1).font(.system(size: 12, weight: selected ? .semibold : .regular))
            if paneCount > 1 {
                Text("\(paneCount)").font(.system(size: 10, weight: .bold)).padding(.horizontal, 4)
                    .background(Capsule().fill(Color.secondary.opacity(0.25)))
            }
            if session.isLogging {
                Image(systemName: "record.circle.fill").font(.system(size: 9)).foregroundStyle(.red).help("Logging")
            }
            Button(action: onClose) {
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                    .frame(width: 16, height: 16)
                    .background(Circle().fill(hover ? Color.secondary.opacity(0.2) : .clear))
            }
            .buttonStyle(.plain)
            .opacity(selected || hover ? 1 : 0.35)
            .help("Close tab")
        }
        .padding(.leading, 10).padding(.trailing, 6)
        .frame(height: 29)
        .frame(maxWidth: 240)
        .background(
            UnevenRoundedRectangle(topLeadingRadius: 8, topTrailingRadius: 8)
                .fill(selected ? theme.bg : (hover ? theme.chromeColor : Color.clear))
        )
        .overlay(alignment: .top) {
            if let tag = session.host.tabTag.color {
                UnevenRoundedRectangle(topLeadingRadius: 8, topTrailingRadius: 8).fill(tag).frame(height: selected ? 3 : 2)
            } else if selected {
                UnevenRoundedRectangle(topLeadingRadius: 8, topTrailingRadius: 8).fill(theme.accentColor).frame(height: 2)
            }
        }
        .foregroundStyle(selected ? theme.fg : theme.dim)
        .padding(.top, 5)
        .contentShape(Rectangle())
    }
}

struct StatusDot: View {
    let state: TermSession.State
    var color: Color {
        switch state {
        case .connected: return .green
        case .connecting: return .yellow
        case .ended: return .gray
        case .failed: return .red
        }
    }
    var body: some View {
        Circle().fill(color).frame(width: 7, height: 7)
            .shadow(color: color.opacity(state == .connected ? 0.8 : 0), radius: 3)
    }
}

// MARK: - Panes

struct TabContent: View {
    @ObservedObject var tab: TerminalTab
    var body: some View {
        PaneTreeView(tree: tab.root, tab: tab)
    }
}

struct PaneTreeView: View {
    let tree: PaneTree
    @ObservedObject var tab: TerminalTab

    var body: some View {
        switch tree {
        case .leaf(let s):
            PaneView(session: s, tab: tab)
        case .split(_, let horizontal, let children):
            if horizontal {
                HSplitView { ForEach(children) { PaneTreeView(tree: $0, tab: tab).frame(minWidth: 160) } }
            } else {
                VSplitView { ForEach(children) { PaneTreeView(tree: $0, tab: tab).frame(minHeight: 90) } }
            }
        }
    }
}

struct PaneView: View {
    @EnvironmentObject var ws: Workspace
    @Environment(\.termTheme) var theme
    @ObservedObject var session: TermSession
    @ObservedObject var tab: TerminalTab

    var body: some View {
        let multi = tab.sessions.count > 1
        let focused = tab.focused === session
        let broadcastTarget = ws.isBroadcastTarget(session)
        VStack(spacing: 0) {
            if multi || broadcastTarget {
                HStack(spacing: 6) {
                    StatusDot(state: session.state)
                    Text(session.title).font(.system(size: 11, weight: focused ? .semibold : .regular)).lineLimit(1)
                    if broadcastTarget {
                        Label("Broadcast", systemImage: "dot.radiowaves.left.and.right")
                            .font(.system(size: 10, weight: .semibold)).foregroundStyle(.orange)
                    }
                    Spacer()
                    if multi {
                        Button { ws.close(session) } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)) }
                            .buttonStyle(.plain).help("Close this pane")
                    }
                }
                .padding(.horizontal, 8).frame(height: 22)
                .foregroundStyle(focused ? theme.fg : theme.dim)
                .background(focused ? theme.accentColor.opacity(0.22) : theme.chromeColor)
                .overlay(alignment: .leading) {
                    if let tag = session.host.tabTag.color { Rectangle().fill(tag).frame(width: 3) }
                }
                .onTapGesture { ws.focus(session) }
            }
            TerminalHost(session: session)
        }
        .overlay(
            Rectangle().stroke(broadcastTarget ? Color.orange : (multi && focused ? theme.accentColor.opacity(0.8) : theme.divider.opacity(multi ? 1 : 0)), lineWidth: broadcastTarget ? 2 : 1)
        )
        .overlay(alignment: .top) {
            if let t = session.toast {
                Label(t, systemImage: session.isLogging ? "record.circle.fill" : "checkmark.circle.fill")
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(Capsule().fill(.regularMaterial))
                    .overlay(Capsule().stroke(Color.secondary.opacity(0.3)))
                    .shadow(radius: 6, y: 2)
                    .padding(.top, 14)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.2), value: session.toast)
        .overlay(alignment: .bottomTrailing) {
            if let c = session.reconnectCountdown {
                Text("Reconnecting in \(c)s… (Esc cancels)")
                    .font(.system(size: 11, weight: .medium)).padding(6)
                    .background(RoundedRectangle(cornerRadius: 6).fill(.orange.opacity(0.9)))
                    .foregroundStyle(.black).padding(10)
            }
        }
    }
}

/// Hosts the session's long-lived terminal NSView.
struct TerminalHost: NSViewRepresentable {
    let session: TermSession

    static let inset: CGFloat = 8

    /// Keeps a small margin around the terminal, filled with the terminal's background.
    final class PaddedContainer: NSView {
        override var isFlipped: Bool { true }
        override func layout() {
            super.layout()
            for v in subviews { v.frame = bounds.insetBy(dx: TerminalHost.inset, dy: TerminalHost.inset / 2) }
        }
    }

    func makeNSView(context: Context) -> NSView {
        let container = PaddedContainer()
        container.wantsLayer = true
        attach(to: container)
        return container
    }

    func updateNSView(_ container: NSView, context: Context) {
        if session.view.superview !== container { attach(to: container) }
        container.layer?.backgroundColor = session.view.nativeBackgroundColor.cgColor
    }

    private func attach(to container: NSView) {
        let v = session.view
        v.removeFromSuperview()
        v.autoresizingMask = []
        container.layer?.backgroundColor = v.nativeBackgroundColor.cgColor
        container.addSubview(v)
        container.needsLayout = true
    }
}

// MARK: - Status bar & empty state

struct StatusBar: View {
    @EnvironmentObject var ws: Workspace
    @Environment(\.termTheme) var theme
    var body: some View {
        HStack(spacing: 14) {
            if let s = ws.focusedSession {
                SessionStatus(session: s)
            } else {
                Text("No session").foregroundStyle(.secondary)
            }
            Spacer()
            if ws.broadcast != .off {
                Label("Broadcasting to \(ws.broadcast == .tab ? "this tab" : "all sessions")", systemImage: "dot.radiowaves.left.and.right")
                    .foregroundStyle(.orange)
            }
            Text("\(ws.tabs.count) tab\(ws.tabs.count == 1 ? "" : "s")").foregroundStyle(.secondary)
        }
        .font(.system(size: 11))
        .padding(.horizontal, 10)
        .frame(height: 24)
        .background(theme.chromeDeep)
    }
}

struct SessionStatus: View {
    @ObservedObject var session: TermSession
    var stateText: String {
        switch session.state {
        case .connecting: return "Connecting…"
        case .connected: return session.host.kind == .local ? "Running" : "Connected"
        case .ended(let c): return "Disconnected" + (c.map { " (exit \($0))" } ?? "")
        case .failed(let e): return "Failed: \(e)"
        }
    }
    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: 5) { StatusDot(state: session.state); Text(stateText) }
            Text("\(session.kindLabel)  \(session.host.kind == .local ? "" : session.host.summary)")
            Text("\(session.size.cols)×\(session.size.rows)").foregroundStyle(.secondary)
            if let url = session.logURL {
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                } label: {
                    Label("Logging: \(url.lastPathComponent)", systemImage: "record.circle.fill").foregroundStyle(.red)
                }
                .buttonStyle(.plain)
                .help("Show log file in Finder")
            }
        }
    }
}

struct EmptyState: View {
    @EnvironmentObject var ws: Workspace
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "terminal").font(.system(size: 44)).foregroundStyle(.secondary)
            Text("No open sessions").font(.title2)
            Text("Double-click a saved host in the sidebar, type an address in Quick Connect, or:")
                .foregroundStyle(.secondary)
            HStack {
                Button("New Local Shell") { ws.openLocalShell() }
                Button("Serial Console…") { ws.showSerialSheet = true }
                Button("Add Saved Host…") { ws.editingHost = HostEntry() }
            }
            .controlSize(.large)
        }
    }
}
