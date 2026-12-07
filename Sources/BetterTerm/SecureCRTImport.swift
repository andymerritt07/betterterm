import Foundation

/// Reads SecureCRT's session files (one .ini per session, folders as directories).
enum SecureCRTImporter {
    static var defaultConfigFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("VanDyke/SecureCRT/Config", isDirectory: true)
    }

    static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: defaultConfigFolder.appendingPathComponent("Sessions").path)
    }

    struct Result {
        var hosts: [HostEntry] = []
        var skipped = 0
        var hadSavedPasswords = 0
    }

    /// Parses `S:"Key"=value` / `D:"Key"=hexvalue` lines.
    static func readIni(_ url: URL) -> [String: String] {
        guard let data = try? Data(contentsOf: url) else { return [:] }
        let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        var out: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            var l = Substring(line)
            if l.hasPrefix("\u{FEFF}") { l = l.dropFirst() }
            guard l.count > 4, l.dropFirst().hasPrefix(":\""),
                  let close = l.dropFirst(3).firstIndex(of: "\""), l[l.index(after: close)...].hasPrefix("=") else { continue }
            let type = l.first!
            let key = String(l[l.index(l.startIndex, offsetBy: 3)..<close])
            let value = String(l[l.index(close, offsetBy: 2)...])
            out[key] = type == "D" ? String(Int(value, radix: 16) ?? 0) : value
        }
        return out
    }

    static func importSessions(configFolder: URL = defaultConfigFolder) -> Result {
        var result = Result()
        let sessions = configFolder.appendingPathComponent("Sessions", isDirectory: true)
        guard let en = FileManager.default.enumerator(at: sessions, includingPropertiesForKeys: nil) else { return result }
        let basePath = sessions.standardizedFileURL.path
        for case let url as URL in en where url.pathExtension.lowercased() == "ini" {
            let fileName = url.deletingPathExtension().lastPathComponent
            if fileName == "__FolderData__" || fileName == "Default" { continue }
            let ini = readIni(url)
            let proto = ini["Protocol Name"] ?? ""
            let rel = String(url.standardizedFileURL.deletingLastPathComponent().path.dropFirst(basePath.count))
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            var h = HostEntry()
            h.name = fileName.removingPercentEncoding ?? fileName
            h.folder = tidyFolder(rel.isEmpty ? "SecureCRT" : "SecureCRT/" + rel)
            h.importKey = "securecrt:" + (rel.isEmpty ? "" : rel + "/") + fileName
            h.hostname = (ini["Hostname"] ?? "").trimmingCharacters(in: .whitespaces)
            h.username = ini["Username"] ?? ""
            h.logAutomatically = ini["Start Log Upon Connect"] == "1"
            switch proto {
            case "SSH2", "SSH1":
                h.kind = .ssh
                h.port = Int(ini["[SSH2] Port"] ?? "") ?? 22
                if h.port == 0 { h.port = 22 }
            case "Telnet":
                h.kind = .telnet
                h.port = Int(ini["Port"] ?? "") ?? 23
                if h.port == 0 { h.port = 23 }
            case "Serial":
                h.kind = .serial
                h.serialDevice = ini["Com Port"].map { $0.hasPrefix("/dev/") ? $0 : "/dev/" + $0 } ?? ""
                h.baudRate = Int(ini["Baud Rate"] ?? "") ?? 9600
                if h.baudRate == 0 { h.baudRate = 9600 }
            default:
                result.skipped += 1
                continue
            }
            if h.kind != .serial && h.hostname.isEmpty { result.skipped += 1; continue }
            if let pw = ini["Password V2"], !pw.isEmpty { result.hadSavedPasswords += 1 }
            result.hosts.append(h)
        }
        result.hosts.sort { ($0.folder, $0.name) < ($1.folder, $1.name) }
        return result
    }

    /// "SecureCRT/SecureCRT/SecureCRT/Sites" -> "SecureCRT/Sites"
    static func tidyFolder(_ folder: String) -> String {
        var parts = folder.split(separator: "/").map(String.init)
        while parts.count > 1 && parts[0] == "SecureCRT" && parts[1] == "SecureCRT" { parts.removeFirst() }
        return parts.joined(separator: "/")
    }

    // MARK: Keyword highlighting

    static func keywordSets(configFolder: URL = defaultConfigFolder) -> [URL] {
        let dir = configFolder.appendingPathComponent("Keywords")
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension.lowercased() == "ini" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// Converts a SecureCRT keyword list into highlight rules. Colors are stored as 00BBGGRR.
    static func importKeywords(_ url: URL) -> [HighlightRule] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        let matchCase = text.contains("D:\"Match Case\"=00000001")
        var rules: [HighlightRule] = []
        var section = ""
        for line in text.split(whereSeparator: \.isNewline) {
            let l = line.trimmingCharacters(in: .whitespaces)
            guard l.hasPrefix("\""), let endQuote = l.lastIndex(of: "\""), endQuote > l.startIndex else { continue }
            let pattern = String(l[l.index(after: l.startIndex)..<endQuote])
            let fields = l[l.index(after: endQuote)...].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            guard let colorHex = fields.first, let bgr = Int(colorHex, radix: 16) else { continue }
            if pattern.hasPrefix("[*]") { section = String(pattern.dropFirst(3)).replacingOccurrences(of: "_", with: " "); continue }
            guard (try? NSRegularExpression(pattern: pattern)) != nil else { continue }
            let r = bgr & 0xff, g = (bgr >> 8) & 0xff, b = (bgr >> 16) & 0xff
            if r > 0xf0 && g > 0xf0 && b > 0xf0 { continue }   // white entries are work-arounds, not highlights
            rules.append(HighlightRule(name: section.isEmpty ? pattern : "\(section): \(pattern)", pattern: pattern,
                                       color: String(xterm256(r: r, g: g, b: b)), bold: fields.count > 1 && fields[1].hasSuffix("1"),
                                       caseInsensitive: !matchCase))
        }
        return rules
    }

    static func xterm256(r: Int, g: Int, b: Int) -> Int {
        func idx(_ v: Int) -> Int { v < 48 ? 0 : v < 115 ? 1 : (v - 35) / 40 }
        return 16 + 36 * idx(r) + 6 * idx(g) + idx(b)
    }
}

extension Store {
    /// Adds sessions from SecureCRT that aren't already here. Returns (added, alreadyPresent, result).
    func importSecureCRT() -> (added: Int, existing: Int, result: SecureCRTImporter.Result) {
        let r = SecureCRTImporter.importSessions()
        let known = Set(hosts.compactMap(\.importKey))
        let new = r.hosts.filter { !known.contains($0.importKey ?? "") }
        hosts.append(contentsOf: new)
        return (new.count, r.hosts.count - new.count, r)
    }
}
