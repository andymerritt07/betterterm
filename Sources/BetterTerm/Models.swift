import Foundation
import Security
import SwiftUI

// MARK: - Saved hosts

enum ConnectionKind: String, Codable, CaseIterable, Identifiable {
    case ssh = "SSH"
    case telnet = "Telnet"
    case serial = "Serial"
    case local = "Local Shell"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .ssh: return "lock.shield"
        case .telnet: return "network"
        case .serial: return "cable.connector"
        case .local: return "terminal"
        }
    }
}

struct HostEntry: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String = ""
    var folder: String = ""
    var kind: ConnectionKind = .ssh
    // SSH
    var hostname: String = ""
    var port: Int = 22
    var username: String = ""
    /// When set, the session runs `ssh <alias>` so ~/.ssh/config decides everything.
    var sshConfigAlias: String? = nil
    var legacyAlgorithms: Bool = false
    var extraArgs: String = ""
    var savePassword: Bool = false
    // Serial
    var serialDevice: String = ""
    var baudRate: Int = 9600
    // Behaviour
    var logAutomatically: Bool = false
    var autoReconnect: Bool = false
    var notes: String = ""
    /// Where an imported host came from (e.g. its SecureCRT session path), to avoid duplicates on re-import.
    var importKey: String? = nil
    var tabTag: TabTag = .none

    init() {}

    init(name: String = "", folder: String = "", kind: ConnectionKind = .ssh, hostname: String = "", port: Int = 22, username: String = "", legacyAlgorithms: Bool = false) {
        self.name = name; self.folder = folder; self.kind = kind; self.hostname = hostname
        self.port = port; self.username = username; self.legacyAlgorithms = legacyAlgorithms
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = HostEntry()
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? d.name
        folder = try c.decodeIfPresent(String.self, forKey: .folder) ?? d.folder
        kind = (try? c.decodeIfPresent(ConnectionKind.self, forKey: .kind)) ?? .ssh
        hostname = try c.decodeIfPresent(String.self, forKey: .hostname) ?? d.hostname
        port = try c.decodeIfPresent(Int.self, forKey: .port) ?? d.port
        username = try c.decodeIfPresent(String.self, forKey: .username) ?? d.username
        sshConfigAlias = try c.decodeIfPresent(String.self, forKey: .sshConfigAlias)
        legacyAlgorithms = try c.decodeIfPresent(Bool.self, forKey: .legacyAlgorithms) ?? false
        extraArgs = try c.decodeIfPresent(String.self, forKey: .extraArgs) ?? ""
        savePassword = try c.decodeIfPresent(Bool.self, forKey: .savePassword) ?? false
        serialDevice = try c.decodeIfPresent(String.self, forKey: .serialDevice) ?? ""
        baudRate = try c.decodeIfPresent(Int.self, forKey: .baudRate) ?? 9600
        logAutomatically = try c.decodeIfPresent(Bool.self, forKey: .logAutomatically) ?? false
        autoReconnect = try c.decodeIfPresent(Bool.self, forKey: .autoReconnect) ?? false
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        importKey = try c.decodeIfPresent(String.self, forKey: .importKey)
        tabTag = (try? c.decodeIfPresent(TabTag.self, forKey: .tabTag)) ?? TabTag.none
    }

    var displayName: String { name.isEmpty ? summary : name }

    var summary: String {
        switch kind {
        case .ssh:
            if let alias = sshConfigAlias { return "ssh \(alias)" }
            var s = username.isEmpty ? hostname : "\(username)@\(hostname)"
            if port != 22 { s += ":\(port)" }
            return s
        case .telnet:
            return "telnet \(hostname)" + (port != 23 ? ":\(port)" : "")
        case .serial:
            let port = serialDevice.isEmpty ? "Serial (choose port)" : serialDevice.replacingOccurrences(of: "/dev/", with: "")
            return "\(port) @ \(baudRate)"
        case .local: return "Local shell"
        }
    }

    var keychainAccount: String { id.uuidString }

    /// Parses quick-connect text such as `admin@10.1.1.1:2222`, `ssh -p 2222 admin@sw1` or `sw1`.
    static func quickConnect(_ text: String) -> HostEntry? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        var entry = HostEntry()
        if t.hasPrefix("ssh ") { t = String(t.dropFirst(4)) }
        var parts = t.split(separator: " ").map(String.init)
        if let p = parts.firstIndex(of: "-p"), p + 1 < parts.count, let port = Int(parts[p + 1]) {
            entry.port = port
            parts.removeSubrange(p...p + 1)
        }
        if let l = parts.firstIndex(of: "-l"), l + 1 < parts.count {
            entry.username = parts[l + 1]
            parts.removeSubrange(l...l + 1)
        }
        guard var target = parts.first(where: { !$0.hasPrefix("-") }) else { return nil }
        if let at = target.lastIndex(of: "@") {
            entry.username = String(target[..<at])
            target = String(target[target.index(after: at)...])
        }
        // host:port, but leave bare IPv6 alone; [v6]:port is supported.
        if target.hasPrefix("["), let close = target.firstIndex(of: "]") {
            let host = String(target[target.index(after: target.startIndex)..<close])
            let rest = target[target.index(after: close)...]
            if rest.hasPrefix(":"), let port = Int(rest.dropFirst()) { entry.port = port }
            target = host
        } else if target.filter({ $0 == ":" }).count == 1, let colon = target.firstIndex(of: ":"),
                  let port = Int(target[target.index(after: colon)...]) {
            entry.port = port
            target = String(target[..<colon])
        }
        entry.hostname = target
        entry.name = entry.summary
        return entry
    }
}

struct Snippet: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var text: String
    var folder: String = ""
}

struct RecentConnection: Codable, Identifiable, Hashable {
    var id = UUID()
    var host: HostEntry
    var date: Date
}

// MARK: - Settings

enum ColorTheme: String, Codable, CaseIterable, Identifiable {
    case dark = "Dark"
    case light = "Light"
    case classic = "Classic Green"
    var id: String { rawValue }
}

struct HighlightRule: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var pattern: String
    var color: String   // 256-color index as text, e.g. "196"
    var bold: Bool = false
    var enabled: Bool = true
    var caseInsensitive: Bool = true
}

struct AppSettings: Codable, Equatable {
    var fontName: String = "Menlo"
    var fontSize: Double = 13
    var theme: ColorTheme = .dark
    var scrollbackLines: Int = 20000
    var logFolder: String = (NSHomeDirectory() as NSString).appendingPathComponent("Documents/BetterTerm Logs")
    var highlightEnabled: Bool = true
    var highlightRules: [HighlightRule] = HighlightRule.defaults
    var copyOnSelect: Bool = false
    var confirmCloseConnected: Bool = true
    var logAllSessions: Bool = false
    var themeID: String = "midnight"
    var cursorShape: CursorShape = .block
    var cursorBlink: Bool = true
    var matchWindowToTheme: Bool = true
    /// Color for folders that have none of their own; `.none` means the theme's accent color.
    var defaultFolderColor: TabTag = .yellow
    /// Folder path -> color. Subfolders use the nearest parent's color unless they have one.
    var folderColors: [String: TabTag] = [:]

    init() {}

    func folderColor(for path: String) -> TabTag? {
        var parts = path.split(separator: "/").map(String.init)
        while !parts.isEmpty {
            if let c = folderColors[parts.joined(separator: "/")] { return c }
            parts.removeLast()
        }
        return nil
    }

    var terminalTheme: TerminalTheme { TerminalTheme.named(themeID) }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        fontName = try c.decodeIfPresent(String.self, forKey: .fontName) ?? d.fontName
        fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? d.fontSize
        theme = (try? c.decodeIfPresent(ColorTheme.self, forKey: .theme)) ?? d.theme
        scrollbackLines = try c.decodeIfPresent(Int.self, forKey: .scrollbackLines) ?? d.scrollbackLines
        logFolder = try c.decodeIfPresent(String.self, forKey: .logFolder) ?? d.logFolder
        highlightEnabled = try c.decodeIfPresent(Bool.self, forKey: .highlightEnabled) ?? d.highlightEnabled
        highlightRules = (try? c.decodeIfPresent([HighlightRule].self, forKey: .highlightRules)) ?? d.highlightRules
        copyOnSelect = try c.decodeIfPresent(Bool.self, forKey: .copyOnSelect) ?? d.copyOnSelect
        confirmCloseConnected = try c.decodeIfPresent(Bool.self, forKey: .confirmCloseConnected) ?? d.confirmCloseConnected
        logAllSessions = try c.decodeIfPresent(Bool.self, forKey: .logAllSessions) ?? d.logAllSessions
        if let id = try c.decodeIfPresent(String.self, forKey: .themeID) {
            themeID = id
        } else {
            themeID = [.light: "paper", .classic: "phosphor"][theme] ?? "midnight"
        }
        cursorShape = (try? c.decodeIfPresent(CursorShape.self, forKey: .cursorShape)) ?? d.cursorShape
        cursorBlink = try c.decodeIfPresent(Bool.self, forKey: .cursorBlink) ?? d.cursorBlink
        matchWindowToTheme = try c.decodeIfPresent(Bool.self, forKey: .matchWindowToTheme) ?? d.matchWindowToTheme
        defaultFolderColor = (try? c.decodeIfPresent(TabTag.self, forKey: .defaultFolderColor)) ?? d.defaultFolderColor
        folderColors = (try? c.decodeIfPresent([String: TabTag].self, forKey: .folderColors)) ?? [:]
    }
}

extension HighlightRule {
    static let defaults: [HighlightRule] = [
        HighlightRule(name: "Cisco syslog critical (%...-0..3-)", pattern: #"%[A-Z0-9_]+-[0-3]-[A-Z0-9_]+"#, color: "196", bold: true, caseInsensitive: false),
        HighlightRule(name: "Cisco syslog warning (%...-4-)", pattern: #"%[A-Z0-9_]+-4-[A-Z0-9_]+"#, color: "214", bold: true, caseInsensitive: false),
        HighlightRule(name: "Cisco syslog info (%...-5..7-)", pattern: #"%[A-Z0-9_]+-[5-7]-[A-Z0-9_]+"#, color: "75", caseInsensitive: false),
        HighlightRule(name: "Errors / failures", pattern: #"\b(errors?|err-disabled|fail(ed|ure|s)?|denied|invalid|critical|fatal|unreachable|refused|rejected|timed? ?out|mismatch(ed)?|crc|collisions?|drops?|dropped|discards?|blocked|bad|not connected|notconnect|offline|unauthorized|incomplete)\b"#, color: "203", bold: true),
        HighlightRule(name: "Down", pattern: #"\b(down|disabled|inactive|shutdown|err-?disable|lost)\b"#, color: "203", bold: true),
        HighlightRule(name: "Warnings", pattern: #"\b(warn(ing)?s?|deprecated|degraded|flapping|retry|retries|alert|unknown|pending)\b"#, color: "221", bold: true),
        HighlightRule(name: "Up / OK", pattern: #"\b(up|connected|established|success(ful(ly)?)?|ok|online|active|enabled|forwarding|full|associated|authenticated|reachable|running|registered|joined)\b"#, color: "114", bold: true),
        HighlightRule(name: "MAC addresses", pattern: #"\b([0-9a-f]{4}\.[0-9a-f]{4}\.[0-9a-f]{4}|([0-9a-f]{2}[:-]){5}[0-9a-f]{2})\b"#, color: "177"),
        HighlightRule(name: "IPv6 addresses", pattern: #"(?<![\w:])(([0-9a-f]{1,4}:){7}[0-9a-f]{1,4}|([0-9a-f]{1,4}:){1,7}:|([0-9a-f]{1,4}:){1,6}:[0-9a-f]{1,4}(:[0-9a-f]{1,4}){0,5}|fe80::[0-9a-f:%\w]+)(/\d{1,3})?(?![\w:])"#, color: "80"),
        HighlightRule(name: "IPv4 addresses / prefixes", pattern: #"\b((25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(25[0-5]|2[0-4]\d|1?\d?\d)(/\d{1,2})?\b"#, color: "51"),
        HighlightRule(name: "Interfaces", pattern: #"\b(((Hundred|Forty|TwentyFive|Ten|Two|Five)?Gig(abit)?E(thernet)?|FastEthernet|Ethernet|Port-channel|Vlan|Loopback|Tunnel|mgmt|BDI|Wlan|Dot11Radio|AppGigabitEthernet)\s?\d+(/\d+)*(\.\d+)?|(Hu|Fo|Twe|Te|Tw|Fi|Gi|Fa|Eth?|Po|Vl|Lo|Tu|Ap)\d+(/\d+)+(\.\d+)?)\b"#, color: "117"),
        HighlightRule(name: "VLAN IDs", pattern: #"\bvlan\s?\d{1,4}\b"#, color: "117"),
        HighlightRule(name: "Wireless (SSID/RSSI/SNR/channel)", pattern: #"\b(ssid|bssid|rssi|snr|channel|wlan|ap\s?name|radio)\b"#, color: "141"),
    ]
}

// MARK: - Store

@MainActor
final class Store: ObservableObject {
    static let shared = Store()

    @Published var hosts: [HostEntry] = [] { didSet { save() } }
    @Published var snippets: [Snippet] = [] { didSet { save() } }
    @Published var recents: [RecentConnection] = [] { didSet { save() } }
    @Published var settings = AppSettings() { didSet { save() } }

    private var loading = false
    private let dir: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let d = base.appendingPathComponent("BetterTerm", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return d
    }()

    private struct Saved: Codable {
        var hosts: [HostEntry]
        var snippets: [Snippet]
        var recents: [RecentConnection]
        var settings: AppSettings
        var snippetVersion: Int?
    }

    private var fileURL: URL { dir.appendingPathComponent("library.json") }

    init() {
        loading = true
        if let data = try? Data(contentsOf: fileURL), let s = try? JSONDecoder().decode(Saved.self, from: data) {
            hosts = s.hosts; snippets = s.snippets; recents = s.recents; settings = s.settings
            if (s.snippetVersion ?? 1) < Snippet.starterVersion { mergeStarterSnippets() }
            for i in hosts.indices where hosts[i].importKey?.hasPrefix("securecrt:") == true {
                hosts[i].folder = SecureCRTImporter.tidyFolder(hosts[i].folder)
            }
        } else {
            snippets = Snippet.starters
            hosts = [HostEntry(name: "Example switch (edit me)", folder: "Examples", hostname: "192.0.2.10", username: "admin", legacyAlgorithms: true)]
        }
        loading = false
    }

    func save() {
        guard !loading else { return }
        let s = Saved(hosts: hosts, snippets: snippets, recents: recents, settings: settings, snippetVersion: Snippet.starterVersion)
        if let data = try? JSONEncoder().encode(s) {
            try? data.write(to: fileURL, options: .atomic)
            // Only this user may read the host list (it holds no passwords — those live in the Keychain).
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        }
    }

    /// Adds built-in snippets the user doesn't have yet (matched by command text).
    func mergeStarterSnippets() {
        let starterTexts = Set(Snippet.starters.map(\.text))
        // Version-1 built-ins lived in "Cisco" / "Wireless (9800)"; they're replaced by the new folders.
        var merged = snippets.filter { !(["Cisco", "Wireless (9800)"].contains($0.folder) && starterTexts.contains($0.text)) }
        // Version 3 marked AireOS as legacy (the 9800 is preferred).
        for i in merged.indices where merged[i].folder == "Wireless – AireOS WLC" { merged[i].folder = Snippet.aireOSFolder }
        // Same command can live in two folders (e.g. "show redundancy" for switches and WLCs).
        let have = Set(merged.map { $0.folder + "\u{1}" + $0.text })
        merged += Snippet.starters.filter { !have.contains($0.folder + "\u{1}" + $0.text) }
        snippets = merged
    }

    func addRecent(_ host: HostEntry) {
        guard host.kind != .local else { return }
        recents.removeAll { $0.host.id == host.id || $0.host.summary == host.summary }
        recents.insert(RecentConnection(host: host, date: Date()), at: 0)
        if recents.count > 15 { recents = Array(recents.prefix(15)) }
    }

    var folders: [String] {
        Array(Set(hosts.map(\.folder))).sorted { a, b in
            if a.isEmpty { return false }; if b.isEmpty { return true }
            return a.localizedStandardCompare(b) == .orderedAscending
        }
    }

    func upsert(_ host: HostEntry) {
        if let i = hosts.firstIndex(where: { $0.id == host.id }) { hosts[i] = host } else { hosts.append(host) }
    }

    func delete(_ host: HostEntry) {
        hosts.removeAll { $0.id == host.id }
        Keychain.delete(account: host.keychainAccount)
    }

    /// Imports `Host` blocks from ~/.ssh/config (skipping wildcards). Returns how many were added.
    @discardableResult
    func importSSHConfig() -> Int {
        let path = (NSHomeDirectory() as NSString).appendingPathComponent(".ssh/config")
        let parsed = SSHConfigParser.parse(path: path)
        var added = 0
        for p in parsed where !hosts.contains(where: { $0.sshConfigAlias == p.sshConfigAlias }) {
            hosts.append(p); added += 1
        }
        return added
    }
}

extension Snippet {
    /// Bump when new built-in snippets are added so existing users get them too.
    static let starterVersion = 3
    static let aireOSFolder = "Wireless – AireOS WLC (legacy)"

    private static func pack(_ folder: String, _ items: [(String, String)]) -> [Snippet] {
        items.map { Snippet(name: $0.0, text: $0.1, folder: folder) }
    }

    static let starters: [Snippet] =
        pack("Cisco – Basics", [
            ("No paging", "terminal length 0"),
            ("Version / uptime", "show version | include uptime|Version|System image"),
            ("Running config", "show running-config"),
            ("Save config", "copy running-config startup-config"),
            ("Inventory / serials", "show inventory"),
            ("Clock & NTP", "show clock detail\nshow ntp associations"),
            ("Log (last 50)", "show logging | last 50"),
            ("CPU (top processes)", "show processes cpu sorted | exclude 0.00%"),
            ("Memory", "show processes memory sorted | include Processor|Total"),
            ("Environment / power", "show environment all"),
            ("Users logged in", "show users"),
        ])
        + pack("Cisco – Interfaces", [
            ("Interface status", "show interfaces status"),
            ("Err-disabled ports", "show interfaces status err-disabled"),
            ("IP interface brief", "show ip interface brief"),
            ("Interface descriptions", "show interfaces description"),
            ("Interface errors", "show interfaces counters errors"),
            ("Trunks", "show interfaces trunk"),
            ("Transceivers / optics", "show interfaces transceiver detail"),
            ("PoE usage", "show power inline"),
            ("Port-channels", "show etherchannel summary"),
        ])
        + pack("Cisco – Switching", [
            ("VLANs", "show vlan brief"),
            ("MAC table", "show mac address-table"),
            ("Spanning tree summary", "show spanning-tree summary"),
            ("STP root & blocked", "show spanning-tree root\nshow spanning-tree blockedports"),
            ("CDP neighbors", "show cdp neighbors"),
            ("CDP neighbors (detail)", "show cdp neighbors detail"),
            ("LLDP neighbors", "show lldp neighbors"),
            ("Stack members", "show switch"),
            ("Interface detail (edit port)", "show interfaces GigabitEthernet1/0/1"),
            ("Interface config (edit port)", "show running-config interface GigabitEthernet1/0/1"),
            ("STP for a port (edit port)", "show spanning-tree interface GigabitEthernet1/0/1 detail"),
            ("STP topology changes", "show spanning-tree detail | include ieee|occur|from|is exec"),
            ("MAC count per VLAN", "show mac address-table count"),
            ("Port counters", "show interfaces counters"),
            ("802.1X / MAB sessions", "show access-session"),
            ("802.1X port detail (edit port)", "show access-session interface GigabitEthernet1/0/1 details"),
            ("Device tracking table", "show device-tracking database"),
            ("DHCP snooping", "show ip dhcp snooping"),
            ("Port security", "show port-security"),
            ("Err-disable recovery", "show errdisable recovery"),
            ("Storm control", "show storm-control"),
            ("UDLD neighbors", "show udld neighbors"),
            ("IGMP snooping groups", "show ip igmp snooping groups"),
            ("VTP status", "show vtp status"),
            ("PoE per port (police)", "show power inline police"),
        ])
        + pack("Cisco – Catalyst 9000", [
            ("Stack ports", "show switch stack-ports summary"),
            ("StackWise Virtual", "show stackwise-virtual"),
            ("Redundancy (stack / SVL)", "show redundancy"),
            ("Installed software", "show install summary"),
            ("Boot settings", "show boot"),
            ("Licenses", "show license summary"),
            ("CPU / memory / temps", "show platform resources"),
            ("TCAM usage", "show platform hardware fed switch active fwd-asic resource tcam utilization"),
        ])
        + pack("Cisco – Routing", [
            ("Routing table", "show ip route"),
            ("ARP table", "show ip arp"),
            ("OSPF neighbors", "show ip ospf neighbor"),
            ("BGP summary", "show ip bgp summary"),
            ("EIGRP neighbors", "show ip eigrp neighbors"),
            ("HSRP / VRRP", "show standby brief\nshow vrrp brief"),
            ("Access lists", "show access-lists"),
            ("DHCP snooping bindings", "show ip dhcp snooping binding"),
        ])
        + pack("Wireless – 9800 WLC", [
            ("AP summary", "show ap summary"),
            ("AP uptime / join", "show ap uptime"),
            ("AP CDP neighbors", "show ap cdp neighbors"),
            ("Client summary", "show wireless client summary"),
            ("Client detail (edit MAC)", "show wireless client mac-address aaaa.bbbb.cccc detail"),
            ("WLANs", "show wlan summary"),
            ("5 GHz RF summary", "show ap dot11 5ghz summary"),
            ("2.4 GHz RF summary", "show ap dot11 24ghz summary"),
            ("6 GHz RF summary", "show ap dot11 6ghz summary"),
            ("Channel / power (5 GHz)", "show ap auto-rf dot11 5ghz"),
            ("RRM groups", "show ap dot11 5ghz group"),
            ("Rogue APs", "show wireless wps rogue ap summary"),
            ("Tags & profiles", "show ap tag summary"),
            ("WLC redundancy (HA)", "show redundancy"),
            ("Wireless stats", "show wireless stats client detail"),
            ("Controller summary", "show wireless summary"),
            ("Clients on an AP (edit name)", "show wireless client summary | include AP-NAME"),
            ("AP config (edit name)", "show ap name AP-NAME config general"),
            ("AP tags (edit name)", "show ap name AP-NAME tag detail"),
            ("WLAN detail (edit SSID)", "show wlan name SSID-NAME"),
            ("2.4 GHz channel / power", "show ap auto-rf dot11 24ghz"),
            ("Policy tags", "show wireless tag policy summary"),
            ("Site tags", "show wireless tag site summary"),
            ("RF tags", "show wireless tag rf summary"),
            ("Policy profiles", "show wireless profile policy summary"),
            ("AP join profiles", "show ap join profile summary"),
            ("RF profiles", "show ap rf-profile summary"),
            ("AP join stats", "show wireless stats ap join summary"),
            ("AP image / pre-download", "show ap image"),
            ("Mobility peers", "show wireless mobility summary"),
            ("Country codes", "show wireless country configured"),
            ("HA chassis status", "show chassis"),
            ("Installed software", "show install summary"),
        ])
        + pack("Wireless – 9800 WLC Troubleshooting", [
            ("Rogue clients", "show wireless wps rogue client summary"),
            ("Client trace to file (edit MAC)", "show logging profile wireless filter mac aaaa.bbbb.cccc to-file bootflash:client-trace.txt"),
            ("Radioactive trace on (edit MAC)", "debug wireless mac aaaa.bbbb.cccc"),
            ("Deauthenticate client (edit MAC)", "wireless client mac-address aaaa.bbbb.cccc deauthenticate"),
            ("Reboot an AP (edit name)", "ap name AP-NAME reset"),
        ])
        + pack("Wireless – AireOS WLC (legacy)", [
            ("No paging", "config paging disable"),
            ("AP summary", "show ap summary"),
            ("Client summary", "show client summary"),
            ("Client detail (edit MAC)", "show client detail aa:bb:cc:dd:ee:ff"),
            ("WLAN summary", "show wlan summary"),
            ("5 GHz radio summary", "show advanced 802.11a summary"),
            ("2.4 GHz radio summary", "show advanced 802.11b summary"),
            ("System info", "show sysinfo"),
            ("Message log", "show msglog"),
        ])
        + pack("Wireless – Cisco AP (CLI)", [
            ("AP config", "show capwap client config"),
            ("Join status", "show capwap client rcb"),
            ("Radio clients", "show dot11 clients"),
            ("Controller IP", "show capwap ip config"),
        ])
        + pack("Troubleshooting", [
            ("Ping (repeat 100)", "ping 8.8.8.8 repeat 100"),
            ("Traceroute", "traceroute 8.8.8.8"),
            ("Find a MAC (edit)", "show mac address-table address aaaa.bbbb.cccc"),
            ("Find an IP in ARP (edit)", "show ip arp | include 10.0.0.1"),
            ("Clear counters", "clear counters"),
            ("Tech-support to flash", "show tech-support | redirect flash:tech.txt"),
        ])
        + pack("Mac / Linux", [
            ("My IP addresses", "ifconfig | grep 'inet '"),
            ("Wi-Fi info", "sudo wdutil info"),
            ("Default gateway", "route -n get default"),
            ("DNS servers", "scutil --dns | grep nameserver | sort -u"),
            ("Ping gateway", "ping -c 5 $(route -n get default | awk '/gateway/{print $2}')"),
            ("Listening ports", "lsof -nP -iTCP -sTCP:LISTEN"),
            ("Serial ports", "ls /dev/cu.*"),
        ])
}

// MARK: - ~/.ssh/config

enum SSHConfigParser {
    static func parse(path: String, depth: Int = 0) -> [HostEntry] {
        guard depth < 4, let text = try? String(contentsOfFile: path, encoding: .utf8) else { return [] }
        var out: [HostEntry] = []
        var current: [HostEntry] = []
        func flush() { out.append(contentsOf: current); current = [] }
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            let parts = line.split(maxSplits: 1, whereSeparator: { $0 == " " || $0 == "\t" || $0 == "=" })
            guard parts.count == 2 else { continue }
            let key = parts[0].lowercased()
            let value = parts[1].trimmingCharacters(in: CharacterSet(charactersIn: " \t=\""))
            switch key {
            case "host":
                flush()
                for alias in value.split(separator: " ") where !alias.contains("*") && !alias.contains("?") && !alias.hasPrefix("!") {
                    var h = HostEntry()
                    h.name = String(alias); h.folder = "SSH Config"; h.sshConfigAlias = String(alias); h.hostname = String(alias)
                    current.append(h)
                }
            case "match": flush()
            case "hostname": for i in current.indices { current[i].hostname = value }
            case "user": for i in current.indices { current[i].username = value }
            case "port": for i in current.indices { current[i].port = Int(value) ?? 22 }
            case "include":
                flush()
                let expanded = (value as NSString).expandingTildeInPath
                let full = expanded.hasPrefix("/") ? expanded : (NSHomeDirectory() as NSString).appendingPathComponent(".ssh/" + expanded)
                for file in glob(full) { out.append(contentsOf: parse(path: file, depth: depth + 1)) }
            default: break
            }
        }
        flush()
        return out
    }

    private static func glob(_ pattern: String) -> [String] {
        guard pattern.contains("*") else { return [pattern] }
        let dir = (pattern as NSString).deletingLastPathComponent
        let pat = (pattern as NSString).lastPathComponent
        let files = (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []
        return files.filter { fnmatch(pat, $0, 0) == 0 }.sorted().map { (dir as NSString).appendingPathComponent($0) }
    }
}

// MARK: - Keychain

enum Keychain {
    static let service = "BetterTerm"

    static func setPassword(_ password: String, account: String) {
        delete(account: account)
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrLabel as String: "BetterTerm saved password",
            kSecValueData as String: Data(password.utf8),
        ]
        SecItemAdd(q as CFDictionary, nil)
    }

    static func password(account: String) -> String? {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let d = item as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func hasPassword(account: String) -> Bool {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnAttributes as String: true,
        ]
        return SecItemCopyMatching(q as CFDictionary, nil) == errSecSuccess
    }

    static func delete(account: String) {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(q as CFDictionary)
    }
}
