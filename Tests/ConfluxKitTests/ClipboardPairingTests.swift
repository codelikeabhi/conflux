import AppKit
import Network
import XCTest
@testable import ConfluxKit

final class ClipboardPairingTests: XCTestCase {
    func testPausePersistsAndForgetRevokes() throws {
        XCTAssertEqual(ClipboardPairing.comparison(host: "AAA", client: "BBB"), "9307291619B285957578CA29")
        let name = UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { prefs.removePersistentDomain(forName: name) }
        func fresh() -> ClipboardSync {
            ClipboardSync(preferences: prefs, pasteboard: { XCTFail("unexpected clipboard access"); return .withUniqueName() })
        }
        let sync = fresh()
        sync.suspend()
        sync.remember("bad")
        XCTAssertFalse(sync.paired)
        sync.remember(String(repeating: "A", count: 64))
        XCTAssertTrue(sync.paired)
        XCTAssertEqual(sync.state, .off)
        sync.pause()
        let relaunched = fresh()
        relaunched.wake()
        XCTAssertTrue(relaunched.paused)
        XCTAssertEqual(relaunched.state, .off)
        relaunched.suspend()
        relaunched.resume()
        XCTAssertFalse(fresh().paused)
        XCTAssertEqual(relaunched.state, .off)
        relaunched.forget()
        XCTAssertFalse(fresh().paired)
        XCTAssertFalse(fresh().paused)
    }

    func testMutualApproval() throws {
        guard let executable = ProcessInfo.processInfo.environment["CONFLUX_TEST_GO"] else {
            throw XCTSkip("Set CONFLUX_TEST_GO to the Go test binary.")
        }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let mac = try SharingIdentity.load(in: tmp)
        func until(_ condition: () -> Bool) -> Bool {
            let limit = Date().addingTimeInterval(4)
            while !condition(), Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.03)) }
            return condition()
        }
        let cases = [false, true].flatMap { temporary in ["mac", "linux", ""].map { (temporary, $0) } }
        for (temporary, rejection) in cases {
            let name = UUID().uuidString
            let prefs = try XCTUnwrap(UserDefaults(suiteName: name))
            defer { prefs.removePersistentDomain(forName: name) }
            let sync = ClipboardSync(preferences: prefs, pasteboard: { XCTFail(); return .withUniqueName() })
            sync.suspend() // Never start a real clipboard listener in a test.
            let pairing = ClipboardPairing(sync: sync)
            try pairing.start(identity: mac, port: .any, temporary: temporary)
            defer { pairing.cancel() }
            XCTAssertTrue(until { (pairing.port?.rawValue ?? 0) > 0 })
            let port = try XCTUnwrap(pairing.port)
            let child = Process(), input = Pipe(), output = Pipe()
            child.executableURL = URL(fileURLWithPath: executable)
            child.arguments = ["-test.run", "^TestSwiftPairing$", "-test.timeout=12s"]
            child.environment = ["CONFLUX_TEST_PAIR_PORT": String(port.rawValue), "CONFLUX_TEST_REJECT": rejection,
                                 "CONFLUX_TEST_TEMPORARY": temporary ? "1" : "0",
                                 "CONFLUX_TEST_MAC_PIN": mac.fingerprint]
            child.standardInput = input
            child.standardOutput = output
            try child.run()
            defer { if child.isRunning { child.terminate() } }
            guard until({ !pairing.code.isEmpty }) else { XCTFail("Pairing did not reach comparison. \(pairing.error)"); return }
            let code = output.fileHandleForReading.readData(ofLength: 25)
            XCTAssertEqual(String(decoding: code, as: UTF8.self), pairing.code + "\n")
            if rejection != "mac" { pairing.confirm() }
            XCTAssertFalse(sync.paired)
            input.fileHandleForWriting.write(Data((rejection == "linux" ? "no\n" : "yes\n").utf8))
            if rejection == "mac" {
                RunLoop.main.run(until: Date().addingTimeInterval(0.15))
                XCTAssertFalse(sync.paired)
                pairing.cancel()
            }
            XCTAssertTrue(until { !pairing.active && !child.isRunning })
            XCTAssertEqual(child.terminationStatus, 0)
            XCTAssertEqual(sync.paired, rejection.isEmpty && !temporary)
        }
    }
}
