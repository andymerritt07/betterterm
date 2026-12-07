import AppKit
import SwiftUI

// MARK: - Host editor

struct HostEditor: View {
    @EnvironmentObject var ws: Workspace
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @State var host: HostEntry
    @State private var password = ""
    @State private var hadPassword = false
    @State private var devices: [String] = SerialTransport.availableDevices()

    init(host: HostEntry) {
        _host = State(initialValue: host)
    }

    var isNew: Bool { !store.hosts.contains { $0.id == host.id } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(isNew ? "New Saved Host" : "Edit \(host.displayName)").font(.title3.bold()).padding([.horizontal, .top], 20)
            Form {
                Section("General") {
                    TextField("Name", text: $host.name, prompt: Text("e.g. Core Switch 1"))
                    TextField("Folder", text: $host.folder, prompt: Text("e.g. Hospital / IDF-2"))
                    LabeledContent("Tab color") {
                        HStack(spacing: 8) {
                            ForEach(TabTag.allCases) { tag in
                                Button { host.tabTag = tag } label: {
                                    ZStack {
                                        Circle().fill(tag.color ?? Color.secondary.opacity(0.15)).frame(width: 18, height: 18)
                                        if tag == .none { Image(systemName: "slash.circle").font(.system(size: 12)).foregroundStyle(.secondary) }
                                        if host.tabTag == tag { Circle().stroke(Color.primary, lineWidth: 2).frame(width: 23, height: 23) }
                                    }
                                }
                                .buttonStyle(.plain).help(tag.label)
                            }
                        }
                    }
                    Picker("Connection type", selection: $host.kind) {
                        Text("SSH").tag(ConnectionKind.ssh)
                        Text("Telnet").tag(ConnectionKind.telnet)
                        Text("Serial console").tag(ConnectionKind.serial)
                        Text("Local shell").tag(ConnectionKind.local)
                    }
                }
                if host.kind == .ssh {
                    Section("SSH") {
                        if let alias = host.sshConfigAlias {
                            LabeledContent("From ~/.ssh/config") { Text("ssh \(alias)").font(.system(.body, design: .monospaced)) }
                            Button("Stop using ~/.ssh/config entry") { host.sshConfigAlias = nil }
                        } else {
                            TextField("Host name or IP", text: $host.hostname, prompt: Text("10.1.1.1"))
                            TextField("Port", value: $host.port, format: .number.grouping(.never))
                            TextField("Username", text: $host.username, prompt: Text("admin"))
                        }
                        Toggle("Save password in Keychain (typed automatically at the password prompt)", isOn: $host.savePassword)
                        if host.savePassword {
                            SecureField(hadPassword ? "Password (leave blank to keep the saved one)" : "Password", text: $password)
                        }
                        Toggle("Older device (allow legacy SSH algorithms, e.g. old IOS / WLC)", isOn: $host.legacyAlgorithms)
                        TextField("Extra ssh options", text: $host.extraArgs, prompt: Text("-o ProxyJump=jumphost"))
                    }
                }
                if host.kind == .telnet {
                    Section("Telnet") {
                        TextField("Host name or IP", text: $host.hostname, prompt: Text("10.1.1.1"))
                        TextField("Port", value: $host.port, format: .number.grouping(.never))
                        TextField("Username (for your reference)", text: $host.username)
                        Toggle("Save password in Keychain (typed automatically at the password prompt)", isOn: $host.savePassword)
                        if host.savePassword {
                            SecureField(hadPassword ? "Password (leave blank to keep the saved one)" : "Password", text: $password)
                        }
                        Label("Telnet is not encrypted. Prefer SSH where the device supports it.", systemImage: "exclamationmark.triangle")
                            .font(.caption).foregroundStyle(.orange)
                    }
                }
                if host.kind == .serial {
                    Section("Serial") {
                        Picker("Port", selection: $host.serialDevice) {
                            if host.serialDevice.isEmpty { Text("Choose…").tag("") }
                            ForEach(Array(Set(devices + [host.serialDevice]).filter { !$0.isEmpty }).sorted(), id: \.self) { Text($0).tag($0) }
                        }
                        Button("Refresh ports") { devices = SerialTransport.availableDevices() }
                        Picker("Speed (baud)", selection: $host.baudRate) {
                            ForEach(SerialTransport.baudRates, id: \.self) { Text("\($0)").tag($0) }
                        }
                    }
                }
                Section("Options") {
                    Toggle("Log this session to a file automatically", isOn: $host.logAutomatically)
                    if host.kind != .local {
                        Toggle("Reconnect automatically if the connection drops", isOn: $host.autoReconnect)
                    }
                    TextField("Notes", text: $host.notes, axis: .vertical).lineLimit(2...4)
                }
            }
            .formStyle(.grouped)
            HStack {
                if !isNew {
                    Button("Delete", role: .destructive) { store.delete(host); dismiss() }
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { save(); dismiss() }
                Button("Save & Connect") { save(); dismiss(); ws.open(host) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!valid)
            }
            .padding(20)
        }
        .frame(width: 520, height: 600)
        .onAppear { hadPassword = Keychain.hasPassword(account: host.keychainAccount) }
        .onChange(of: host.kind) { old, new in
            if new == .telnet && host.port == 22 { host.port = 23 }
            if new == .ssh && host.port == 23 { host.port = 22 }
        }
    }

    var valid: Bool {
        switch host.kind {
        case .telnet: return !host.hostname.trimmingCharacters(in: .whitespaces).isEmpty
        case .ssh: return !host.hostname.trimmingCharacters(in: .whitespaces).isEmpty || host.sshConfigAlias != nil
        case .serial: return !host.serialDevice.isEmpty
        case .local: return true
        }
    }

    private func save() {
        host.hostname = host.hostname.trimmingCharacters(in: .whitespaces)
        if host.name.trimmingCharacters(in: .whitespaces).isEmpty { host.name = host.summary }
        if host.savePassword {
            if !password.isEmpty { Keychain.setPassword(password, account: host.keychainAccount) }
        } else {
            Keychain.delete(account: host.keychainAccount)
        }
        password = ""
        store.upsert(host)
    }
}

// MARK: - Snippet editor

struct SnippetEditor: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @State var snippet: Snippet

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(store.snippets.contains { $0.id == snippet.id } ? "Edit Snippet" : "New Snippet").font(.title3.bold())
            TextField("Name", text: $snippet.name, prompt: Text("e.g. Show trunk ports"))
            TextField("Folder", text: $snippet.folder, prompt: Text("e.g. Cisco"))
            Text("Commands (one per line — each line is sent followed by Enter):").font(.caption).foregroundStyle(.secondary)
            TextEditor(text: $snippet.text)
                .font(.system(size: 12, design: .monospaced))
                .frame(minHeight: 140)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    if snippet.name.isEmpty { snippet.name = String(snippet.text.prefix(30)) }
                    if let i = store.snippets.firstIndex(where: { $0.id == snippet.id }) { store.snippets[i] = snippet } else { store.snippets.append(snippet) }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(snippet.text.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 460, height: 380)
    }
}

// MARK: - Serial quick connect

struct SerialConnectSheet: View {
    @EnvironmentObject var ws: Workspace
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @State private var devices = SerialTransport.availableDevices()
    @State private var device = ""
    @State private var baud = 9600
    @State private var log = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Serial Console").font(.title3.bold())
            Text("Plug in your USB console cable. Cisco consoles normally use 9600 baud, 8-N-1, no flow control.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if devices.isEmpty {
                Label("No serial ports found. Plug in the adapter and click Refresh. Some adapters need a driver (e.g. Prolific or FTDI).", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            Form {
                Picker("Port", selection: $device) {
                    ForEach(devices, id: \.self) { Text($0.replacingOccurrences(of: "/dev/", with: "")).tag($0) }
                }
                Picker("Speed (baud)", selection: $baud) {
                    ForEach(SerialTransport.baudRates, id: \.self) { Text("\($0)").tag($0) }
                }
                Toggle("Log to file", isOn: $log)
            }
            HStack {
                Button("Refresh") { devices = SerialTransport.availableDevices(); if device.isEmpty { device = devices.first ?? "" } }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save as Host…") { dismiss(); ws.editingHost = entry() }.disabled(device.isEmpty)
                Button("Connect") { ws.open(entry()); dismiss() }
                    .keyboardShortcut(.defaultAction).disabled(device.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 480)
        .onAppear { device = devices.first(where: { $0.lowercased().contains("usb") }) ?? devices.first ?? "" }
    }

    private func entry() -> HostEntry {
        var h = HostEntry()
        h.kind = .serial; h.serialDevice = device; h.baudRate = baud; h.logAutomatically = log
        h.name = "Console " + device.replacingOccurrences(of: "/dev/cu.", with: "")
        h.folder = "Serial"
        return h
    }
}

// MARK: - Settings

struct SettingsView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        TabView {
            AppearanceSettings()
                .tabItem { Label("Appearance", systemImage: "paintpalette") }

            Form {
                Stepper("Scrollback: \(store.settings.scrollbackLines) lines", value: $store.settings.scrollbackLines, in: 1000...200000, step: 5000)
                Toggle("Copy text as soon as it is selected (like PuTTY)", isOn: $store.settings.copyOnSelect)
                Toggle("Ask before closing a connected session", isOn: $store.settings.confirmCloseConnected)
            }
            .formStyle(.grouped)
            .tabItem { Label("General", systemImage: "gearshape") }

            Form {
                Toggle("Log every session automatically", isOn: $store.settings.logAllSessions)
                Text("Or turn logging on for one session with the Log to File button, or for one host in its settings.")
                    .font(.caption).foregroundStyle(.secondary)
                LabeledContent("Log folder") {
                    HStack {
                        Text(store.settings.logFolder).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                        Button("Change…") { chooseFolder() }
                        Button("Open") {
                            try? FileManager.default.createDirectory(atPath: store.settings.logFolder, withIntermediateDirectories: true)
                            NSWorkspace.shared.open(URL(fileURLWithPath: store.settings.logFolder))
                        }
                    }
                }
                Text("Logs are plain text with colors and control codes removed — one file per session, named after the host and time. Passwords you type are not echoed by the device, so they don't appear in logs.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .formStyle(.grouped)
            .tabItem { Label("Logging", systemImage: "doc.text") }

            HighlightSettings()
                .tabItem { Label("Highlighting", systemImage: "paintbrush") }
        }
        .frame(width: 680, height: 600)
        .preferredColorScheme(store.settings.matchWindowToTheme ? (store.settings.terminalTheme.isDark ? .dark : .light) : nil)
    }

    private func chooseFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
        p.prompt = "Use This Folder"
        if p.runModal() == .OK, let url = p.url { store.settings.logFolder = url.path }
    }
}

struct AppearanceSettings: View {
    @EnvironmentObject var store: Store

    static var monoFonts: [String] {
        let preferred = ["SF Mono", "Menlo", "Monaco", "JetBrains Mono", "Fira Code", "Cascadia Code", "Source Code Pro",
                         "IBM Plex Mono", "Hack", "Consolas", "Courier New", "Andale Mono", "PT Mono"]
        let installed = Set(NSFontManager.shared.availableFontFamilies)
        return preferred.filter { installed.contains($0) || NSFont(name: $0, size: 12) != nil }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Color theme").font(.headline)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 12)], spacing: 12) {
                    ForEach(TerminalTheme.all) { t in
                        let selected = store.settings.themeID == t.id
                        Button { store.settings.themeID = t.id } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                ThemePreview(theme: t)
                                    .overlay(RoundedRectangle(cornerRadius: 8)
                                        .stroke(selected ? TerminalTheme.color(t.accent) : Color.secondary.opacity(0.25), lineWidth: selected ? 3 : 1))
                                HStack {
                                    Text(t.name).font(.callout.weight(selected ? .semibold : .regular))
                                    Spacer()
                                    if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(TerminalTheme.color(t.accent)) }
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                Toggle("Match the window (sidebar, tabs, toolbar) to the theme", isOn: $store.settings.matchWindowToTheme)
                HStack(spacing: 10) {
                    Text("Folder color")
                    ForEach(TabTag.allCases) { tag in
                        let chosen = store.settings.defaultFolderColor == tag
                        Button { store.settings.defaultFolderColor = tag } label: {
                            Image(systemName: "folder.fill").font(.system(size: 17))
                                .foregroundStyle((tag.color ?? TerminalTheme.color(store.settings.terminalTheme.accent)).gradient)
                                .padding(4)
                                .background(RoundedRectangle(cornerRadius: 6).stroke(chosen ? Color.primary : .clear, lineWidth: 2))
                        }
                        .buttonStyle(.plain)
                        .help(tag == .none ? "Theme accent" : tag.label)
                    }
                }
                Text("Right-click a folder in the sidebar to give it its own color. Subfolders use their parent's color.")
                    .font(.caption).foregroundStyle(.secondary)

                Divider()
                Text("Text").font(.headline)
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                    GridRow {
                        Text("Font")
                        Picker("", selection: $store.settings.fontName) {
                            ForEach(Self.monoFonts, id: \.self) { Text($0).font(.custom($0, size: 13)).tag($0) }
                        }
                        .labelsHidden().frame(width: 220)
                    }
                    GridRow {
                        Text("Size")
                        HStack {
                            Slider(value: $store.settings.fontSize, in: 9...28, step: 1).frame(width: 180)
                            Text("\(Int(store.settings.fontSize)) pt").monospacedDigit().frame(width: 44, alignment: .leading)
                        }
                    }
                    GridRow {
                        Text("Cursor")
                        HStack {
                            Picker("", selection: $store.settings.cursorShape) {
                                ForEach(CursorShape.allCases) { Text($0.rawValue).tag($0) }
                            }
                            .pickerStyle(.segmented).labelsHidden().frame(width: 220)
                            Toggle("Blink", isOn: $store.settings.cursorBlink)
                        }
                    }
                }
            }
            .padding(20)
        }
    }
}

struct HighlightSettings: View {
    @EnvironmentObject var store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Color keywords in terminal output (IP & MAC addresses, interfaces, errors, up/down…)", isOn: $store.settings.highlightEnabled)
            Text("Rules are checked top to bottom; the first match wins. Text the device already colors, and full-screen programs like vi or top, are left alone.")
                .font(.caption).foregroundStyle(.secondary)
            List {
                ForEach($store.settings.highlightRules) { $rule in
                    HStack {
                        Toggle("", isOn: $rule.enabled).labelsHidden()
                        Circle().fill(Self.color(for: rule.color)).frame(width: 12, height: 12)
                        VStack(alignment: .leading) {
                            TextField("Name", text: $rule.name).textFieldStyle(.plain).font(.body.weight(.medium))
                            TextField("Regular expression", text: $rule.pattern).textFieldStyle(.plain)
                                .font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                        }
                        Picker("", selection: $rule.color) {
                            ForEach(Self.palette, id: \.0) { c in Text(c.1).tag(c.0) }
                            if !Self.palette.contains(where: { $0.0 == rule.color }) { Text("Custom (\(rule.color))").tag(rule.color) }
                        }
                        .labelsHidden().frame(width: 110)
                        Toggle("Bold", isOn: $rule.bold).toggleStyle(.checkbox)
                    }
                }
                .onDelete { store.settings.highlightRules.remove(atOffsets: $0) }
                .onMove { store.settings.highlightRules.move(fromOffsets: $0, toOffset: $1) }
            }
            .disabled(!store.settings.highlightEnabled)
            HStack {
                Button("Add Rule") {
                    store.settings.highlightRules.append(HighlightRule(name: "New keyword", pattern: #"\bkeyword\b"#, color: "214", bold: true))
                }
                Button("Reset to Defaults") { store.settings.highlightRules = HighlightRule.defaults }
                let sets = SecureCRTImporter.keywordSets()
                if !sets.isEmpty {
                    Menu("Import SecureCRT Keywords") {
                        ForEach(sets, id: \.self) { url in
                            Button(url.deletingPathExtension().lastPathComponent) {
                                let rules = SecureCRTImporter.importKeywords(url)
                                if !rules.isEmpty { store.settings.highlightRules = rules + HighlightRule.defaults.map { var r = $0; r.enabled = false; return r } }
                            }
                        }
                    }
                    .fixedSize()
                }
                Spacer()
            }
        }
        .padding(16)
    }

    static let palette: [(String, String)] = [
        ("196", "Red"), ("203", "Light red"), ("214", "Orange"), ("221", "Yellow"), ("114", "Green"),
        ("51", "Cyan"), ("80", "Teal"), ("117", "Light blue"), ("75", "Blue"), ("177", "Pink"), ("141", "Purple"), ("250", "Gray"),
    ]

    static func color(for code: String) -> Color {
        guard let n = Int(code) else { return .gray }
        if n >= 16 && n <= 231 {
            let i = n - 16
            let steps: [Double] = [0, 95, 135, 175, 215, 255]
            return Color(red: steps[i / 36] / 255, green: steps[(i / 6) % 6] / 255, blue: steps[i % 6] / 255)
        }
        if n >= 232 { let v = Double(8 + (n - 232) * 10) / 255; return Color(white: v) }
        return .gray
    }
}
