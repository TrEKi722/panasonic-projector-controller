import Foundation
#if canImport(Darwin)
import Darwin
import CryptoKit
#else
import Glibc
import Crypto
#endif

public enum PJLinkError: Error, Equatable {
    case invalidAddress
    case unreachable
    case timedOut
    case notAProjector
    case wrongPassword
    case unsupported        // ERR1 / ERR2
    case busy               // ERR3: e.g. warming up or cooling down
    case projectorFailure   // ERR4
}

/// One short-lived TCP connection to a PJLink projector.
final class Connection {
    private let fd: Int32
    private let timeoutMs: Int32
    private var buffer: [UInt8] = []
    private var digest = ""

    init(host: String, port: UInt16, password: String, timeout: TimeInterval) throws {
        timeoutMs = Int32(timeout * 1000)

        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        guard inet_pton(AF_INET, host, &address.sin_addr) == 1 else {
            throw PJLinkError.invalidAddress
        }

        #if canImport(Darwin)
        fd = socket(AF_INET, SOCK_STREAM, 0)
        #else
        fd = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
        #endif
        guard fd >= 0 else { throw PJLinkError.unreachable }
        // From here on deinit closes the socket, including when init throws.

        #if canImport(Darwin)
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        #endif
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)

        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        if result != 0 {
            guard errno == EINPROGRESS else { throw PJLinkError.unreachable }
            try wait(for: Int16(POLLOUT))
            var status: Int32 = 0
            var size = socklen_t(MemoryLayout<Int32>.size)
            getsockopt(fd, SOL_SOCKET, SO_ERROR, &status, &size)
            guard status == 0 else { throw PJLinkError.unreachable }
        }

        try authenticate(password: password)
    }

    deinit {
        if fd >= 0 { close(fd) }
    }

    private func authenticate(password: String) throws {
        let greeting = try readLine().split(separator: " ").map(String.init)
        guard greeting.first?.uppercased() == "PJLINK", greeting.count >= 2 else {
            throw PJLinkError.notAProjector
        }
        if greeting[1] == "1", greeting.count >= 3 {
            let hash = Insecure.MD5.hash(data: Data((greeting[2] + password).utf8))
            digest = hash.map { String(format: "%02x", $0) }.joined()
        }
    }

    /// Sends e.g. ("1", "POWR", "?") and returns the text after "=".
    func send(_ command: String, _ parameter: String, commandClass: String = "1") throws -> String {
        let header = "%\(commandClass)\(command)"
        try write(digest + "\(header) \(parameter)\r")
        // The digest is only needed on the first command of a connection.
        digest = ""

        while true {
            let line = try readLine()
            if line.uppercased() == "PJLINK ERRA" { throw PJLinkError.wrongPassword }
            guard line.uppercased().hasPrefix(header + "=") else { continue }
            let value = String(line.dropFirst(header.count + 1))
            switch value.uppercased() {
            case "ERR1", "ERR2": throw PJLinkError.unsupported
            case "ERR3": throw PJLinkError.busy
            case "ERR4": throw PJLinkError.projectorFailure
            default: return value
            }
        }
    }

    private func write(_ text: String) throws {
        #if canImport(Darwin)
        let flags: Int32 = 0
        #else
        let flags = Int32(MSG_NOSIGNAL)
        #endif
        var bytes = Array(text.utf8)
        while !bytes.isEmpty {
            try wait(for: Int16(POLLOUT))
            let sent = Glue.send(fd, bytes, bytes.count, flags)
            guard sent > 0 else { throw PJLinkError.unreachable }
            bytes.removeFirst(sent)
        }
    }

    private func readLine() throws -> String {
        while true {
            if let end = buffer.firstIndex(of: 13) {
                let line = String(decoding: buffer[..<end], as: UTF8.self)
                buffer.removeSubrange(...end)
                return line.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard buffer.count < 4096 else { throw PJLinkError.notAProjector }
            try wait(for: Int16(POLLIN))
            var chunk = [UInt8](repeating: 0, count: 512)
            let count = recv(fd, &chunk, chunk.count, 0)
            guard count > 0 else { throw PJLinkError.unreachable }
            buffer.append(contentsOf: chunk[..<count])
        }
    }

    private func wait(for events: Int16) throws {
        var descriptor = pollfd(fd: fd, events: events, revents: 0)
        let ready = poll(&descriptor, 1, timeoutMs)
        if ready == 0 { throw PJLinkError.timedOut }
        if ready < 0 { throw PJLinkError.unreachable }
    }
}

/// `Connection.send` hides the C function of the same name.
private enum Glue {
    static func send(_ fd: Int32, _ bytes: [UInt8], _ count: Int, _ flags: Int32) -> Int {
        #if canImport(Darwin)
        return Darwin.send(fd, bytes, count, flags)
        #else
        return Glibc.send(fd, bytes, count, flags)
        #endif
    }
}
