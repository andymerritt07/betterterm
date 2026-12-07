import Foundation
import SwiftTerm

/// Something that moves bytes between a terminal view and the outside world.
protocol Transport: AnyObject {
    var onData: (ArraySlice<UInt8>) -> Void { get set }
    var onExit: (Int32?) -> Void { get set }
    var windowSize: () -> winsize { get set }
    func start() throws
    func send(_ bytes: ArraySlice<UInt8>)
    func resized()
    func stop()
}

struct TransportError: LocalizedError {
    var message: String
    var errorDescription: String? { message }
}

// MARK: - Child process in a pseudo-terminal (local shell, /usr/bin/ssh)

final class PTYTransport: Transport, LocalProcessDelegate {
    var onData: (ArraySlice<UInt8>) -> Void = { _ in }
    var onExit: (Int32?) -> Void = { _ in }
    var windowSize: () -> winsize = { winsize(ws_row: 24, ws_col: 80, ws_xpixel: 0, ws_ypixel: 0) }

    let executable: String
    let args: [String]
    let execName: String?
    let environment: [String]
    let directory: String?
    private var process: LocalProcess?

    init(executable: String, args: [String], execName: String? = nil, extraEnv: [String: String] = [:], directory: String? = nil) {
        self.executable = executable
        self.args = args
        self.execName = execName
        self.directory = directory
        var env = Terminal.getEnvironmentVariables(termName: "xterm-256color", trueColor: true)
        let inherit = ["HOME", "USER", "LOGNAME", "PATH", "SHELL", "SSH_AUTH_SOCK", "TMPDIR", "__CF_USER_TEXT_ENCODING"]
        let pinfo = ProcessInfo.processInfo.environment
        for k in inherit where !env.contains(where: { $0.hasPrefix(k + "=") }) {
            if let v = pinfo[k] { env.append("\(k)=\(v)") }
        }
        if !env.contains(where: { $0.hasPrefix("LANG=") }) { env.append("LANG=en_US.UTF-8") }
        env.append("TERM_PROGRAM=BetterTerm")
        for (k, v) in extraEnv { env.append("\(k)=\(v)") }
        self.environment = env
    }

    func start() throws {
        let p = LocalProcess(delegate: self, dispatchQueue: .main)
        process = p
        if case .failure(let e) = p.startProcessChecked(executable: executable, args: args, environment: environment, execName: execName, currentDirectory: directory) {
            throw TransportError(message: "Could not start \(executable): \(e)")
        }
        resized()
    }

    func send(_ bytes: ArraySlice<UInt8>) { process?.send(data: bytes) }

    func resized() {
        var ws = windowSize()
        _ = process?.updateWindowSize(&ws)
    }

    func stop() {
        if let p = process, p.running { p.terminate() }
    }

    var isRunning: Bool { process?.running ?? false }

    // LocalProcessDelegate
    func processTerminated(_ source: LocalProcess, exitCode: Int32?) { onExit(exitCode) }
    func dataReceived(slice: ArraySlice<UInt8>) { onData(slice) }
    func getWindowSize() -> winsize { windowSize() }
}

// MARK: - Serial console (USB-serial adapters show up as /dev/cu.*)

final class SerialTransport: Transport {
    var onData: (ArraySlice<UInt8>) -> Void = { _ in }
    var onExit: (Int32?) -> Void = { _ in }
    var windowSize: () -> winsize = { winsize() }

    let device: String
    let baud: Int
    private var fd: Int32 = -1
    private var source: DispatchSourceRead?

    init(device: String, baud: Int) {
        self.device = device
        self.baud = baud
    }

    static func availableDevices() -> [String] {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: "/dev")) ?? []
        return files.filter { $0.hasPrefix("cu.") && !$0.contains("Bluetooth") && !$0.contains("debug-console") }
            .sorted().map { "/dev/" + $0 }
    }

    static let baudRates = [1200, 2400, 4800, 9600, 19200, 38400, 57600, 115200, 230400, 460800, 921600]

    func start() throws {
        fd = open(device, O_RDWR | O_NOCTTY | O_NONBLOCK)
        guard fd >= 0 else {
            throw TransportError(message: "Could not open \(device): \(String(cString: strerror(errno))). Is the cable plugged in, or is another app using the port?")
        }
        _ = ioctl(fd, TIOCEXCL)
        var t = termios()
        tcgetattr(fd, &t)
        cfmakeraw(&t)
        t.c_cflag |= tcflag_t(CLOCAL | CREAD)
        t.c_cflag &= ~tcflag_t(CSTOPB | PARENB | CRTSCTS)
        t.c_cflag = (t.c_cflag & ~tcflag_t(CSIZE)) | tcflag_t(CS8)
        t.c_iflag &= ~tcflag_t(IXON | IXOFF | IXANY)
        cfsetspeed(&t, speed_t(baud))
        if tcsetattr(fd, TCSANOW, &t) != 0 {
            // Non-standard rates go through the IOSSIOSPEED ioctl.
            var speed = speed_t(baud)
            _ = ioctl(fd, 0x80085402 /* IOSSIOSPEED */, &speed)
        }

        let src = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        src.setEventHandler { [weak self] in
            guard let self else { return }
            var buf = [UInt8](repeating: 0, count: 8192)
            let n = read(self.fd, &buf, buf.count)
            if n > 0 {
                self.onData(buf[0..<n])
            } else if n == 0 || (errno != EAGAIN && errno != EINTR) {
                self.closePort()
                self.onExit(1)
            }
        }
        src.resume()
        source = src
    }

    func send(_ bytes: ArraySlice<UInt8>) {
        guard fd >= 0 else { return }
        bytes.withUnsafeBytes { raw in
            var off = 0
            var tries = 0
            while off < raw.count && tries < 1000 {
                let n = write(fd, raw.baseAddress! + off, raw.count - off)
                if n > 0 { off += n } else if errno == EAGAIN { tries += 1; usleep(1000) } else { break }
            }
        }
    }

    func resized() {}

    func stop() {
        guard fd >= 0 else { return }
        closePort()
        onExit(0)
    }

    /// Sends a serial BREAK (used for ROMMON / password recovery).
    func sendBreak() {
        guard fd >= 0 else { return }
        tcsendbreak(fd, 0)
    }

    private func closePort() {
        source?.cancel()
        source = nil
        if fd >= 0 { close(fd); fd = -1 }
    }

    deinit { closePort() }
}
