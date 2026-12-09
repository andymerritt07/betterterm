import AppKit
import SwiftUI

// MARK: - Output capture

/// Collects what a device sends while a Device-menu command runs.
@MainActor
final class CommandCapture {
    private var bytes: [UInt8] = []
    private(set) var lastData = Date()

    func append(_ b: ArraySlice<UInt8>) {
        bytes.append(contentsOf: b)
        lastData = Date()
    }

    func reset() {
        bytes.removeAll()
        lastData = Date()
    }

    /// Received text with escape sequences, carriage returns and backspaces resolved.
    var text: String { DeviceText.clean(String(decoding: bytes, as: UTF8.self)) }
}

enum DeviceText {
    private static let escapes = try! NSRegularExpression(
        pattern: "\u{1b}(?:\\[[0-9;?]*[ -/]*[@-~]|\\][^\u{07}\u{1b}]*(?:\u{07}|\u{1b}\\\\)|[()][0-9A-Za-z]|[=>78])")

    static func clean(_ s: String) -> String {
        let ns = s as NSString
        let noEsc = escapes.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: ns.length), withTemplate: "")
        // Work on scalars: Swift treats "\r\n" as one Character.
        var out = String.UnicodeScalarView()
        for c in noEsc.unicodeScalars {
            switch c {
            case "\r", "\u{07}", "\u{00}": continue
            case "\u{08}": if let last = out.last, last != "\n" { out.removeLast() }
            default: out.append(c)
            }
        }
        return String(out)
    }

    static func lastLine(_ s: String) -> String {
        String(s.split(separator: "\n", omittingEmptySubsequences: false).last ?? "")
    }

    /// The device prompt (e.g. `WLC-01#`) if the text ends at one.
    static func prompt(fromTail s: String) -> String? {
        let p = lastLine(s).trimmingCharacters(in: .whitespaces)
        guard (2...80).contains(p.count), let end = p.last, end == "#" || end == ">",
              !p.contains(" ") else { return nil }
        return p
    }

    /// Hostname part of a prompt, without `(config…)` and the trailing `#`/`>`.
    static func hostPart(of prompt: String) -> String {
        var p = String(prompt.dropLast())
        if let paren = p.firstIndex(of: "(") { p = String(p[..<paren]) }
        return p
    }

    static func promptRegex(for prompt: String) -> NSRegularExpression {
        let host = NSRegularExpression.escapedPattern(for: hostPart(of: prompt))
        return try! NSRegularExpression(pattern: "^\(host)(?:\\([^)]*\\))?[#>]\\s*$")
    }

    static func isAtPrompt(_ text: String, _ re: NSRegularExpression) -> Bool {
        let line = lastLine(text)
        return re.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) != nil
    }

    /// Command output without the echoed command line and the closing prompt.
    static func body(_ text: String) -> String {
        var lines = text.components(separatedBy: "\n")
        if !lines.isEmpty { lines.removeFirst() }    // echoed command
        if !lines.isEmpty { lines.removeLast() }     // prompt
        while let f = lines.first, f.trimmingCharacters(in: .whitespaces).isEmpty { lines.removeFirst() }
        while let l = lines.last, l.trimmingCharacters(in: .whitespaces).isEmpty { lines.removeLast() }
        return lines.joined(separator: "\n") + "\n"
    }
}

// MARK: - Session commands

enum DeviceError: LocalizedError {
    case notConnected, busy, noPrompt, configMode, needsEnable, timeout(String), rejected(String)

    var errorDescription: String? {
        switch self {
        case .notConnected: return "This session isn't connected."
        case .busy: return "Another device command is still running in this session."
        case .noPrompt: return "Couldn't find the device prompt. Make sure the session is sitting at a CLI prompt (like WLC#)."
        case .configMode: return "The device is in configuration mode. Type end first."
        case .needsEnable: return "This needs privileged mode (a # prompt). Type enable first."
        case .timeout(let c): return "Timed out waiting for “\(c)” to finish."
        case .rejected(let line): return "The device rejected the command: \(line)"
        }
    }
}

extension TermSession {
    /// Waits until output has been quiet for `idle` seconds.
    private func waitIdle(_ cap: CommandCapture, idle: TimeInterval, timeout: TimeInterval) async throws {
        let start = Date()
        while Date().timeIntervalSince(cap.lastData) < idle {
            guard state.isLive else { throw DeviceError.notConnected }
            if Date().timeIntervalSince(start) > timeout { break }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    /// Waits until the prompt comes back, answering `--More--` if paging is still on.
    private func waitForPrompt(_ cap: CommandCapture, _ re: NSRegularExpression,
                               timeout: TimeInterval, label: String) async throws {
        let start = Date()
        while true {
            try await Task.sleep(nanoseconds: 100_000_000)
            guard state.isLive else { throw DeviceError.notConnected }
            let text = cap.text
            let tail = DeviceText.lastLine(text)
            if tail.contains("--More--") || tail.contains("-- More --") {
                sendToRemote(Array(" ".utf8)[...])
                continue
            }
            if DeviceText.isAtPrompt(text, re), Date().timeIntervalSince(cap.lastData) > 0.3 { return }
            if Date().timeIntervalSince(start) > timeout { throw DeviceError.timeout(label) }
        }
    }

    /// Finds the prompt by pressing Enter and reading what comes back.
    private func detectPrompt(_ cap: CommandCapture) async throws -> String {
        cap.reset()
        sendToRemote(Array("\r".utf8)[...])
        try await Task.sleep(nanoseconds: 300_000_000)
        try await waitIdle(cap, idle: 0.5, timeout: 8)
        guard let p = DeviceText.prompt(fromTail: cap.text) else { throw DeviceError.noPrompt }
        return p
    }

    /// Runs one CLI command and returns just its output.
    func runCaptured(_ command: String, privileged: Bool = false, timeout: TimeInterval = 180) async throws -> String {
        guard state == .connected else { throw DeviceError.notConnected }
        guard capture == nil else { throw DeviceError.busy }
        let cap = CommandCapture()
        capture = cap
        defer { capture = nil }

        let prompt = try await detectPrompt(cap)
        if prompt.contains("(config") { throw DeviceError.configMode }
        if privileged && prompt.hasSuffix(">") { throw DeviceError.needsEnable }
        let re = DeviceText.promptRegex(for: prompt)

        if !pagingDisabled {
            cap.reset()
            sendToRemote(Array("terminal length 0\r".utf8)[...])
            try await waitForPrompt(cap, re, timeout: 10, label: "terminal length 0")
            pagingDisabled = true
        }

        cap.reset()
        sendToRemote(Array((command + "\r").utf8)[...])
        try await waitForPrompt(cap, re, timeout: timeout, label: command)
        let out = DeviceText.body(cap.text)
        let first = out.trimmingCharacters(in: .whitespacesAndNewlines)
        if first.hasPrefix("% Invalid") || first.hasPrefix("% Incomplete") || first.hasPrefix("% Ambiguous") {
            throw DeviceError.rejected(String(first.prefix(while: { $0 != "\n" })))
        }
        return out
    }

    /// Sends config lines one at a time, waiting for the prompt after each.
    /// Returns the device's error lines (`% …`), if any.
    func pushConfig(_ lines: [String], enterConfigMode: Bool, saveAfter: Bool,
                    progress: @escaping (Int, Int) -> Void) async throws -> [String] {
        guard state == .connected else { throw DeviceError.notConnected }
        guard capture == nil else { throw DeviceError.busy }
        let cap = CommandCapture()
        capture = cap
        defer { capture = nil }

        let prompt = try await detectPrompt(cap)
        if prompt.hasSuffix(">") { throw DeviceError.needsEnable }
        let re = DeviceText.promptRegex(for: prompt)

        var all = lines
        if enterConfigMode {
            if !prompt.contains("(config") { all.insert("configure terminal", at: 0) }
            all.append("end")
        }
        if saveAfter { all.append("write memory") }

        var errors: [String] = []
        for (i, line) in all.enumerated() {
            guard state.isLive else { throw DeviceError.notConnected }
            cap.reset()
            sendToRemote(Array((line + "\r").utf8)[...])
            progress(i + 1, all.count)
            // Banners and other multi-line input don't return to a prompt; don't stall on them.
            try? await waitForPrompt(cap, re, timeout: line.hasPrefix("write") ? 60 : 4, label: line)
            for l in DeviceText.body(cap.text + "\n").components(separatedBy: "\n")
            where l.trimmingCharacters(in: .whitespaces).hasPrefix("%") {
                errors.append("\(line)  →  \(l.trimmingCharacters(in: .whitespaces))")
            }
        }
        return errors
    }
}

// MARK: - Files

enum DeviceFiles {
    static var backupsRoot: URL {
        URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Documents/BetterTerm Backups", isDirectory: true)
    }
    static var capturesRoot: URL {
        URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Documents/BetterTerm Captures", isDirectory: true)
    }

    static func safe(_ s: String) -> String {
        let bad = CharacterSet(charactersIn: "/\\:?%*|\"<>\n\r\t")
        return s.components(separatedBy: bad).joined(separator: "-").trimmingCharacters(in: .whitespaces)
    }

    static func stamp() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        return f.string(from: Date())
    }

    static func folder(_ root: URL, host: HostEntry) throws -> URL {
        let dir = root.appendingPathComponent(safe(host.displayName), isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func write(_ text: String, root: URL, host: HostEntry, label: String, ext: String) throws -> URL {
        let dir = try folder(root, host: host)
        let url = dir.appendingPathComponent("\(safe(host.displayName))_\(safe(label))_\(stamp()).\(ext)")
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    static func latestBackup(for host: HostEntry) -> URL? {
        let dir = backupsRoot.appendingPathComponent(safe(host.displayName), isDirectory: true)
        let files = (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return files.filter { $0.pathExtension == "cfg" }.max { a, b in
            let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return da < db
        }
    }
}

// MARK: - ConfigPad hand-off

enum ConfigPadBridge {
    static let bundleID = "local.netedit"
    static let homepage = URL(string: "https://github.com/andymerritt07/configpad")!
    static let installCommand = "curl -fsSL https://raw.githubusercontent.com/andymerritt07/configpad/main/install.sh | bash"
    static var appURL: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }
    static var isInstalled: Bool { appURL != nil }

    /// Folder ConfigPad uses to hand text to BetterTerm (Push Config).
    static var handoffFolder: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NetEdit/Handoff", isDirectory: true)
    }

    private static func send(_ comps: URLComponents) {
        guard let url = comps.url, let app = appURL else { return }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: cfg)
    }

    /// Opens a file in ConfigPad exactly as saved (no automatic MAC conversion), or in the default editor.
    static func open(_ file: URL) {
        guard isInstalled else { NSWorkspace.shared.open(file); return }
        var c = URLComponents()
        c.scheme = "netedit"; c.host = "open"
        c.queryItems = [URLQueryItem(name: "file", value: file.path), URLQueryItem(name: "raw", value: "1")]
        send(c)
    }

    /// Opens ConfigPad with a new document, optionally filled with `text`.
    static func newDocument(text: String? = nil) -> Bool {
        guard isInstalled else { return false }
        var c = URLComponents()
        c.scheme = "netedit"; c.host = "new"
        if let text, !text.isEmpty {
            let dir = handoffFolder
            let file = dir.appendingPathComponent(UUID().uuidString + ".txt")
            do {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try text.write(to: file, atomically: true, encoding: .utf8)
            } catch { return false }
            c.queryItems = [URLQueryItem(name: "file", value: file.path)]
        }
        send(c)
        return true
    }

    static func compare(old: URL, oldName: String, new: URL, newName: String) -> Bool {
        guard isInstalled else { return false }
        var c = URLComponents()
        c.scheme = "netedit"; c.host = "compare"
        c.queryItems = [
            URLQueryItem(name: "old", value: old.path), URLQueryItem(name: "oldName", value: oldName),
            URLQueryItem(name: "new", value: new.path), URLQueryItem(name: "newName", value: newName),
        ]
        send(c)
        return true
    }
}

// MARK: - Workspace actions

struct PushRequest: Identifiable {
    let id = UUID()
    var text: String
    var source: String
}

extension Workspace {
    private func liveDevice() -> TermSession? {
        guard let s = focusedSession, s.host.kind != .local else {
            alert("Select a connected device session first.",
                  info: "Device commands work in SSH, Telnet and serial sessions sitting at a CLI prompt.")
            return nil
        }
        return s
    }

    /// Offers to install ConfigPad (the companion editor) when a Device command needs it.
    func offerConfigPad(_ title: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = "ConfigPad is a free text editor for network engineers that works with BetterTerm: "
            + "MAC conversion and vendor lookup, config coloring and section-by-section compare.\n\n"
            + "Install ConfigPad opens a local shell tab and runs its one-line installer. Try again once it has opened."
        a.addButton(withTitle: "Install ConfigPad")
        a.addButton(withTitle: "Learn More")
        a.addButton(withTitle: "Cancel")
        switch a.runModal() {
        case .alertFirstButtonReturn:
            openLocalShell()
            guard let shell = focusedSession else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                shell.sendToRemote(Array((ConfigPadBridge.installCommand + "\r").utf8)[...])
            }
        case .alertSecondButtonReturn:
            NSWorkspace.shared.open(ConfigPadBridge.homepage)
        default: break
        }
    }

    private func alert(_ title: String, info: String = "") {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = info
        a.runModal()
    }

    private func run(_ s: TermSession, status: String, _ work: @escaping () async throws -> Void) {
        s.showStatus(status)
        Task { @MainActor in
            do {
                try await work()
            } catch {
                s.showToast("Failed")
                self.alert(error.localizedDescription)
            }
        }
    }

    func captureCommand(_ command: String) {
        guard let s = liveDevice() else { return }
        let cmd = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cmd.isEmpty else { return }
        run(s, status: "Running \(cmd)…") {
            let out = try await s.runCaptured(cmd)
            let url = try DeviceFiles.write(out, root: DeviceFiles.capturesRoot, host: s.host, label: cmd, ext: "txt")
            s.showToast("Captured \(cmd)")
            ConfigPadBridge.open(url)
        }
    }

    func openRunningConfig() {
        guard let s = liveDevice() else { return }
        run(s, status: "Reading running config…") {
            let out = try await s.runCaptured("show running-config", privileged: true)
            let url = try DeviceFiles.write(out, root: DeviceFiles.capturesRoot, host: s.host, label: "running-config", ext: "cfg")
            s.showToast("Running config captured")
            ConfigPadBridge.open(url)
        }
    }

    func backUpRunningConfig() {
        guard let s = liveDevice() else { return }
        run(s, status: "Backing up running config…") {
            let out = try await s.runCaptured("show running-config", privileged: true)
            let url = try DeviceFiles.write(out, root: DeviceFiles.backupsRoot, host: s.host, label: "running-config", ext: "cfg")
            s.showToast("Saved \(url.lastPathComponent)")
        }
    }

    func compareWithLastBackup() {
        guard let s = liveDevice() else { return }
        guard let backup = DeviceFiles.latestBackup(for: s.host) else {
            let a = NSAlert()
            a.messageText = "No backup yet for \(s.host.displayName)"
            a.informativeText = "Back up the running config first; later comparisons are made against the newest backup."
            a.addButton(withTitle: "Back Up Now")
            a.addButton(withTitle: "Cancel")
            if a.runModal() == .alertFirstButtonReturn { backUpRunningConfig() }
            return
        }
        guard ConfigPadBridge.isInstalled else {
            return offerConfigPad("Comparing needs ConfigPad.")
        }
        run(s, status: "Reading running config…") {
            let out = try await s.runCaptured("show running-config", privileged: true)
            let url = try DeviceFiles.write(out, root: DeviceFiles.capturesRoot, host: s.host, label: "running-config", ext: "cfg")
            s.showToast("Comparing with \(backup.lastPathComponent)")
            _ = ConfigPadBridge.compare(old: backup, oldName: "Backup " + backup.lastPathComponent,
                                      new: url, newName: "Running config (now)")
        }
    }

    func openConfigPad(text: String? = nil) {
        if !ConfigPadBridge.newDocument(text: text) {
            offerConfigPad("ConfigPad isn't installed.")
        }
    }

    func openSelectionInConfigPad() {
        guard let s = focusedSession else { return }
        let sel = s.view.getSelection() ?? ""
        guard !sel.isEmpty else {
            return alert("Select some text in the terminal first.")
        }
        openConfigPad(text: sel)
    }

    func openFolder(_ root: URL) {
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        if let s = focusedSession, s.host.kind != .local,
           let dir = try? DeviceFiles.folder(root, host: s.host) {
            NSWorkspace.shared.open(dir)
        } else {
            NSWorkspace.shared.open(root)
        }
    }

    /// Handles betterterm:// URLs (from ConfigPad's "Send to BetterTerm").
    func handle(url: URL) {
        guard url.scheme == "betterterm", url.host == "push",
              let path = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "file" })?.value else { return }
        // Only accept files ConfigPad wrote into its hand-off folder.
        let file = URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL
        let allowed = ConfigPadBridge.handoffFolder.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        guard file.path.hasPrefix(allowed), let text = try? String(contentsOf: file, encoding: .utf8) else { return }
        try? FileManager.default.removeItem(at: file)
        NSApp.activate(ignoringOtherApps: true)
        pushRequest = PushRequest(text: text, source: "ConfigPad")
    }
}

// MARK: - Sheets

struct CaptureCommandSheet: View {
    @EnvironmentObject var ws: Workspace
    @Environment(\.dismiss) var dismiss
    @AppStorage("lastCaptureCommand") private var command = "show running-config"

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Capture Command Output").font(.title3.bold())
            Text("Runs the command in \(ws.focusedSession?.host.displayName ?? "the current session") and opens just its output in ConfigPad. Paging is turned off for this session (terminal length 0).")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            TextField("Command", text: $command, prompt: Text("e.g. show wireless client summary"))
                .font(.system(size: 12, design: .monospaced))
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Capture") { dismiss(); ws.captureCommand(command) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(command.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 460)
    }
}

struct PushConfigSheet: View {
    @EnvironmentObject var ws: Workspace
    @Environment(\.dismiss) var dismiss
    @State var request: PushRequest
    @State private var targetID: UUID?
    @State private var configMode = true
    @State private var save = false

    private var targets: [TermSession] { ws.allSessions.filter { $0.host.kind != .local && $0.state == .connected } }
    private var lines: [String] {
        request.text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
            .map { $0.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression) }
            .filter { !$0.isEmpty && !$0.hasPrefix("!") }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Push Config").font(.title3.bold())
            Text(request.source == "ConfigPad" ? "Sent from ConfigPad. Check the lines below before sending them to a device."
                 : "Paste or type config lines to send to a device.")
                .font(.caption).foregroundStyle(.secondary)
            TextEditor(text: $request.text)
                .font(.system(size: 12, design: .monospaced))
                .frame(minHeight: 220)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))
            Picker("Send to", selection: $targetID) {
                if targets.isEmpty { Text("No connected device sessions").tag(UUID?.none) }
                ForEach(targets) { s in Text(s.host.displayName).tag(UUID?.some(s.id)) }
            }
            Toggle("Enter configuration mode first (configure terminal … end)", isOn: $configMode)
            Toggle("Save afterwards (write memory)", isOn: $save)
            HStack {
                Text("\(lines.count) line\(lines.count == 1 ? "" : "s") (comments and blank lines are skipped)")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Send") { send() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(lines.isEmpty || target == nil)
            }
        }
        .padding(20)
        .frame(width: 560)
        .onAppear {
            let first = lines.first?.lowercased() ?? ""
            configMode = !(first.hasPrefix("conf") || first.hasPrefix("show") || first.hasPrefix("do "))
            if let f = ws.focusedSession, targets.contains(where: { $0 === f }) { targetID = f.id }
            else { targetID = targets.first?.id }
        }
    }

    private var target: TermSession? { targets.first { $0.id == targetID } }

    private func send() {
        guard let s = target else { return }
        let toSend = lines, cfg = configMode, wr = save
        dismiss()
        ws.focus(s)
        s.showStatus("Sending config…")
        Task { @MainActor in
            do {
                let errors = try await s.pushConfig(toSend, enterConfigMode: cfg, saveAfter: wr) { i, n in
                    s.showStatus("Sending line \(i) of \(n)…")
                }
                if errors.isEmpty {
                    s.showToast("Sent \(toSend.count) line\(toSend.count == 1 ? "" : "s")")
                } else {
                    s.showToast("Sent with \(errors.count) error\(errors.count == 1 ? "" : "s")")
                    let a = NSAlert()
                    a.alertStyle = .warning
                    a.messageText = "The device reported \(errors.count) problem\(errors.count == 1 ? "" : "s")"
                    a.informativeText = errors.prefix(15).joined(separator: "\n")
                    a.runModal()
                }
            } catch {
                s.showToast("Failed")
                let a = NSAlert()
                a.messageText = error.localizedDescription
                a.runModal()
            }
        }
    }
}
