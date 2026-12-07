import AppKit

// Shared by every app Claude builds for this Mac (same file in each project; keep them in step).
//
// Two jobs:
//  1. An installed copy in /Applications checks for a newer build on this Mac (the project's
//     build output, recorded in Info.plist as UpdateSourcePath, or a newer copy dropped straight
//     into /Applications) and offers "Update & Relaunch".
//  2. A copy opened from anywhere else (a zip in Downloads, a USB stick) looks for an existing copy
//     in /Applications and offers to update it, or to install itself there if there's none.
//
// Builds are ordered by CFBundleVersion, which build.sh stamps with the build time (YYYYMMDDHHMMSS).

@MainActor
final class Updater: NSObject {
    static let shared = Updater()

    private var timer: Timer?
    private var lastCheck = Date.distantPast
    private var declinedVersion = 0
    private var showingAlert = false

    private var appName: String {
        Bundle.main.bundleURL.deletingPathExtension().lastPathComponent
    }
    private var displayName: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String) ?? appName
    }
    private var installedURL: URL {
        URL(fileURLWithPath: "/Applications").appendingPathComponent(Bundle.main.bundleURL.lastPathComponent)
    }
    private var sourceURL: URL? {
        (Bundle.main.object(forInfoDictionaryKey: "UpdateSourcePath") as? String).map { URL(fileURLWithPath: $0) }
    }
    private var runningBuild: Int { Self.build(of: Bundle.main.infoDictionary) }

    // MARK: Start

    /// Call from applicationDidFinishLaunching.
    func start() {
        let here = Bundle.main.bundleURL.resolvingSymlinksInPath().standardizedFileURL.path
        let inApplications = here == installedURL.standardizedFileURL.path
        let isDevBuild = sourceURL.map { $0.resolvingSymlinksInPath().standardizedFileURL.path == here } ?? false

        if !inApplications && !isDevBuild {
            // Opened from a zip or another folder: deal with the copy in /Applications first.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.offerInstallFromHere() }
            return
        }
        guard inApplications else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { self.check(userInitiated: false) }
        timer = Timer.scheduledTimer(withTimeInterval: 2 * 3600, repeats: true) { _ in
            MainActor.assumeIsolated { Updater.shared.check(userInitiated: false) }
        }
        NotificationCenter.default.addObserver(self, selector: #selector(becameActive),
                                               name: NSApplication.didBecomeActiveNotification, object: nil)
    }

    @objc private func becameActive() {
        if Date().timeIntervalSince(lastCheck) > 15 * 60 { check(userInitiated: false) }
    }

    /// Target for a "Check for Updates…" menu item.
    @objc func checkForUpdates(_ sender: Any?) { check(userInitiated: true) }

    // MARK: Checking

    struct Candidate {
        let url: URL
        let build: Int
        let version: String
        let alreadyInstalled: Bool   // the copy in /Applications itself is newer than what's running
    }

    func newestAvailable() -> Candidate? {
        var best: Candidate?
        func consider(_ url: URL, installed: Bool) {
            guard let info = Self.info(at: url) else { return }
            let b = Self.build(of: info)
            guard b > runningBuild, b > (best?.build ?? 0),
                  (info["CFBundleIdentifier"] as? String) == Bundle.main.bundleIdentifier else { return }
            best = Candidate(url: url, build: b, version: Self.versionText(info), alreadyInstalled: installed)
        }
        consider(installedURL, installed: true)
        if let s = sourceURL { consider(s, installed: false) }
        return best
    }

    func check(userInitiated: Bool) {
        lastCheck = Date()
        guard !showingAlert else { return }
        guard let c = newestAvailable() else {
            if userInitiated { inform("\(displayName) is up to date.", "You have version \(Self.versionText(Bundle.main.infoDictionary)).") }
            return
        }
        if !userInitiated && c.build == declinedVersion { return }

        let a = NSAlert()
        a.messageText = "A new version of \(displayName) is available"
        a.informativeText = "New: \(c.version)\nYou have: \(Self.versionText(Bundle.main.infoDictionary))\n\n"
            + "\(displayName) will quit and reopen with the new version."
        a.addButton(withTitle: "Update & Relaunch")
        a.addButton(withTitle: "Later")
        if run(a) == .alertFirstButtonReturn {
            if c.alreadyInstalled { relaunch(installedURL) } else { install(from: c.url) }
        } else {
            declinedVersion = c.build   // don't nag again until something newer appears
        }
    }

    // MARK: Running from outside /Applications

    private func offerInstallFromHere() {
        let me = Bundle.main.bundleURL
        let mine = Self.versionText(Bundle.main.infoDictionary)
        let a = NSAlert()
        if let info = Self.info(at: installedURL) {
            let theirs = Self.build(of: info)
            if runningBuild > theirs {
                a.messageText = "Update \(displayName) in Applications?"
                a.informativeText = "This copy is version \(mine). The one in your Applications folder is \(Self.versionText(info)). "
                    + "Replace it with this version and open it from there?"
                a.addButton(withTitle: "Update & Relaunch")
                a.addButton(withTitle: "Not Now")
                if run(a) == .alertFirstButtonReturn { install(from: me) }
            } else {
                a.messageText = "\(displayName) is already in Applications"
                a.informativeText = runningBuild == theirs
                    ? "The copy in your Applications folder is the same version (\(mine)). Open that one instead?"
                    : "The copy in your Applications folder is newer (\(Self.versionText(info))) than this one (\(mine)). Open that one instead?"
                a.addButton(withTitle: "Open Installed Copy")
                a.addButton(withTitle: "Keep Using This One")
                if run(a) == .alertFirstButtonReturn { relaunch(installedURL) }
            }
        } else {
            a.messageText = "Install \(displayName) in Applications?"
            a.informativeText = "Copies \(displayName) into your Applications folder so it's easy to find and can update itself, then opens it from there."
            a.addButton(withTitle: "Install & Relaunch")
            a.addButton(withTitle: "Not Now")
            if run(a) == .alertFirstButtonReturn { install(from: me) }
        }
    }

    // MARK: Installing

    func install(from source: URL) {
        let dest = installedURL
        let staging = dest.deletingLastPathComponent().appendingPathComponent(".\(dest.lastPathComponent).updating")
        do {
            try? FileManager.default.removeItem(at: staging)
            try Self.runTool("/usr/bin/ditto", [source.path, staging.path])
            // Downloaded zips are quarantined; this is the user's own build, so clear it.
            try? Self.runTool("/usr/bin/xattr", ["-dr", "com.apple.quarantine", staging.path])
            if FileManager.default.fileExists(atPath: dest.path) {
                _ = try FileManager.default.replaceItemAt(dest, withItemAt: staging)
            } else {
                try FileManager.default.moveItem(at: staging, to: dest)
            }
        } catch {
            try? FileManager.default.removeItem(at: staging)
            inform("Couldn't update \(displayName)", "\(error.localizedDescription)\n\nYou can drag the new \(dest.lastPathComponent) into Applications yourself.")
            return
        }
        relaunch(dest)
    }

    /// Quits, then opens `app` once this process has gone.
    func relaunch(_ app: URL) {
        let pid = ProcessInfo.processInfo.processIdentifier
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$1\"", "sh", app.path]
        try? p.run()
        NSApp.terminate(nil)
    }

    // MARK: Helpers

    private func run(_ a: NSAlert) -> NSApplication.ModalResponse {
        showingAlert = true
        defer { showingAlert = false }
        NSApp.activate(ignoringOtherApps: true)
        return a.runModal()
    }

    private func inform(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        _ = run(a)
    }

    static func info(at app: URL) -> [String: Any]? {
        NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")) as? [String: Any]
    }

    static func build(of info: [String: Any]?) -> Int {
        Int((info?["CFBundleVersion"] as? String) ?? "") ?? 0
    }

    /// "0.2.5, built Dec 7, 5:38 PM"
    static func versionText(_ info: [String: Any]?) -> String {
        let short = (info?["CFBundleShortVersionString"] as? String) ?? "?"
        let b = (info?["CFBundleVersion"] as? String) ?? "?"
        let parse = DateFormatter()
        parse.locale = Locale(identifier: "en_US_POSIX")
        parse.dateFormat = b.count == 14 ? "yyyyMMddHHmmss" : "yyyyMMddHHmm"
        if b.count >= 12, let d = parse.date(from: b) {
            return "\(short), built \(d.formatted(.dateTime.month(.abbreviated).day().hour().minute()))"
        }
        return "\(short) (\(b))"
    }

    private static func runTool(_ path: String, _ args: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let err = Pipe()
        p.standardError = err
        try p.run()
        p.waitUntilExit()
        if p.terminationStatus != 0 {
            let msg = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw NSError(domain: "Updater", code: Int(p.terminationStatus),
                          userInfo: [NSLocalizedDescriptionKey: msg.isEmpty ? "\(path) failed" : msg])
        }
    }
}
