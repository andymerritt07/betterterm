import AppKit
import SwiftUI

struct Sidebar: View {
    @EnvironmentObject var ws: Workspace
    @Environment(\.termTheme) var theme

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $ws.sidebarPage) {
                ForEach(Workspace.SidebarPage.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(8)
            switch ws.sidebarPage {
            case .hosts: HostsPane()
            case .snippets: SnippetsPane()
            }
        }
        .background(theme.chromeColor)
    }
}

// MARK: - Hosts

struct FolderNode: Identifiable {
    let id: String       // full path
    let name: String
    var children: [FolderNode] = []
    var hosts: [HostEntry] = []

    var totalHosts: Int { hosts.count + children.reduce(0) { $0 + $1.totalHosts } }

    static func build(_ hosts: [HostEntry]) -> FolderNode {
        var root = FolderNode(id: "", name: "")
        for h in hosts {
            let parts = h.folder.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            root.insert(h, path: parts[...], prefix: "")
        }
        root.sortAll()
        return root
    }

    private mutating func insert(_ h: HostEntry, path: ArraySlice<String>, prefix: String) {
        guard let first = path.first else { hosts.append(h); return }
        let full = prefix.isEmpty ? first : prefix + "/" + first
        if let i = children.firstIndex(where: { $0.name == first }) {
            children[i].insert(h, path: path.dropFirst(), prefix: full)
        } else {
            var n = FolderNode(id: full, name: first)
            n.insert(h, path: path.dropFirst(), prefix: full)
            children.append(n)
        }
    }

    private mutating func sortAll() {
        children.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        hosts.sort { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
        for i in children.indices { children[i].sortAll() }
    }
}

struct HostsPane: View {
    @EnvironmentObject var ws: Workspace
    @Environment(\.termTheme) var theme
    @EnvironmentObject var store: Store
    @State private var search = ""
    @State private var selection: UUID?
    @AppStorage("expandedFolders") private var expandedRaw = ""
    @State private var importMessage: String?
    @State private var showRecents = true

    private var expanded: Set<String> { Set(expandedRaw.split(separator: "\n").map(String.init)) }

    private func matches(_ h: HostEntry, _ q: String) -> Bool {
        [h.name, h.hostname, h.username, h.folder, h.notes, h.serialDevice].contains { $0.lowercased().contains(q) }
    }

    var body: some View {
        let tree = FolderNode.build(store.hosts)
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search \(store.hosts.count) hosts", text: $search).textFieldStyle(.plain)
                if !search.isEmpty {
                    Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.plain)
                }
            }
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 7).fill(theme.bg))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(theme.divider))
            .padding(.horizontal, 8).padding(.bottom, 6)

            if SecureCRTImporter.isInstalled && !store.hosts.contains(where: { $0.importKey?.hasPrefix("securecrt:") == true }) {
                SecureCRTBanner { runSecureCRTImport() }
            }

            List(selection: $selection) {
                if !search.isEmpty {
                    let q = search.lowercased()
                    let found = store.hosts.filter { matches($0, q) }.prefix(300)
                    Section("\(found.count) match\(found.count == 1 ? "" : "es")") {
                        ForEach(Array(found)) { h in
                            HostRow(host: h, subtitle: h.folder.isEmpty ? h.summary : "\(h.summary)  ·  \(h.folder)")
                                .tag(h.id).contextMenu { hostMenu(h, saved: true) }
                        }
                    }
                } else {
                    if !store.recents.isEmpty {
                        Section(isExpanded: $showRecents) {
                            ForEach(store.recents.prefix(6)) { r in
                                HostRow(host: r.host, subtitle: r.date.formatted(.relative(presentation: .named)))
                                    .tag(r.id)
                                    .contextMenu { hostMenu(r.host, saved: store.hosts.contains { $0.id == r.host.id }) }
                            }
                        } header: { Text("Recent") }
                    }
                    Section("Saved Sessions") {
                        ForEach(tree.children) { FolderRow(node: $0, expandedRaw: $expandedRaw, menu: hostMenu) }
                        ForEach(tree.hosts) { h in
                            HostRow(host: h, subtitle: h.summary).tag(h.id).contextMenu { hostMenu(h, saved: true) }
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .contextMenu(forSelectionType: UUID.self) { _ in } primaryAction: { ids in
                if let id = ids.first, let h = host(for: id) { ws.open(h) }
            }
            .onKeyPress(.return) {
                if let id = selection, let h = host(for: id) { ws.open(h); return .handled }
                return .ignored
            }

            if let msg = importMessage {
                HStack(alignment: .top) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    Text(msg).font(.caption).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button { importMessage = nil } label: { Image(systemName: "xmark").font(.caption) }.buttonStyle(.plain)
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.green.opacity(0.1)))
                .padding(.horizontal, 8).padding(.top, 4)
            }
            Divider()
            HStack(spacing: 6) {
                Button { ws.editingHost = HostEntry(folder: currentFolder) } label: { Label("New Host", systemImage: "plus") }
                Button {
                    if let id = selection, let h = host(for: id) { ws.open(h) }
                } label: { Label("Connect", systemImage: "play.fill") }
                .disabled(selection.flatMap(host(for:)) == nil)
                Spacer()
                Menu {
                    Button("Import from SecureCRT") { runSecureCRTImport() }
                        .disabled(!SecureCRTImporter.isInstalled)
                    Button("Import from ~/.ssh/config") {
                        let n = store.importSSHConfig()
                        importMessage = n == 0 ? "No new hosts found in ~/.ssh/config." : "Imported \(n) host\(n == 1 ? "" : "s") from ~/.ssh/config."
                    }
                    Divider()
                    Button("Serial Console…") { ws.showSerialSheet = true }
                    Button("Collapse All Folders") { expandedRaw = "" }
                    Button("Clear Recent") { store.recents = [] }
                } label: { Label("More", systemImage: "ellipsis.circle") }
                .menuStyle(.borderlessButton).fixedSize()
                .help("Import from SecureCRT or ~/.ssh/config, serial console")
            }
            .controlSize(.small)
            .padding(8)
        }
    }

    private func runSecureCRTImport() {
        let r = store.importSecureCRT()
        var msg = r.added == 0 ? "No new SecureCRT sessions to import." : "Imported \(r.added) SecureCRT session\(r.added == 1 ? "" : "s") into the SecureCRT folder."
        if r.existing > 0 && r.added > 0 { msg += " \(r.existing) were already here." }
        if r.result.hadSavedPasswords > 0 && r.added > 0 {
            msg += " Saved passwords can't be copied from SecureCRT (they're locked with its passphrase) — edit a host and tick \"Save password in Keychain\" where you want one."
        }
        importMessage = msg
        expandedRaw = (expanded.union(["SecureCRT"])).joined(separator: "\n")
    }

    private var currentFolder: String {
        selection.flatMap { id in store.hosts.first { $0.id == id }?.folder } ?? ""
    }

    private func host(for id: UUID) -> HostEntry? {
        store.hosts.first { $0.id == id } ?? store.recents.first { $0.id == id }?.host
    }

    @ViewBuilder
    private func hostMenu(_ h: HostEntry, saved: Bool) -> some View {
        Button("Connect in New Tab") { ws.open(h) }
        Button("Connect in Split Right") { ws.open(h, placement: .splitRight) }
        Button("Connect in Split Down") { ws.open(h, placement: .splitDown) }
        Divider()
        if saved {
            Button("Edit…") { ws.editingHost = h }
            Button("Duplicate") {
                var c = h; c.id = UUID(); c.name = h.displayName + " copy"; c.savePassword = false; c.importKey = nil
                store.upsert(c)
            }
            Divider()
            Button("Delete", role: .destructive) {
                let a = NSAlert()
                a.messageText = "Delete \"\(h.displayName)\"?"
                a.informativeText = "This removes the saved host and any password saved for it in the Keychain."
                a.addButton(withTitle: "Delete"); a.addButton(withTitle: "Cancel")
                if a.runModal() == .alertFirstButtonReturn { store.delete(h) }
            }
        } else {
            Button("Save as Host…") { var c = h; c.id = UUID(); ws.editingHost = c }
            Button("Remove from Recent") { store.recents.removeAll { $0.host.id == h.id } }
        }
    }
}

struct FolderRow<M: View>: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var ws: Workspace
    @Environment(\.termTheme) var theme
    let node: FolderNode
    @Binding var expandedRaw: String
    let menu: (HostEntry, Bool) -> M

    private var isExpanded: Binding<Bool> {
        Binding(
            get: { expandedRaw.split(separator: "\n").contains { $0 == node.id } },
            set: { open in
                var set = Set(expandedRaw.split(separator: "\n").map(String.init))
                if open { set.insert(node.id) } else { set.remove(node.id) }
                expandedRaw = set.sorted().joined(separator: "\n")
            })
    }

    var body: some View {
        DisclosureGroup(isExpanded: isExpanded) {
            ForEach(node.children) { FolderRow(node: $0, expandedRaw: $expandedRaw, menu: menu) }
            ForEach(node.hosts) { h in
                HostRow(host: h, subtitle: h.summary).tag(h.id).contextMenu { menu(h, true) }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "folder.fill")
                    .foregroundStyle(folderColor.gradient)
                    .opacity(isExpanded.wrappedValue ? 1 : 0.85)
                Text(node.name).lineLimit(1)
                Spacer()
                Text("\(node.totalHosts)").font(.system(size: 10)).foregroundStyle(.secondary)
                    .padding(.horizontal, 5).background(Capsule().fill(folderColor.opacity(0.18)))
            }
            .contextMenu {
                Picker("Folder Color", selection: colorBinding) {
                    Text(inheritedLabel).tag(Optional<TabTag>.none)
                    Divider()
                    ForEach(TabTag.allCases.filter { $0 != .none }) { Text($0.label).tag(Optional($0)) }
                }
                if hasSubfolderColors {
                    Button("Clear Colors of Subfolders") {
                        for key in store.settings.folderColors.keys where key.hasPrefix(node.id + "/") {
                            store.settings.folderColors[key] = nil
                        }
                    }
                }
                Divider()
                Button("New Host in \"\(node.name)\"…") { ws.editingHost = HostEntry(folder: node.id) }
            }
        }
    }

    private var folderColor: Color {
        let tag = store.settings.folderColor(for: node.id) ?? store.settings.defaultFolderColor
        return tag.color ?? theme.accentColor
    }

    private var colorBinding: Binding<TabTag?> {
        Binding(get: { store.settings.folderColors[node.id] },
                set: { store.settings.folderColors[node.id] = $0 })
    }

    private var inheritedLabel: String {
        let parent = node.id.split(separator: "/").dropLast().joined(separator: "/")
        return parent.isEmpty || store.settings.folderColor(for: parent) == nil ? "Default" : "Same as Parent Folder"
    }

    private var hasSubfolderColors: Bool {
        store.settings.folderColors.keys.contains { $0.hasPrefix(node.id + "/") }
    }
}

struct SecureCRTBanner: View {
    let action: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("SecureCRT found on this Mac", systemImage: "arrow.down.doc.fill").font(.callout.weight(.semibold))
            Text("Bring over your saved sessions, folders, usernames and ports in one click. SecureCRT itself isn't changed.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button(action: action) { Label("Import SecureCRT Sessions", systemImage: "square.and.arrow.down") }
                .controlSize(.small).buttonStyle(.borderedProminent)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.1)))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.accentColor.opacity(0.3)))
        .padding(.horizontal, 8).padding(.bottom, 6)
    }
}

struct HostRow: View {
    @Environment(\.termTheme) var theme
    let host: HostEntry
    let subtitle: String

    var tint: Color {
        if let tag = host.tabTag.color { return tag }
        switch host.kind {
        case .ssh: return theme.accentColor
        case .telnet: return .orange
        case .serial: return .purple
        case .local: return .gray
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: host.kind.icon).font(.system(size: 11, weight: .semibold)).foregroundStyle(tint)
                .frame(width: 22, height: 22)
                .background(RoundedRectangle(cornerRadius: 6).fill(tint.opacity(0.16)))
            VStack(alignment: .leading, spacing: 1) {
                Text(host.displayName).lineLimit(1)
                Text(subtitle).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if host.logAutomatically { Image(systemName: "record.circle").font(.system(size: 9)).foregroundStyle(.red.opacity(0.8)).help("Logs automatically") }
            if host.savePassword { Image(systemName: "key.fill").font(.system(size: 9)).foregroundStyle(.secondary).help("Password saved in Keychain") }
        }
        .padding(.vertical, 1)
    }
}

// MARK: - Snippets

struct SnippetsPane: View {
    @EnvironmentObject var ws: Workspace
    @Environment(\.termTheme) var theme
    @EnvironmentObject var store: Store
    @State private var search = ""
    @State private var collapsed: Set<String> = [Snippet.aireOSFolder]   // 9800 is preferred; AireOS starts folded

    var folders: [String] { Array(Set(store.snippets.map(\.folder))).sorted() }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search snippets", text: $search).textFieldStyle(.plain)
            }
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 7).fill(theme.bg))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(theme.divider))
            .padding(.horizontal, 8).padding(.bottom, 6)
            Text("Click ▶ to send to the active session (or to every broadcast target).")
                .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 10).padding(.bottom, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
            List {
                ForEach(folders, id: \.self) { folder in
                    let items = store.snippets.filter { $0.folder == folder && (search.isEmpty || ($0.name + " " + $0.text).localizedCaseInsensitiveContains(search)) }
                    if !items.isEmpty {
                        Section(isExpanded: Binding(get: { !search.isEmpty || !collapsed.contains(folder) },
                                                    set: { if $0 { collapsed.remove(folder) } else { collapsed.insert(folder) } })) {
                            ForEach(items) { s in
                                HStack {
                                    Button { ws.sendSnippet(s) } label: {
                                        Image(systemName: "play.circle.fill").font(.system(size: 16)).foregroundStyle(theme.accentColor)
                                    }
                                    .buttonStyle(.plain)
                                    .help("Send to session")
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(s.name).lineLimit(1)
                                        Text(s.text.replacingOccurrences(of: "\n", with: " ⏎ ")).font(.system(size: 10, design: .monospaced))
                                            .foregroundStyle(.secondary).lineLimit(1)
                                    }
                                }
                                .contentShape(Rectangle())
                                .onTapGesture(count: 2) { ws.sendSnippet(s) }
                                .contextMenu {
                                    Button("Send") { ws.sendSnippet(s) }
                                    Button("Edit…") { ws.editingSnippet = s }
                                    Button("Duplicate") { var c = s; c.id = UUID(); c.name += " copy"; store.snippets.append(c) }
                                    Divider()
                                    Button("Delete", role: .destructive) { store.snippets.removeAll { $0.id == s.id } }
                                }
                            }
                        } header: {
                            Text(folder.isEmpty ? "General" : folder)
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            Divider()
            HStack {
                Button { ws.editingSnippet = Snippet(name: "", text: "") } label: { Label("New Snippet", systemImage: "plus") }
                Spacer()
                Button { store.mergeStarterSnippets() } label: { Label("Add Built-ins", systemImage: "arrow.counterclockwise") }
                    .help("Add any built-in snippets you've deleted")
            }
            .controlSize(.small)
            .padding(8)
        }
    }
}
