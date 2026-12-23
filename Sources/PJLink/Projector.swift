import Foundation

public enum Power: String, Sendable {
    case off = "0", on = "1", cooling = "2", warming = "3"
}

public struct ProjectorInput: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
}

public struct ProjectorStatus: Equatable, Sendable {
    public var power: Power
    /// nil when the projector doesn't report it (for example while off).
    public var blanked: Bool?
    public var input: String?
    public var lampHours: Int?
    /// Problems the projector reports, e.g. ["Filter warning"].
    public var problems: [String] = []
}

/// Talks to one projector. Every call opens a connection, does its work and
/// closes it, so the app never blocks other controllers. Calls block: run
/// them off the main thread.
public struct Projector: Sendable {
    public var host: String
    public var port: UInt16
    public var password: String
    public var timeout: TimeInterval

    public init(host: String, port: UInt16 = 4352, password: String = "", timeout: TimeInterval = 5) {
        self.host = host
        self.port = port
        self.password = password
        self.timeout = timeout
    }

    private func connect() throws -> Connection {
        try Connection(host: host, port: port, password: password, timeout: timeout)
    }

    public func status() throws -> ProjectorStatus {
        let connection = try connect()
        guard let power = Power(rawValue: try connection.send("POWR", "?")) else {
            throw PJLinkError.notAProjector
        }
        var status = ProjectorStatus(power: power)
        if power == .on {
            // 11 = picture muted, 21 = sound only, 31 = both.
            if let mute = try optional({ try connection.send("AVMT", "?") }) {
                status.blanked = mute == "11" || mute == "31"
            }
            status.input = try optional { try connection.send("INPT", "?") }
        }
        if let lamp = try optional({ try connection.send("LAMP", "?") }) {
            status.lampHours = lamp.split(separator: " ").first.flatMap { Int($0) }
        }
        if let errors = try optional({ try connection.send("ERST", "?") }) {
            status.problems = Self.problems(from: errors)
        }
        return status
    }

    public func setPower(_ on: Bool) throws {
        _ = try connect().send("POWR", on ? "1" : "0")
    }

    public func setBlanked(_ blanked: Bool) throws {
        let connection = try connect()
        let suffix = blanked ? "1" : "0"
        do {
            _ = try connection.send("AVMT", "3" + suffix)
        } catch PJLinkError.unsupported {
            _ = try connection.send("AVMT", "1" + suffix)
        }
    }

    public func setInput(_ id: String) throws {
        _ = try connect().send("INPT", id)
    }

    /// The projector's inputs, with its own names for them where it has Class 2.
    public func inputs() throws -> [ProjectorInput] {
        let connection = try connect()
        let ids = try connection.send("INST", "?").split(separator: " ").map(String.init)
        let isClass2 = try optional { try connection.send("CLSS", "?") } == "2"
        return try ids.map { id in
            var name: String?
            if isClass2 {
                name = try optional { try connection.send("INNM", "?" + id, commandClass: "2") }
            }
            return ProjectorInput(id: id, name: name.flatMap { $0.isEmpty ? nil : $0 } ?? Self.genericName(id))
        }
    }

    /// Projectors may refuse an extra query; that shouldn't hide the power
    /// state. Connection problems still count as failures.
    private func optional<T>(_ query: () throws -> T) throws -> T? {
        do {
            return try query()
        } catch PJLinkError.unsupported, PJLinkError.busy, PJLinkError.projectorFailure {
            return nil
        }
    }

    static func genericName(_ id: String) -> String {
        let kinds: [Character: String] = [
            "1": "Computer", "2": "Video", "3": "Digital", "4": "Storage", "5": "Network", "6": "Internal",
        ]
        guard let first = id.first, let kind = kinds[first] else { return "Input \(id)" }
        return "\(kind) \(id.dropFirst())"
    }

    static func problems(from response: String) -> [String] {
        let parts = ["Fan", "Lamp", "Temperature", "Cover", "Filter", "Other"]
        return zip(parts, response).compactMap { part, level in
            switch level {
            case "1": return "\(part) warning"
            case "2": return "\(part) error"
            default: return nil
            }
        }
    }
}

/// Covers the few seconds after On/Off when the projector still reports its old state.
public struct PendingPower: Sendable {
    public let on: Bool
    public let expires: Date

    public init(on: Bool, now: Date = Date(), grace: TimeInterval = 15) {
        self.on = on
        self.expires = now.addingTimeInterval(grace)
    }

    /// What to show, given what the projector reported.
    public func apply(to reported: Power, now: Date = Date()) -> Power {
        guard now < expires else { return reported }
        switch (on, reported) {
        case (true, .off): return .warming
        case (false, .on): return .cooling
        default: return reported
        }
    }
}
