import Network
import XCTest
@testable import ConfluxKit

final class LinkedTests: XCTestCase {
    let home = BluetoothPair(keyboard: true, mouse: true)
    let mouse = BluetoothPair(keyboard: false, mouse: true)

    func testNoImplicitLinkOrLateSwitch() {
        var link = LinkedPointer()
        for (local, remote) in [(mouse, false), (home, true), (home, nil)] {
            link.arm(local, remote: remote)
            XCTAssertFalse(link.armed)
        }
        link.arm(home, remote: false)
        XCTAssertNil(link.update(mouse, remote: false, at: 1, available: true))
        XCTAssertNil(link.update(mouse, remote: true, at: 18, available: true))
        XCTAssertFalse(link.armed)
        link.arm(home, remote: false)
        XCTAssertNil(link.update(mouse, remote: true, at: 19, available: true))
        XCTAssertNil(link.update(mouse, remote: true, at: 21, available: false))
        XCTAssertFalse(link.armed)
    }

    func testLinkedTripAndFailSafeReturn() {
        let lost = BluetoothPair(keyboard: false, mouse: false)
        for (local, remote) in [(home, true), (mouse, false), (mouse, nil), (lost, true)] {
            var link = LinkedPointer()
            link.arm(home, remote: false)
            XCTAssertNil(link.update(home, remote: true, at: 1, available: true))
            XCTAssertNil(link.update(mouse, remote: true, at: 2, available: true))
            XCTAssertNil(link.update(mouse, remote: true, at: 2.9, available: true))
            XCTAssertEqual(link.update(mouse, remote: true, at: 3, available: true), .hdmi1)
            XCTAssertNil(link.update(mouse, remote: true, at: 4, available: true))
            XCTAssertEqual(link.update(local, remote: remote, at: 5, available: false), .usbC)
            XCTAssertNil(link.update(mouse, remote: true, at: 7, available: true))
            XCTAssertFalse(link.armed)
        }
    }

    func testPointerNegotiationAndPrivacy() throws {
        let info = Array("DINF".utf8) + [0,0,0,0,7,128,4,56,0,0,0,0,0,0] as [UInt8]
        let update = Array("KBRD".utf8) + [1]
        for name in ["Deskflow", "ConfluxPointer/1"] {
            var peer = DeskflowProtocol()
            let hello = Array(DeskflowProtocol.hello.dropFirst(4)) + Wire.long(name.utf8.count) + Array(name.utf8)
            _ = try peer.receive(hello)
            XCTAssertThrowsError(try peer.receive(update))
            _ = try peer.receive(info)
            XCTAssertThrowsError(try peer.receive(update + [1]))
            XCTAssertThrowsError(try peer.receive(Array("KBRD".utf8) + [2]))
            if name == "Deskflow" {
                XCTAssertThrowsError(try peer.receive(update))
            } else {
                _ = try peer.receive(update)
                XCTAssertEqual(peer.remoteKeyboard, true)
                XCTAssertNil(peer.key(code: 0, symbol: 65, mask: 0, down: true))
                XCTAssertEqual(peer.move(dx: -2, dy: 4), Wire.packet("DMRM", [255,254,0,4]))
            }
        }
    }

    func testShortcutDestinations() throws {
        var desk = StandardWorkspace()
        func request(_ target: WorkspacePreset, standard: Bool = true, ready: Bool = true) throws -> DisplayRequest {
            try DisplayRequest(target, standard: standard, desk: desk, ready: ready)
        }
        XCTAssertThrowsError(try request(.local))
        XCTAssertThrowsError(try request(.mixed, standard: false))
        XCTAssertThrowsError(try request(.other, standard: false, ready: false))
        XCTAssertEqual(try request(.other, standard: false), .dedicated(.hdmi1))
        XCTAssertEqual(try request(.local, standard: false), .dedicated(.usbC))
        func route(_ id: UInt8, arrival: Bool = false) throws -> StandardProfile {
            try StandardInput(id: Data([id]), ports: [15,17], current: 15, modelName: "Display")
                .profile(other: 17, arrivalOnly: arrival)
        }
        desk = try StandardWorkspace(profiles: [route(1, arrival: true)])
        XCTAssertThrowsError(try request(.other))
        XCTAssertEqual(try request(.local), .workspace(.local))
        desk = try StandardWorkspace(profiles: [route(1)])
        XCTAssertThrowsError(try request(.work))
        desk = try StandardWorkspace(profiles: [route(1), route(2)])
        for preset in WorkspacePreset.allCases { XCTAssertEqual(try request(preset), .workspace(preset)) }
    }

    func testGoReceiver() throws {
        guard let executable = ProcessInfo.processInfo.environment["CONFLUX_TEST_GO"] else {
            throw XCTSkip("Run with CONFLUX_TEST_GO pointing to the Go test executable.")
        }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let mac = try SharingIdentity.load(in: tmp)
        let child = Process(), input = Pipe(), output = Pipe()
        child.executableURL = URL(fileURLWithPath: executable)
        child.arguments = ["-test.run", "^TestSwiftSender$", "-test.timeout=15s"]
        child.environment = ["CONFLUX_TEST_MAC_PIN": mac.fingerprint]
        child.standardInput = input
        child.standardOutput = output
        try child.run()
        defer { if child.isRunning { child.terminate() } }
        let pin = String(decoding: output.fileHandleForReading.readData(ofLength: 64), as: UTF8.self)
        let server = SharingServer()
        let params = try server.parameters(mac, pin: pin)
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: params)
        let waiting = expectation(description: "listening")
        let active = expectation(description: "keyboard arrived")
        server.onChange = { if $0 == .waiting { waiting.fulfill() } }
        try server.listen(listener)
        defer { server.stop() }
        wait(for: [waiting], timeout: 3)
        server.onChange = nil
        server.onKeyboardChange = {
            if server.remoteKeyboard == true { active.fulfill() }
            else { server.enter(); XCTAssertFalse(server.sending) }
        }
        defer { server.onKeyboardChange = nil }
        let port = try XCTUnwrap(listener.port)
        input.fileHandleForWriting.write(Data((String(port.rawValue) + "\n").utf8))
        wait(for: [active], timeout: 6)
        server.enter()
        XCTAssertTrue(server.sending)
        server.move(dx: -25, dy: 16)
        server.key(code: 0, symbol: 65, mask: 0, down: true)
        server.mouseButton(1, down: true)
        server.scroll(dx: 0, dy: -120)
        server.leave()
        let drain = expectation(description: "drain")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { drain.fulfill() }
        wait(for: [drain], timeout: 1)
        server.stop()
        child.waitUntilExit()
        XCTAssertEqual(child.terminationStatus, 0,
            String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self))
    }
}
