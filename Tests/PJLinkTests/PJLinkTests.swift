import XCTest
@testable import PJLink

final class PJLinkTests: XCTestCase {
    private func projector(_ fake: FakeProjector, password: String = "") -> Projector {
        Projector(host: "127.0.0.1", port: fake.port, password: password, timeout: 0.5)
    }

    private func answers(_ table: [String: String]) -> (String) -> String? {
        { command in
            table[command].map { "\(command.prefix(6))=\($0)" } ?? "\(command.prefix(6))=ERR1"
        }
    }

    func testStatusWhenOn() throws {
        let fake = FakeProjector(reply: answers([
            "%1POWR ?": "1", "%1AVMT ?": "31", "%1INPT ?": "32", "%1LAMP ?": "1234 1", "%1ERST ?": "000020",
        ]))
        XCTAssertEqual(try projector(fake).status(), ProjectorStatus(
            power: .on, blanked: true, input: "32", lampHours: 1234, problems: ["Filter error"]))
    }

    func testStandbySkipsPictureQueriesAndToleratesRefusals() throws {
        let fake = FakeProjector(reply: answers(["%1POWR ?": "0", "%1LAMP ?": "ERR3"]))
        XCTAssertEqual(try projector(fake).status(), ProjectorStatus(power: .off))
        XCTAssertFalse(fake.received.contains("%1AVMT ?"))
    }

    func testPowerCommands() throws {
        let fake = FakeProjector(reply: answers(["%1POWR 1": "OK", "%1POWR 0": "OK"]))
        try projector(fake).setPower(true)
        try projector(fake).setPower(false)
        XCTAssertEqual(fake.received, ["%1POWR 1", "%1POWR 0"])
    }

    func testBusy() {
        let fake = FakeProjector(reply: answers(["%1POWR 1": "ERR3"]))
        XCTAssertThrowsError(try projector(fake).setPower(true)) { XCTAssertEqual($0 as? PJLinkError, .busy) }
    }

    func testBlankFallsBackToVideoOnlyMute() throws {
        let fake = FakeProjector(reply: answers(["%1AVMT 31": "ERR2", "%1AVMT 11": "OK"]))
        try projector(fake).setBlanked(true)
        XCTAssertEqual(fake.received, ["%1AVMT 31", "%1AVMT 11"])
    }

    func testPasswordDigest() throws {
        // Worked example from the PJLink specification.
        let digest = "5d8409bc1c3fa39749434aa3a5c38682"
        let fake = FakeProjector(greeting: "PJLINK 1 498e4a67") {
            $0 == digest + "%1POWR 1" ? "%1POWR=OK" : "PJLINK ERRA"
        }
        try projector(fake, password: "JBMIAProjectorLink").setPower(true)
        XCTAssertThrowsError(try projector(fake, password: "nope").setPower(true)) {
            XCTAssertEqual($0 as? PJLinkError, .wrongPassword)
        }
    }

    func testInputNames() throws {
        let class1 = FakeProjector(reply: answers(["%1INST ?": "11 31 32", "%1CLSS ?": "1"]))
        XCTAssertEqual(try projector(class1).inputs().map(\.name), ["Computer 1", "Digital 1", "Digital 2"])
        let class2 = FakeProjector(reply: answers(["%1INST ?": "31 32", "%1CLSS ?": "2", "%2INNM ?31": "HDMI1"]))
        XCTAssertEqual(try projector(class2).inputs().map(\.name), ["HDMI1", "Digital 2"])
    }

    func testConnectionFailures() {
        let silent = FakeProjector { _ in nil }
        XCTAssertThrowsError(try projector(silent).status()) { XCTAssertEqual($0 as? PJLinkError, .timedOut) }
        let other = FakeProjector(greeting: "NTCONTROL 0") { _ in nil }
        XCTAssertThrowsError(try projector(other).status()) { XCTAssertEqual($0 as? PJLinkError, .notAProjector) }
        XCTAssertThrowsError(try Projector(host: "127.0.0.1", port: 1).status()) {
            XCTAssertEqual($0 as? PJLinkError, .unreachable)
        }
        XCTAssertThrowsError(try Projector(host: "oops").status()) {
            XCTAssertEqual($0 as? PJLinkError, .invalidAddress)
        }
    }

    func testPendingPower() {
        let now = Date()
        let on = PendingPower(on: true, now: now)
        XCTAssertEqual(on.apply(to: .off, now: now), .warming)
        XCTAssertEqual(on.apply(to: .on, now: now), .on)
        XCTAssertEqual(on.apply(to: .off, now: now.addingTimeInterval(20)), .off)
        XCTAssertEqual(PendingPower(on: false, now: now).apply(to: .on, now: now), .cooling)
    }
}
