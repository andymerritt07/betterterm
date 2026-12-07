import Foundation
import Network

/// Built-in Telnet client (macOS no longer ships `telnet`). Handles the option
/// negotiation network gear expects: echo, suppress-go-ahead, terminal type and window size.
final class TelnetTransport: Transport {
    var onData: (ArraySlice<UInt8>) -> Void = { _ in }
    var onExit: (Int32?) -> Void = { _ in }
    var windowSize: () -> winsize = { winsize(ws_row: 24, ws_col: 80, ws_xpixel: 0, ws_ypixel: 0) }

    private let host: String
    private let port: UInt16
    private var conn: NWConnection?
    private var nawsEnabled = false
    private var finished = false

    // Parser state
    private enum PState { case data, iac, option(UInt8), sb, sbIac }
    private var pstate: PState = .data
    private var sbBuf: [UInt8] = []

    private enum T {
        static let IAC: UInt8 = 255, DONT: UInt8 = 254, DO: UInt8 = 253, WONT: UInt8 = 252, WILL: UInt8 = 251
        static let SB: UInt8 = 250, SE: UInt8 = 240
        static let ECHO: UInt8 = 1, SGA: UInt8 = 3, TTYPE: UInt8 = 24, NAWS: UInt8 = 31, BINARY: UInt8 = 0
    }

    init(host: String, port: Int) {
        self.host = host
        self.port = UInt16(clamping: port)
    }

    func start() throws {
        guard let p = NWEndpoint.Port(rawValue: port) else { throw TransportError(message: "Invalid port \(port)") }
        let c = NWConnection(host: NWEndpoint.Host(host), port: p, using: .tcp)
        conn = c
        c.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.receive()
            case .failed(let e):
                self.onData(Array("\r\nConnection failed: \(e.localizedDescription)\r\n".utf8)[...])
                self.finish(1)
            case .waiting(let e):
                self.onData(Array("\r\nWaiting to connect: \(e.localizedDescription)\r\n".utf8)[...])
            case .cancelled:
                self.finish(0)
            default: break
            }
        }
        c.start(queue: .main)
    }

    private func finish(_ code: Int32) {
        guard !finished else { return }
        finished = true
        conn?.cancel()
        onExit(code)
    }

    private func receive() {
        conn?.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data, !data.isEmpty { self.parse(data) }
            if isComplete || error != nil {
                self.finish(error == nil ? 0 : 1)
            } else {
                self.receive()
            }
        }
    }

    private func parse(_ data: Data) {
        var out: [UInt8] = []
        for b in data {
            switch pstate {
            case .data:
                if b == T.IAC { pstate = .iac } else { out.append(b) }
            case .iac:
                switch b {
                case T.IAC: out.append(b); pstate = .data
                case T.DO, T.DONT, T.WILL, T.WONT: pstate = .option(b)
                case T.SB: sbBuf = []; pstate = .sb
                default: pstate = .data
                }
            case .option(let verb):
                negotiate(verb, b)
                pstate = .data
            case .sb:
                if b == T.IAC { pstate = .sbIac } else { sbBuf.append(b) }
            case .sbIac:
                if b == T.SE { subnegotiation(sbBuf); pstate = .data }
                else { sbBuf.append(b); pstate = .sb }
            }
        }
        if !out.isEmpty { onData(out[...]) }
    }

    private func negotiate(_ verb: UInt8, _ opt: UInt8) {
        switch verb {
        case T.WILL:
            // Let the server echo and suppress go-ahead; refuse the rest.
            let ok = opt == T.ECHO || opt == T.SGA || opt == T.BINARY
            raw([T.IAC, ok ? T.DO : T.DONT, opt])
        case T.DO:
            switch opt {
            case T.TTYPE, T.SGA, T.BINARY:
                raw([T.IAC, T.WILL, opt])
            case T.NAWS:
                raw([T.IAC, T.WILL, opt])
                nawsEnabled = true
                resized()
            default:
                raw([T.IAC, T.WONT, opt])
            }
        case T.DONT:
            raw([T.IAC, T.WONT, opt])
        default: break // WONT: nothing to answer
        }
    }

    private func subnegotiation(_ buf: [UInt8]) {
        // TTYPE SEND -> TTYPE IS "XTERM-256COLOR"
        if buf.first == T.TTYPE, buf.count >= 2, buf[1] == 1 {
            raw([T.IAC, T.SB, T.TTYPE, 0] + Array("XTERM-256COLOR".utf8) + [T.IAC, T.SE])
        }
    }

    private func raw(_ bytes: [UInt8]) {
        conn?.send(content: Data(bytes), completion: .contentProcessed { _ in })
    }

    func send(_ bytes: ArraySlice<UInt8>) {
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count + 4)
        for b in bytes {
            if b == T.IAC { out += [T.IAC, T.IAC] }
            else if b == 0x0d { out += [0x0d, 0x00] }   // CR NUL, per RFC 854
            else { out.append(b) }
        }
        raw(out)
    }

    func resized() {
        guard nawsEnabled else { return }
        let ws = windowSize()
        var payload: [UInt8] = []
        for v in [ws.ws_col, ws.ws_row] {
            for byte in [UInt8(v >> 8), UInt8(v & 0xff)] {
                payload.append(byte)
                if byte == T.IAC { payload.append(T.IAC) }
            }
        }
        raw([T.IAC, T.SB, T.NAWS] + payload + [T.IAC, T.SE])
    }

    func stop() {
        conn?.cancel()
        finish(0)
    }
}
