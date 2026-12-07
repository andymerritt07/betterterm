import Foundation

/// Colors keywords (IPs, MACs, errors, interface names...) in output before it reaches the terminal.
///
/// It only touches plain text: escape sequences pass through untouched, text the remote
/// already colored is left alone, and full-screen programs (vim, less, top) are skipped.
final class Highlighter {
    private struct CompiledRule {
        let regex: NSRegularExpression
        let sgr: String
    }

    private var rules: [CompiledRule] = []
    var enabled = true

    // Escape-sequence parser state, carried between chunks.
    private enum EscState { case normal, esc, csi, osc, oscEsc, other }
    private var esc: EscState = .normal
    private var csiParams: [UInt8] = []
    private var colored = false     // remote set a non-default SGR
    private var altScreen = false   // full-screen app is running
    private var pending: [UInt8] = []

    init(rules: [HighlightRule], enabled: Bool, theme: TerminalTheme) {
        configure(rules: rules, enabled: enabled, theme: theme)
    }

    func configure(rules: [HighlightRule], enabled: Bool, theme: TerminalTheme) {
        self.enabled = enabled
        self.rules = rules.filter(\.enabled).compactMap { r in
            guard let re = try? NSRegularExpression(pattern: r.pattern, options: r.caseInsensitive ? [.caseInsensitive] : []) else { return nil }
            return CompiledRule(regex: re, sgr: "\u{1b}[\(r.bold ? "1;" : "")\(theme.sgrColor(for: r.color))m")
        }
    }

    /// True when a held-back tail is waiting for more input.
    var hasPending: Bool { !pending.isEmpty }

    /// Returns any bytes held back at the end of the previous chunk.
    func flush() -> [UInt8] {
        defer { pending = [] }
        return colorize(pending)
    }

    func process(_ input: ArraySlice<UInt8>) -> [UInt8] {
        guard enabled, !rules.isEmpty else { return Array(input) }
        var bytes = pending
        bytes.append(contentsOf: input)
        pending = []
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count + 64)
        var run: [UInt8] = []

        func endRun() {
            if !run.isEmpty { out.append(contentsOf: (colored || altScreen) ? run : colorize(run)); run = [] }
        }

        for b in bytes {
            switch esc {
            case .normal:
                if b == 0x1b { endRun(); esc = .esc; out.append(b) }
                else if b < 0x20 || b == 0x7f { endRun(); out.append(b) }
                else { run.append(b) }
            case .esc:
                out.append(b)
                if b == UInt8(ascii: "[") { esc = .csi; csiParams = [] }
                else if b == UInt8(ascii: "]") || b == UInt8(ascii: "P") || b == UInt8(ascii: "_") { esc = .osc }
                else if b >= 0x20 && b <= 0x2f { esc = .other }
                else { esc = .normal }
            case .other:
                out.append(b)
                if b >= 0x30 { esc = .normal }
            case .csi:
                out.append(b)
                if b >= 0x40 && b <= 0x7e {
                    handleCSI(final: b)
                    esc = .normal
                } else {
                    csiParams.append(b)
                }
            case .osc:
                out.append(b)
                if b == 0x07 { esc = .normal } else if b == 0x1b { esc = .oscEsc }
            case .oscEsc:
                out.append(b)
                esc = (b == UInt8(ascii: "\\")) ? .normal : .osc
            }
        }

        // Hold back a trailing partial word in big chunks so a MAC or IP split across
        // two reads still gets colored. Small chunks (typing echo) go straight out.
        if !run.isEmpty {
            var cut = run.count
            while cut > 0, Self.isWordByte(run[cut - 1]) { cut -= 1 }
            // Never split a UTF-8 character.
            while cut > 0, cut < run.count, run[cut] & 0xC0 == 0x80 { cut -= 1 }
            if input.count > 64, cut < run.count, run.count - cut < 64, !(colored || altScreen) {
                pending = Array(run[cut...])
                run.removeSubrange(cut...)
            }
            endRun()
        }
        return out
    }

    private static func isWordByte(_ b: UInt8) -> Bool {
        (b >= 0x30 && b <= 0x39) || (b >= 0x41 && b <= 0x5a) || (b >= 0x61 && b <= 0x7a)
            || b == UInt8(ascii: ".") || b == UInt8(ascii: ":") || b == UInt8(ascii: "-")
            || b == UInt8(ascii: "/") || b == UInt8(ascii: "%") || b == UInt8(ascii: "_") || b >= 0x80
    }

    private func handleCSI(final: UInt8) {
        let params = String(decoding: csiParams, as: UTF8.self)
        switch final {
        case UInt8(ascii: "m"):
            let codes = params.split(separator: ";", omittingEmptySubsequences: false).map { Int($0) ?? 0 }
            let resets: Set<Int> = [0, 22, 23, 24, 25, 27, 28, 29, 39, 49]
            colored = !codes.allSatisfy { resets.contains($0) }
        case UInt8(ascii: "h"), UInt8(ascii: "l"):
            if params.hasPrefix("?") {
                let modes = params.dropFirst().split(separator: ";")
                if modes.contains(where: { $0 == "1049" || $0 == "47" || $0 == "1047" }) {
                    altScreen = (final == UInt8(ascii: "h"))
                }
            }
        default: break
        }
    }

    private func colorize(_ run: [UInt8]) -> [UInt8] {
        guard !run.isEmpty, run.count < 16_384 else { return run }
        let text = String(decoding: run, as: UTF8.self)
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        var spans: [(NSRange, String)] = []
        for rule in rules {
            for m in rule.regex.matches(in: text, range: full) where m.range.length > 0 {
                if !spans.contains(where: { NSIntersectionRange($0.0, m.range).length > 0 }) {
                    spans.append((m.range, rule.sgr))
                }
            }
        }
        guard !spans.isEmpty else { return run }
        spans.sort { $0.0.location < $1.0.location }
        var result = ""
        var pos = 0
        for (r, sgr) in spans {
            result += ns.substring(with: NSRange(location: pos, length: r.location - pos))
            result += sgr + ns.substring(with: r) + "\u{1b}[0m"
            pos = r.location + r.length
        }
        result += ns.substring(from: pos)
        return Array(result.utf8)
    }
}

/// Writes a clean, readable transcript: escape sequences removed, and carriage returns,
/// backspaces, erase-line and line wrapping applied the way the screen showed them.
final class SessionLogger {
    let url: URL
    private let handle: FileHandle
    /// Current terminal width, used to follow the shell's own line wrapping.
    var columns: () -> Int = { 80 }

    private var esc = 0          // 0 normal, 1 after ESC, 2 CSI, 3 OSC/DCS, 4 OSC-ESC
    private var csi: [UInt8] = []
    private var done: [[UInt8]] = []     // wrapped rows of the current logical line
    private var row: [[UInt8]] = []      // cells of the row being drawn (a cell holds one UTF-8 character)
    private var cursor = 0

    init(folder: String, name: String) throws {
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let safe = name.replacingOccurrences(of: "[/:\\\\?%*|\"<>]", with: "_", options: .regularExpression)
        url = URL(fileURLWithPath: folder).appendingPathComponent("\(safe)_\(f.string(from: Date())).log")
        FileManager.default.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600])
        guard let h = try? FileHandle(forWritingTo: url) else {
            throw TransportError(message: "Could not create log file in \(folder)")
        }
        handle = h
        let stamp = DateFormatter.localizedString(from: Date(), dateStyle: .medium, timeStyle: .medium)
        write(text: "===== BetterTerm log: \(name) — started \(stamp) =====\n")
    }

    func write(text: String) {
        flushLine(force: false)
        handle.write(Data(text.utf8))
    }

    private func put(_ b: UInt8) {
        let cols = max(columns(), 2)
        if b & 0xC0 == 0x80, cursor > 0, cursor <= row.count {   // UTF-8 continuation: same cell
            row[cursor - 1].append(b); return
        }
        if cursor >= cols {                 // pending wrap: continue on a new screen row
            done.append(row.map { $0 }.flatMap { $0 })
            row = []; cursor = 0
        }
        if cursor < row.count { row[cursor] = [b] } else {
            while row.count < cursor { row.append([0x20]) }
            row.append([b])
        }
        cursor += 1
    }

    private func flushLine(force: Bool) {
        guard force || !row.isEmpty || !done.isEmpty else { return }
        var bytes = done.flatMap { $0 } + row.flatMap { $0 }
        while bytes.last == 0x20 { bytes.removeLast() }
        bytes.append(0x0a)
        handle.write(Data(bytes))
        done = []; row = []; cursor = 0
    }

    private func handleCSI(_ final: UInt8) {
        let n = Int(String(decoding: csi.filter { $0 >= 0x30 && $0 <= 0x39 }, as: UTF8.self)) ?? 0
        switch final {
        case UInt8(ascii: "K"):            // erase in line
            if n == 0, cursor < row.count { row.removeSubrange(cursor...) }
            else if n == 2 { row = [] }
        case UInt8(ascii: "C"): cursor += max(n, 1)                 // cursor forward
        case UInt8(ascii: "D"): cursor = max(0, cursor - max(n, 1)) // cursor back
        case UInt8(ascii: "G"): cursor = max(0, max(n, 1) - 1)      // column absolute
        case UInt8(ascii: "P"):                                    // delete characters
            let k = max(n, 1)
            if cursor < row.count { row.removeSubrange(cursor..<min(row.count, cursor + k)) }
        default: break
        }
    }

    func append(_ bytes: ArraySlice<UInt8>) {
        for b in bytes {
            switch esc {
            case 1:
                if b == UInt8(ascii: "[") { esc = 2; csi = [] }
                else if b == UInt8(ascii: "]") || b == UInt8(ascii: "P") || b == UInt8(ascii: "_") { esc = 3 }
                else { esc = 0 }
                continue
            case 2:
                if b >= 0x40 && b <= 0x7e { handleCSI(b); esc = 0 } else { csi.append(b) }
                continue
            case 3:
                if b == 0x07 { esc = 0 } else if b == 0x1b { esc = 4 }
                continue
            case 4:
                esc = (b == UInt8(ascii: "\\")) ? 0 : 3
                continue
            default: break
            }
            switch b {
            case 0x1b: esc = 1
            case 0x0d: cursor = 0
            case 0x0a: flushLine(force: true)
            case 0x08: cursor = max(0, cursor - 1)
            case 0x09: repeat { put(0x20) } while cursor % 8 != 0
            default:
                if b < 0x20 || b == 0x7f { break }
                put(b)
            }
        }
    }

    func close() {
        flushLine(force: false)
        let stamp = DateFormatter.localizedString(from: Date(), dateStyle: .medium, timeStyle: .medium)
        handle.write(Data("===== log closed \(stamp) =====\n".utf8))
        try? handle.close()
    }
}
