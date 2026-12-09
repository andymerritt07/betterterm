import AppKit
import SwiftTerm

/// One terminal pane: a terminal view plus whatever it is connected to.
@MainActor
final class TermSession: ObservableObject, Identifiable, TerminalViewDelegate {
    enum State: Equatable {
        case connecting
        case connected
        case ended(Int32?)
        case failed(String)

        var isLive: Bool { self == .connecting || self == .connected }
    }

    let id = UUID()
    @Published private(set) var host: HostEntry
    @Published var title: String
    @Published private(set) var state: State = .connecting
    @Published private(set) var logURL: URL?
    @Published private(set) var size: (cols: Int, rows: Int) = (80, 24)
    @Published var reconnectCountdown: Int? = nil
    /// Short notice shown over the pane (used while a session is live, so nothing is
    /// written into the terminal behind the remote shell's back).
    @Published var toast: String? = nil
    private var toastTimer: Timer?

    let view: BTTerminalView
    weak var workspace: Workspace?

    private var transport: Transport?
    private var logger: SessionLogger?
    private let highlighter: Highlighter
    private var flushScheduled = false
    private var startedAt = Date()
    private var reconnectAttempts = 0
    private var reconnectTimer: Timer?
    private var closing = false

    /// Active command capture / config push (Device menu). Sees raw output before highlighting.
    var capture: CommandCapture?
    /// `terminal length 0` already sent on this connection.
    var pagingDisabled = false

    // Saved-password autofill: answers the first "password:" prompt of each connection.
    private var savedPassword: String?
    private var promptTail = ""

    init(host: HostEntry, settings: AppSettings) {
        self.host = host
        self.title = host.kind == .local ? "Local Shell" : host.displayName
        var opts = TerminalOptions.default
        opts.scrollback = settings.scrollbackLines
        opts.termName = "xterm-256color"
        view = BTTerminalView(frame: NSRect(x: 0, y: 0, width: 800, height: 500), font: nil, options: opts)
        highlighter = Highlighter(rules: settings.highlightRules, enabled: settings.highlightEnabled, theme: settings.terminalTheme)
        view.terminalDelegate = self
        view.session = self
        view.optionAsMetaKey = false
        apply(settings: settings)
    }

    var isSerial: Bool { host.kind == .serial }
    var isLogging: Bool { logger != nil }

    var kindLabel: String {
        switch host.kind {
        case .local: return "Local"
        case .ssh: return "SSH"
        case .telnet: return "Telnet"
        case .serial: return "Serial"
        }
    }

    // MARK: Appearance

    func apply(settings: AppSettings) {
        let size = CGFloat(settings.fontSize)
        let font = NSFont(name: settings.fontName, size: size) ?? NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
        if view.font != font { view.font = font }
        let t = settings.terminalTheme
        view.installColors(t.swiftTermPalette)
        view.nativeBackgroundColor = TerminalTheme.ns(t.background)
        view.superview?.layer?.backgroundColor = TerminalTheme.ns(t.background).cgColor   // padded margin
        view.nativeForegroundColor = TerminalTheme.ns(t.foreground)
        view.caretColor = TerminalTheme.ns(t.cursor)
        view.selectedTextBackgroundColor = TerminalTheme.ns(t.selection)
        view.setCursorStyle(settings.cursorShape.style(blink: settings.cursorBlink))
        view.changeScrollback(settings.scrollbackLines)
        highlighter.configure(rules: settings.highlightRules, enabled: settings.highlightEnabled, theme: t)
        objectWillChange.send()
    }

    // MARK: Lifecycle

    func start() {
        reconnectTimer?.invalidate(); reconnectTimer = nil
        reconnectCountdown = nil
        state = .connecting
        startedAt = Date()
        promptTail = ""
        pagingDisabled = false
        savedPassword = ((host.kind == .ssh || host.kind == .telnet) && host.savePassword) ? Keychain.password(account: host.keychainAccount) : nil

        let t: Transport
        switch host.kind {
        case .local:
            let shell = String(cString: getpwuid(getuid()).pointee.pw_shell)
            t = PTYTransport(executable: shell, args: [], execName: "-" + (shell as NSString).lastPathComponent, directory: NSHomeDirectory())
        case .ssh:
            t = PTYTransport(executable: "/usr/bin/ssh", args: sshArguments(), execName: "ssh")
            note("Connecting to \(host.summary)…")
        case .telnet:
            t = TelnetTransport(host: host.hostname, port: host.port)
            note("Connecting to \(host.hostname) port \(host.port) (Telnet — not encrypted)…")
        case .serial:
            t = SerialTransport(device: host.serialDevice, baud: host.baudRate)
            note("Opening \(host.serialDevice) at \(host.baudRate) baud (8-N-1). Press Enter to wake the console.")
        }
        t.windowSize = { [weak self] in
            guard let self else { return winsize(ws_row: 24, ws_col: 80, ws_xpixel: 0, ws_ypixel: 0) }
            let d = self.view.terminalDimensions
            return winsize(ws_row: UInt16(max(d.rows, 1)), ws_col: UInt16(max(d.cols, 1)), ws_xpixel: 0, ws_ypixel: 0)
        }
        t.onData = { [weak self] bytes in self?.received(bytes) }
        t.onExit = { [weak self] code in self?.ended(code) }
        transport = t
        do {
            try t.start()
            state = (host.kind == .ssh || host.kind == .telnet) ? .connecting : .connected
        } catch {
            transport = nil
            state = .failed(error.localizedDescription)
            note(error.localizedDescription, color: "203")
            note("Press Enter to try again.")
            return
        }
        if (host.logAutomatically || Store.shared.settings.logAllSessions) && logger == nil { startLogging() }
        logger?.write(text: "\n----- connected \(Date()) -----\n")
    }

    func sshArguments() -> [String] {
        var args = ["-o", "ServerAliveInterval=30", "-o", "ServerAliveCountMax=3"]
        if host.legacyAlgorithms {
            args += ["-o", "KexAlgorithms=+diffie-hellman-group14-sha1,diffie-hellman-group1-sha1,diffie-hellman-group-exchange-sha1",
                     "-o", "HostKeyAlgorithms=+ssh-rsa",
                     "-o", "PubkeyAcceptedAlgorithms=+ssh-rsa",
                     "-o", "Ciphers=+aes128-cbc,aes256-cbc,3des-cbc"]
        }
        args += Self.splitArgs(host.extraArgs)
        if let alias = host.sshConfigAlias {
            args.append(alias)
        } else {
            if host.port != 22 { args += ["-p", String(host.port)] }
            if !host.username.isEmpty { args += ["-l", host.username] }
            args += ["--", host.hostname]
        }
        return args
    }

    static func splitArgs(_ s: String) -> [String] {
        var out: [String] = []; var cur = ""; var quote: Character? = nil
        for c in s {
            if let q = quote { if c == q { quote = nil } else { cur.append(c) } }
            else if c == "\"" || c == "'" { quote = c }
            else if c == " " { if !cur.isEmpty { out.append(cur); cur = "" } }
            else { cur.append(c) }
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }

    func reconnect() {
        if state.isLive {
            closing = true
            transport?.stop()
            closing = false
        }
        transport = nil
        note("Reconnecting…")
        start()
    }

    /// Called when the pane or tab is closed.
    func close() {
        closing = true
        reconnectTimer?.invalidate()
        transport?.stop()
        transport = nil
        stopLogging()
    }

    func sendBreak() {
        (transport as? SerialTransport)?.sendBreak()
    }

    private func ended(_ code: Int32?) {
        guard state != .ended(code) else { return }
        if let flushed = Optional(highlighter.flush()), !flushed.isEmpty { view.feed(byteArray: flushed[...]) }
        state = .ended(code)
        logger?.write(text: "\n----- disconnected \(Date()) -----\n")
        transport = nil
        guard !closing else { return }
        if host.kind == .local {
            note("Shell exited. Press Enter to start a new one.")
            return
        }
        if sawLegacyRefusal {
            sawLegacyRefusal = false
            if !legacyRetried {
                // Old switches/controllers only speak SHA-1 era algorithms. Allow them for this host and retry.
                legacyRetried = true
                host.legacyAlgorithms = true
                let store = Store.shared
                if store.hosts.contains(where: { $0.id == host.id }) { store.upsert(host) }
                note("This device only supports older SSH algorithms. Turned on \"Older device\" for this host and retrying…", color: "221")
                start()
                return
            }
        }
        if sawNoRoute {
            sawNoRoute = false
            note("Tip: if this device is on your local network, macOS may be blocking BetterTerm. Open System Settings > Privacy & Security > Local Network and switch on BetterTerm, then press Enter.", color: "221")
        }
        let codeText = code.map { "exit code \($0)" } ?? "signal"
        note("Disconnected (\(codeText)).", color: code == 0 ? "245" : "203")
        let unexpected = code != 0
        if host.autoReconnect && unexpected && reconnectAttempts < 50 {
            reconnectAttempts += 1
            scheduleAutoReconnect(seconds: min(5 * reconnectAttempts, 30))
        } else {
            note("Press Enter to reconnect, or close the tab.")
        }
    }

    private func scheduleAutoReconnect(seconds: Int) {
        reconnectCountdown = seconds
        note("Auto-reconnect in \(seconds)s (attempt \(reconnectAttempts)). Press Esc to cancel, Enter to reconnect now.")
        reconnectTimer?.invalidate()
        reconnectTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let c = self.reconnectCountdown else { return }
                if c <= 1 { self.reconnectTimer?.invalidate(); self.start() } else { self.reconnectCountdown = c - 1 }
            }
        }
    }

    // MARK: Data in

    private func received(_ bytes: ArraySlice<UInt8>) {
        logger?.append(bytes)
        capture?.append(bytes)
        if !sawNoRoute, state == .connecting, String(decoding: bytes, as: UTF8.self).contains("No route to host") { sawNoRoute = true }
        if host.kind == .ssh, !host.legacyAlgorithms, !sawLegacyRefusal {
            let t = String(decoding: bytes, as: UTF8.self)
            if t.contains("Unable to negotiate") || t.contains("no matching key exchange method")
                || t.contains("no matching host key type") || t.contains("no matching cipher") { sawLegacyRefusal = true }
        }
        if savedPassword != nil { checkPasswordPrompt(bytes) }
        let out = highlighter.process(bytes)
        if !out.isEmpty { view.feed(byteArray: out[...]) }
        if highlighter.hasPending && !flushScheduled {
            flushScheduled = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in
                guard let self else { return }
                self.flushScheduled = false
                let rest = self.highlighter.flush()
                if !rest.isEmpty { self.view.feed(byteArray: rest[...]) }
            }
        }
        if state == .connecting { markConnectedSoon() }
    }

    private var connectCheckScheduled = false
    private func markConnectedSoon() {
        guard !connectCheckScheduled else { return }
        connectCheckScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            guard let self else { return }
            self.connectCheckScheduled = false
            if self.state == .connecting, self.transport != nil {
                self.state = .connected
                self.reconnectAttempts = 0
                self.workspace?.recordConnected(self)
            }
        }
    }

    private var sawNoRoute = false
    /// ssh refused an old device's algorithms ("Unable to negotiate ... Their offer: ...").
    private var sawLegacyRefusal = false
    private var legacyRetried = false

    private func checkPasswordPrompt(_ bytes: ArraySlice<UInt8>) {
        let text = String(decoding: bytes, as: UTF8.self).lowercased()
        promptTail = String((promptTail + text).suffix(120))
        let trimmed = promptTail.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasSuffix("password:") && !trimmed.contains("passphrase") {
            if let pw = savedPassword {
                transport?.send(Array((pw + "\r").utf8)[...])
                savedPassword = nil   // only once per connection: a wrong password falls back to typing
                promptTail = ""
            }
        }
        if Date().timeIntervalSince(startedAt) > 120 { savedPassword = nil }
    }

    /// Prints a status line in the terminal (not sent to the remote side).
    func note(_ text: String, color: String = "244") {
        view.feed(text: "\r\n\u{1b}[38;5;\(color)m[BetterTerm] \(text)\u{1b}[0m\r\n")
    }

    // MARK: Data out

    /// Sends bytes to this session's remote side (used by broadcast and snippets).
    func sendToRemote(_ bytes: ArraySlice<UInt8>) {
        guard state.isLive else { return }
        transport?.send(bytes)
    }

    func sendText(_ text: String) {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n", with: "\r")
        workspace?.dispatchInput(from: self, Array(normalized.utf8)[...]) ?? sendToRemote(Array(normalized.utf8)[...])
    }

    // MARK: Logging

    func startLogging() {
        guard logger == nil else { return }
        do {
            let l = try SessionLogger(folder: Store.shared.settings.logFolder, name: host.kind == .local ? "Local" : host.displayName)
            l.columns = { [weak self] in self?.view.terminalDimensions.cols ?? 80 }
            logger = l
            logURL = l.url
            objectWillChange.send()
        } catch {
            showToast("Could not start logging: \(error.localizedDescription)")
        }
    }

    func stopLogging() {
        logger?.close()
        logger = nil
        logURL = nil
    }

    func toggleLogging() {
        if isLogging {
            let url = logURL
            stopLogging()
            if let url { showToast("Log saved: \(url.lastPathComponent)") }
        } else {
            startLogging()
            if let url = logURL { showToast("Logging to \(url.lastPathComponent)") }
        }
    }

    /// Shows a notice that stays until replaced (for long-running Device commands).
    func showStatus(_ text: String) {
        toastTimer?.invalidate()
        toast = text
    }

    func showToast(_ text: String) {
        toast = text
        toastTimer?.invalidate()
        toastTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.toast = nil }
        }
    }

    // MARK: TerminalViewDelegate

    nonisolated func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
        MainActor.assumeIsolated {
            size = (newCols, newRows)
            transport?.resized()
        }
    }

    nonisolated func setTerminalTitle(source: TerminalView, title: String) {
        MainActor.assumeIsolated {
            if host.kind == .local, !title.isEmpty { self.title = title }
        }
    }

    nonisolated func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

    nonisolated func send(source: TerminalView, data: ArraySlice<UInt8>) {
        MainActor.assumeIsolated {
            if !state.isLive {
                if data.contains(0x0d) {
                    reconnectAttempts = 0
                    reconnect()
                } else if data.first == 0x1b, reconnectCountdown != nil {
                    reconnectTimer?.invalidate(); reconnectCountdown = nil
                    note("Auto-reconnect cancelled. Press Enter to reconnect.")
                }
                return
            }
            if let ws = workspace { ws.dispatchInput(from: self, data) } else { transport?.send(data) }
        }
    }

    nonisolated func scrolled(source: TerminalView, position: Double) {}

    nonisolated func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {
        MainActor.assumeIsolated {
            if let url = URL(string: link), ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    nonisolated func clipboardCopy(source: TerminalView, content: Data) {
        MainActor.assumeIsolated {
            if let s = String(data: content, encoding: .utf8) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(s, forType: .string)
            }
        }
    }

    nonisolated func clipboardRead(source: TerminalView) -> Data? { nil }

    nonisolated func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}

    nonisolated func selectionFinished(source: TerminalView) {
        MainActor.assumeIsolated {
            if Store.shared.settings.copyOnSelect { view.copy(self) }
        }
    }

    nonisolated func iTermContent(source: TerminalView, content: ArraySlice<UInt8>) {}
    nonisolated func progressReport(source: TerminalView, report: Terminal.ProgressReport) {}
    nonisolated func notification(source: TerminalView, title: String, body: String) {}
}

/// Terminal view that knows its session and offers a right-click menu.
final class BTTerminalView: TerminalView {
    weak var session: TermSession?

    override func menu(for event: NSEvent) -> NSMenu? {
        let m = NSMenu()
        m.addItem(withTitle: "Copy", action: #selector(copy(_:)), keyEquivalent: "")
        m.addItem(withTitle: "Paste", action: #selector(paste(_:)), keyEquivalent: "")
        m.addItem(withTitle: "Select All", action: #selector(selectAllText), keyEquivalent: "")
        m.addItem(withTitle: "Open Selection in ConfigPad", action: #selector(openSelectionInConfigPad), keyEquivalent: "")
        m.addItem(.separator())
        let snips = NSMenuItem(title: "Send Snippet", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for s in Store.shared.snippets {
            let item = NSMenuItem(title: s.name, action: #selector(sendSnippet(_:)), keyEquivalent: "")
            item.representedObject = s.text
            item.target = self
            sub.addItem(item)
        }
        snips.submenu = sub
        m.addItem(snips)
        if session?.host.kind != .local {
            m.addItem(.separator())
            m.addItem(withTitle: "Open Running Config in ConfigPad", action: #selector(openRunningConfig), keyEquivalent: "")
            m.addItem(withTitle: "Back Up Running Config", action: #selector(backUpConfig), keyEquivalent: "")
            m.addItem(withTitle: "Compare with Last Backup", action: #selector(compareBackup), keyEquivalent: "")
            m.addItem(withTitle: "Push Config…", action: #selector(pushConfigSheet), keyEquivalent: "")
        }
        m.addItem(.separator())
        m.addItem(withTitle: "Clear Scrollback", action: #selector(clearAll), keyEquivalent: "")
        m.addItem(withTitle: (session?.isLogging ?? false) ? "Stop Logging" : "Start Logging", action: #selector(toggleLog), keyEquivalent: "")
        m.addItem(withTitle: "Reconnect", action: #selector(reconnectSession), keyEquivalent: "")
        if session?.isSerial == true {
            m.addItem(withTitle: "Send Break", action: #selector(sendBreakSignal), keyEquivalent: "")
        }
        for item in m.items where item.target == nil && item.action != #selector(copy(_:)) && item.action != #selector(paste(_:)) {
            item.target = self
        }
        return m
    }

    /// SwiftTerm disables every menu action it doesn't know, so BetterTerm's own items must be enabled here.
    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        switch item.action {
        case #selector(selectAllText), #selector(clearAll), #selector(toggleLog),
             #selector(reconnectSession), #selector(sendSnippet(_:)), #selector(pushConfigSheet):
            return true
        case #selector(openSelectionInConfigPad):
            return !(getSelection() ?? "").isEmpty
        case #selector(openRunningConfig), #selector(backUpConfig), #selector(compareBackup):
            return session?.state.isLive ?? false
        case #selector(sendBreakSignal):
            return session?.isSerial ?? false
        default:
            return super.validateUserInterfaceItem(item)
        }
    }

    @objc func selectAllText() { selectAll() }
    @objc func openSelectionInConfigPad() { withFocus { $0.openSelectionInConfigPad() } }
    @objc func openRunningConfig() { withFocus { $0.openRunningConfig() } }
    @objc func backUpConfig() { withFocus { $0.backUpRunningConfig() } }
    @objc func compareBackup() { withFocus { $0.compareWithLastBackup() } }
    @objc func pushConfigSheet() {
        withFocus { $0.pushRequest = PushRequest(text: NSPasteboard.general.string(forType: .string) ?? "", source: "Clipboard") }
    }
    private func withFocus(_ f: (Workspace) -> Void) {
        guard let s = session, let ws = s.workspace else { return }
        ws.focus(s, makeFirstResponder: false)
        f(ws)
    }
    @objc func clearAll() {
        clearScrollback()
        session?.sendToRemote([0x0c][...])   // Ctrl-L redraws the prompt
    }
    @objc func toggleLog() { session?.toggleLogging() }
    @objc func reconnectSession() { session?.reconnect() }
    @objc func sendBreakSignal() { session?.sendBreak() }
    @objc func sendSnippet(_ sender: NSMenuItem) {
        if let t = sender.representedObject as? String { session?.sendText(t + "\n") }
    }
}
