import AppKit
import Network
import XCTest

@testable import ConfluxKit

final class TransferTests: XCTestCase {
    private func until(_ condition: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(5)
        while !condition(), Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.025)) }
        return condition()
    }

    private func folder() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func pasteboard() -> NSPasteboard {
        let pb = NSPasteboard.withUniqueName()
        addTeardownBlock { pb.releaseGlobally() }
        return pb
    }

    func testOfferValidation() throws {
        for ip in ["127.0.0.1", "::1", "192.168.0.42", "10.5.0.3", "172.16.3.17", "fc00::1"] {
            XCTAssertTrue(TransferSession.local(.hostPort(host: NWEndpoint.Host(ip), port: 24803)), ip)
        }
        for ip in ["203.0.113.2", "172.32.0.1", "2001:db8::1", "host.invalid"] {
            XCTAssertFalse(TransferSession.local(.hostPort(host: NWEndpoint.Host(ip), port: 24803)), ip)
        }
        for name in [
            ".", "..", ".profile", "../report", "a/b", "c:foo", "a\\b", "Wrap\nx", "COM1.txt", "Lpt9", "NUL",
            "AUX.", "x\u{202E}live", "tail ", " x", String(repeating: "a", count: 129),
        ] {
            XCTAssertFalse(TransferOffer(name: name, size: 1).valid, name)
        }
        for o in [
            TransferOffer(name: "résumé 1.txt", size: TransferOffer.maxFile), .init(name: "", size: 65536),
            .init(name: "empty", size: 0),
        ] {
            XCTAssertTrue(o.valid)
            XCTAssertEqual(o, TransferOffer.decode(o.header.prefix(10), name: o.header.dropFirst(10)))
            XCTAssertNil(TransferOffer.decode(o.header.prefix(9), name: o.header.dropFirst(10)))
        }
        XCTAssertFalse(TransferOffer(name: "", size: 0).valid)
        XCTAssertFalse(TransferOffer(name: "", size: 65537).valid)
        XCTAssertFalse(TransferOffer(name: "file", size: TransferOffer.maxFile + 1).valid)
        XCTAssertNil(TransferOffer.decode(Data("FILE".utf8) + Data([0, 0, 0, 1, 0, 0]), name: Data()))
        XCTAssertNil(TransferOffer.decode(Data("TEXT".utf8) + Data([0, 0, 0, 1, 0, 1]), name: Data([65])))
    }

    func testDestinationNeverOverwrites() throws {
        let dir = try folder()
        let offer = TransferOffer(name: "copy 1.txt", size: 2)
        let file = dir.appendingPathComponent(offer.name)
        var partial: TransferDestination? = try TransferDestination(folder: dir, item: offer)
        try partial?.write(Data([1]))
        XCTAssertThrowsError(try partial?.commit())
        partial = nil
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: dir.path).isEmpty)
        let complete = try TransferDestination(folder: dir, item: offer)
        try complete.write(Data([0, 1]))
        try Data([8]).write(to: file)
        XCTAssertThrowsError(try complete.commit())
        XCTAssertEqual(try Data(contentsOf: file), Data([8]))
        XCTAssertThrowsError(try TransferDestination(folder: dir, item: offer))
        let sym = dir.appendingPathComponent("alias")
        try FileManager.default.createSymbolicLink(at: sym, withDestinationURL: file)
        XCTAssertThrowsError(try TransferDestination(folder: dir, item: .init(name: "alias", size: 3)))
    }

    func testApprovalCancelAndPrivacy() throws {
        let local = pasteboard()
        let remote = pasteboard()
        local.setString("not for sharing", forType: .string)
        local.setString("yes", forType: .init("org.nspasteboard.ConcealedType"))
        let sender = TransferSession(pasteboard: { local })
        let receiver = TransferSession(pasteboard: { remote })
        defer {
            sender.cancel()
            receiver.cancel()
        }
        sender.sendClipboard(to: "127.0.0.1")
        XCTAssertEqual(sender.stage, .failed)
        sender.cancel()
        for approve in [false, true] {
            local.clearContents()
            local.setString("approved sample", forType: .string)
            remote.clearContents()
            remote.setString("unchanged", forType: .string)
            receiver.testPort = .any
            receiver.receive(in: try folder())
            XCTAssertTrue(until { receiver.stage == .listening })
            sender.testPort = try XCTUnwrap(receiver.listeningPort)
            sender.sendClipboard(to: "127.0.0.1")
            guard until({ sender.stage == .compare && receiver.stage == .compare }) else {
                XCTFail(sender.message + receiver.message)
                return
            }
            XCTAssertEqual(sender.code, receiver.code)
            XCTAssertEqual(receiver.size, 0)
            local.clearContents()
            local.setString("later copy", forType: .string)
            sender.confirm()
            XCTAssertTrue(until { receiver.stage == .approve })
            XCTAssertEqual(remote.string(forType: .string), "unchanged")
            XCTAssertEqual(receiver.size, 15)
            if approve {
                receiver.confirm()
                guard until({ sender.stage == .finished && receiver.stage == .finished }) else {
                    XCTFail(sender.message + receiver.message)
                    return
                }
                XCTAssertEqual(remote.string(forType: .string), "approved sample")
            } else {
                receiver.cancel()
                XCTAssertTrue(until { sender.stage == .failed })
                XCTAssertEqual(remote.string(forType: .string), "unchanged")
            }
            sender.cancel()
            receiver.cancel()
        }
    }

    func testResumeWhileApprovingCancelsSingleCopy() throws {
        let board = pasteboard()
        board.setString("must remain private", forType: .string)
        let remote = pasteboard()
        let sender = TransferSession(pasteboard: { board })
        let receiver = TransferSession(pasteboard: { remote })
        defer { sender.cancel(); receiver.cancel() }
        receiver.testPort = .any
        receiver.receive(in: try folder())
        XCTAssertTrue(until { receiver.stage == .listening })
        sender.testPort = try XCTUnwrap(receiver.listeningPort)
        sender.sendClipboard(to: "127.0.0.1")
        XCTAssertTrue(until { sender.stage == .compare && receiver.stage == .compare })
        sender.allowClipboard = { false }
        sender.confirm()
        XCTAssertEqual(sender.stage, .failed)
        XCTAssertTrue(until { receiver.stage == .failed })
        XCTAssertNil(remote.string(forType: .string))
    }

    func testGoTransferBothDirections() throws {
        guard let program = ProcessInfo.processInfo.environment["CONFLUX_TEST_GO"] else {
            throw XCTSkip("Set CONFLUX_TEST_GO to a Go test binary built from Switch.")
        }
        for role in ["send-file", "receive-file", "send-text", "receive-text"] {
            for reverse in [false, true] {
                try checkTransfer(program: program, role: role, reverse: reverse)
            }
        }
    }

    private func checkTransfer(program: String, role: String, reverse: Bool) throws {
        let macReceives = role.hasPrefix("send")
        let macHosts = macReceives != reverse
        let file = role.hasSuffix("file")
        let dir = try folder()
        let url = dir.appendingPathComponent("Fixture 1.dat")
        let bytes = Data(repeating: 0xEF, count: 262177)
        let board = pasteboard()
        board.setString(macReceives ? "existing" : "Sync once • x", forType: .string)
        let session = TransferSession(pasteboard: { board })
        defer { session.cancel() }
        let child = Process()
        let input = Pipe()
        let output = Pipe()
        child.executableURL = URL(fileURLWithPath: program)
        child.arguments = ["-test.run", "^TestSwiftTransfer$", "-test.timeout=14s"]
        var env = ["CONFLUX_TEST_TRANSFER": role, "CONFLUX_TEST_REVERSE": reverse ? "1" : "0"]
        func start(_ host: String?) throws {
            if macReceives {
                session.receive(in: dir, from: host)
            } else if file {
                try bytes.write(to: url)
                session.sendFile(url, to: host)
            } else {
                session.sendClipboard(to: host)
            }
        }
        if macHosts {
            session.testPort = .any
            try start(nil)
            XCTAssertTrue(until { session.stage == .listening })
            env["CONFLUX_TEST_PORT"] = String(try XCTUnwrap(session.listeningPort).rawValue)
        }
        child.environment = env
        child.standardInput = input
        child.standardOutput = output
        try child.run()
        defer { if child.isRunning { child.terminate() } }
        func line() -> String {
            var raw = Data()
            while raw.count <= 200 {
                let byte = output.fileHandleForReading.readData(ofLength: 1)
                if byte.isEmpty || byte.first == 10 { break }
                raw.append(byte)
            }
            return String(decoding: raw, as: UTF8.self)
        }
        if !macHosts {
            let address = line()
            session.testPort = try XCTUnwrap(NWEndpoint.Port(address), address)
            try start("127.0.0.1")
        }
        guard until({ session.stage == .compare }) else {
            XCTFail("Failed to compare \(role) \(session.message)")
            return
        }
        let code = line()
        XCTAssertEqual(code, session.code)
        input.fileHandleForWriting.write(Data((session.code + "\n").utf8))
        if macReceives {
            guard until({ session.stage == .approve }) else {
                XCTFail("Offer failed \(session.message)")
                return
            }
            XCTAssertEqual(board.string(forType: .string), "existing")
            XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        }
        session.confirm()
        guard until({ session.stage == .finished && !child.isRunning }) else {
            XCTFail("Delivery failed \(role) \(session.message)")
            return
        }
        XCTAssertEqual(child.terminationStatus, 0, line())
        if macReceives && file {
            XCTAssertEqual(try Data(contentsOf: url), bytes)
            XCTAssertGreaterThan(getxattr(url.path, "com.apple.quarantine", nil, 0, 0, 0), 0)
        } else if macReceives {
            XCTAssertEqual(board.string(forType: .string), "Sync once • x")
        }
    }
}
