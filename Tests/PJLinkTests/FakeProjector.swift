import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// A tiny PJLink projector on 127.0.0.1. `reply` maps a command line to a response.
final class FakeProjector {
    let port: UInt16
    private let listener: Int32
    private let lock = NSLock()
    private var log: [String] = []
    var received: [String] { lock.withLock { log } }

    init(greeting: String = "PJLINK 0", reply: @escaping (String) -> String?) {
        #if canImport(Darwin)
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        #else
        let fd = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
        #endif
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                precondition(bind(fd, $0, size) == 0)
                precondition(listen(fd, 5) == 0)
                getsockname(fd, $0, &size)
            }
        }
        listener = fd
        port = address.sin_port.bigEndian
        Thread.detachNewThread { [self] in
            while true {
                let client = accept(fd, nil, nil)
                guard client >= 0 else { return }
                put(client, greeting)
                var line: [UInt8] = []
                var byte: UInt8 = 0
                while recv(client, &byte, 1, 0) == 1 {
                    guard byte == 13 else { line.append(byte); continue }
                    let command = String(decoding: line, as: UTF8.self)
                    line = []
                    lock.withLock { log.append(command) }
                    if let answer = reply(command) { put(client, answer) }
                }
                close(client)
            }
        }
    }

    /// Splits each reply in two, as a real network may.
    private func put(_ fd: Int32, _ text: String) {
        let bytes = Array((text + "\r").utf8)
        let half = bytes.count / 2
        _ = send(fd, Array(bytes[..<half]), half, 0)
        usleep(2000)
        _ = send(fd, Array(bytes[half...]), bytes.count - half, 0)
    }
}
