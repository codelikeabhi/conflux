import AppKit
import Network
import XCTest

@testable import ConfluxKit

final class ClipboardJoinTests: XCTestCase {
    private func until(_ predicate: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline && !predicate() { RunLoop.main.run(until: Date().addingTimeInterval(0.03)) }
        return predicate()
    }

    private func identity() throws -> SharingIdentity {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        return try SharingIdentity.load(in: folder)
    }

    private func isolated() throws -> UserDefaults {
        let key = UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: key))
        addTeardownBlock { prefs.removePersistentDomain(forName: key) }
        return prefs
    }

    private func suspended(_ prefs: UserDefaults) -> ClipboardSync {
        let sync = ClipboardSync(
            preferences: prefs,
            pasteboard: {
                XCTFail()
                return .withUniqueName()
            })
        sync.suspend()
        return sync
    }

    func testLegacyAndAddressChangesWhilePaused() throws {
        for address in ["host.local", "127.0.0.1", "::1"] { XCTAssertTrue(ClipboardSync.validHost(address)) }
        for address in ["", " bad ", "a/b", "a:b", "host:24802", "user@host", "-a", "a..b"] {
            XCTAssertFalse(ClipboardSync.validHost(address))
        }
        let prefs = try isolated()
        let pin = String(repeating: "A", count: 64)
        prefs.set(pin, forKey: "clipboard.linuxFingerprint")
        prefs.set(true, forKey: "clipboard.paused")
        let device = suspended(prefs)
        XCTAssertTrue(device.paired && device.paused)
        XCTAssertNil(device.hostAddress)
        device.updateAddress("new.local")
        XCTAssertNil(device.hostAddress)
        device.forget()
        XCTAssertNil(prefs.string(forKey: "clipboard.linuxFingerprint"))
        device.remember(pin, host: "old.local")
        device.pause()
        device.updateAddress("bad host")
        XCTAssertEqual(device.hostAddress, "old.local")
        device.updateAddress("new.local")
        let restored = suspended(prefs)
        XCTAssertTrue(restored.paired && restored.paused)
        XCTAssertEqual(restored.hostAddress, "new.local")
        restored.forget()
        XCTAssertFalse(suspended(prefs).paired)
    }

    func testMacPairBothDirectionsRequireApproval() throws {
        let a = try identity()
        let b = try identity()
        for decision in ["rejectHost", "rejectClient", "approve"] {
            let host = suspended(try isolated())
            let client = suspended(try isolated())
            let server = ClipboardPairing(sync: host)
            let join = ClipboardPairing(sync: client)
            defer {
                server.cancel()
                join.cancel()
            }
            try server.start(identity: a, port: .any)
            XCTAssertTrue(until { (server.port?.rawValue ?? 0) > 0 })
            try join.start(identity: b, port: try XCTUnwrap(server.port), joining: "127.0.0.1")
            guard until({ !server.code.isEmpty && !join.code.isEmpty }) else {
                XCTFail("Comparison failed \(server.error) \(join.error)")
                return
            }
            XCTAssertEqual(server.code, join.code)
            XCTAssertEqual(
                server.code, ClipboardPairing.comparison(host: a.fingerprint, client: b.fingerprint))
            if decision == "rejectClient" {
                server.confirm()
                join.cancel()
            } else {
                join.confirm()
                XCTAssertFalse(client.paired || host.paired)
                if decision == "rejectHost" { server.cancel() } else { server.confirm() }
            }
            XCTAssertTrue(until { !server.active && !join.active })
            XCTAssertEqual(host.paired, decision == "approve")
            XCTAssertEqual(client.paired, decision == "approve")
            XCTAssertNil(host.hostAddress)
            XCTAssertEqual(client.hostAddress, decision == "approve" ? "127.0.0.1" : nil)
        }
    }

    func testMacLoopbackAndRejectedPin() throws {
        let host = try identity()
        let client = try identity()
        for reject in [true, false] {
            let local = NSPasteboard.withUniqueName()
            let remote = NSPasteboard.withUniqueName()
            defer {
                local.releaseGlobally()
                remote.releaseGlobally()
            }
            local.setString("old host", forType: .string)
            remote.setString("old client", forType: .string)
            let a = ClipboardSync(board: local)
            let b = ClipboardSync(board: remote)
            defer {
                a.stop()
                b.stop()
            }
            let server = try SharingServer().parameters(host, pin: client.fingerprint)
            server.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
            let listener = try NWListener(using: server)
            try a.listen(listener)
            XCTAssertTrue(until { (listener.port?.rawValue ?? 0) > 0 })
            let params = try SharingServer().parameters(
                client, pin: reject ? String(repeating: "C", count: 64) : host.fingerprint)
            b.join("127.0.0.1", port: try XCTUnwrap(listener.port), using: params)
            if reject {
                XCTAssertTrue(until { b.state == .off })
                XCTAssertEqual(local.string(forType: .string), "old host")
                XCTAssertEqual(remote.string(forType: .string), "old client")
                continue
            }
            guard until({ a.state == .syncing && b.state == .syncing }) else {
                XCTFail("Connection failed")
                return
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.55))
            XCTAssertEqual(local.string(forType: .string), "old host")
            XCTAssertEqual(remote.string(forType: .string), "old client")
            local.clearContents()
            local.setString("new host", forType: .string)
            XCTAssertTrue(until { remote.string(forType: .string) == "new host" })
            remote.clearContents()
            remote.setString("new client", forType: .string)
            XCTAssertTrue(until { local.string(forType: .string) == "new client" })
            b.suspend()
            XCTAssertTrue(until { a.state == .off })
        }
    }

    func testGoHostSwiftClient() throws {
        guard let executable = ProcessInfo.processInfo.environment["CONFLUX_TEST_GO"] else {
            throw XCTSkip("Set CONFLUX_TEST_GO to the Go test binary.")
        }
        let client = try identity()
        let child = Process()
        let output = Pipe()
        child.executableURL = URL(fileURLWithPath: executable)
        child.arguments = ["-test.run", "^TestSwiftClient$", "-test.timeout=15s"]
        child.environment = ["CONFLUX_TEST_CLIENT_PIN": client.fingerprint]
        child.standardOutput = output
        try child.run()
        defer { if child.isRunning { child.terminate() } }
        let line = String(decoding: output.fileHandleForReading.availableData, as: UTF8.self)
        let fields = line.split(whereSeparator: { $0.isWhitespace })
        guard fields.count == 2, let port = NWEndpoint.Port(String(fields[0])) else {
            XCTFail(line)
            return
        }
        let params = try SharingServer().parameters(client, pin: String(fields[1]))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString("ignore existing text", forType: .string)
        let sync = ClipboardSync(board: board)
        defer { sync.stop() }
        sync.join("127.0.0.1", port: port, using: params)
        guard until({ sync.state == .syncing }) else {
            XCTFail(
                "Handshake failed. \(sync.message) \(String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self))"
            )
            return
        }
        board.clearContents()
        board.setString("Mac → Host", forType: .string)
        XCTAssertTrue(until { board.string(forType: .string) == "Host → Mac" })
        sync.stop()
        child.waitUntilExit()
        XCTAssertEqual(
            child.terminationStatus, 0,
            String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self))
    }
}

extension ClipboardJoinTests {
    private func unusedLoopbackPort() throws -> NWEndpoint.Port {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let probe = try NWListener(using: parameters)
        probe.newConnectionHandler = { $0.cancel() }
        probe.start(queue: .main)
        XCTAssertTrue(until { (probe.port?.rawValue ?? 0) > 0 })
        let port = try XCTUnwrap(probe.port)
        probe.cancel()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        return port
    }

    func testTemporaryPairingAndMixedModeRejection() throws {
        let first = try ClipboardPairing.oneTimeIdentity()
        let second = try ClipboardPairing.oneTimeIdentity()
        XCTAssertNotEqual(first.fingerprint, second.fingerprint)
        let pb = NSPasteboard.withUniqueName()
        let remote = NSPasteboard.withUniqueName()
        defer {
            pb.releaseGlobally()
            remote.releaseGlobally()
        }
        for (hostTemp, joinTemp) in [(true, false), (false, true), (true, true)] {
            let firstDefaults = try isolated()
            let secondDefaults = try isolated()
            let host = ClipboardSync(preferences: firstDefaults, pasteboard: { pb })
            let client = ClipboardSync(preferences: secondDefaults, pasteboard: { remote })
            var timestamp: TimeInterval = 50
            host.clock = { timestamp }
            let pairing = ClipboardPairing(sync: host)
            let join = ClipboardPairing(sync: client)
            defer {
                pairing.cancel()
                join.cancel()
                host.stop()
                client.stop()
            }
            let port = try unusedLoopbackPort()
            try pairing.start(identity: first, port: .any, temporary: hostTemp, syncPort: port)
            XCTAssertTrue(until { (pairing.port?.rawValue ?? 0) > 0 })
            try join.start(
                identity: second, port: XCTUnwrap(pairing.port), joining: "127.0.0.1",
                temporary: joinTemp, syncPort: port)
            if hostTemp != joinTemp {
                XCTAssertTrue(until { !pairing.active && !join.active })
                XCTAssertFalse(join.error.isEmpty)
                XCTAssertFalse(pairing.error.isEmpty)
                XCTAssertEqual(host.state, .off)
                XCTAssertEqual(client.state, .off)
            } else {
                guard until({ !join.code.isEmpty && join.code == pairing.code }) else {
                    XCTFail("Matching temporary codes did not appear")
                    return
                }
                pairing.confirm()
                XCTAssertEqual(host.state, .off)
                join.confirm()
                guard until({ host.state == .syncing && client.state == .syncing }) else {
                    XCTFail(
                        "Temporary handshake failed. \(host.state) \(host.message) \(client.state) \(client.message)"
                    )
                    return
                }
                remote.clearContents()
                remote.setString("temporary copy", forType: .string)
                XCTAssertTrue(until { pb.string(forType: .string) == "temporary copy" })
                timestamp += 1800
                XCTAssertTrue(until { host.state == .off && client.state == .off })
            }
            XCTAssertFalse(host.paired || client.paired)
            XCTAssertFalse(suspended(firstDefaults).paired || suspended(secondDefaults).paired)
        }
    }

    func testLateTemporaryListenerAndCancel() throws {
        let hostID = try identity()
        let joinID = try identity()
        let pb = NSPasteboard.withUniqueName()
        let remote = NSPasteboard.withUniqueName()
        defer {
            pb.releaseGlobally()
            remote.releaseGlobally()
        }
        let host = ClipboardSync(board: pb)
        let client = ClipboardSync(board: remote)
        defer {
            host.stop()
            client.stop()
        }
        let port = try unusedLoopbackPort()
        client.startTemporary(identity: joinID, pin: hostID.fingerprint, joining: "127.0.0.1", port: port)
        RunLoop.main.run(until: Date().addingTimeInterval(0.8))
        XCTAssertEqual(client.state, .waiting)
        host.startTemporary(identity: hostID, pin: joinID.fingerprint, joining: nil, port: port)
        XCTAssertTrue(
            until { client.state == .syncing && host.state == .syncing },
            "\(host.state) \(host.message) \(client.state) \(client.message)")
        client.suspend()
        XCTAssertTrue(until { host.state == .off })
        client.wake()
        XCTAssertEqual(client.state, .off)
    }
}
