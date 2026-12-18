import Network
import XCTest

@testable import ConfluxKit

final class SharingTests: XCTestCase {
    let hello = Array(DeskflowProtocol.hello.dropFirst(4)) + Wire.long(2) + Array("PC".utf8)
    let info = Array("DINF".utf8) + [0, 0, 0, 0, 13, 112, 5, 160, 0, 0, 0, 0, 0, 0] as [UInt8]

    func testHandshakeAndControlPackets() throws {
        var peer = DeskflowProtocol()
        XCTAssertEqual(Array(DeskflowProtocol.hello), [0, 0, 0, 11] + Array("Synergy".utf8) + [0, 1, 0, 6])
        XCTAssertEqual(try peer.receive(hello), [Wire.packet("QINF")])
        let config = try peer.receive(info)
        XCTAssertEqual(
            config,
            [
                Wire.packet("CIAK"), Wire.packet("CROP"),
                Wire.packet("DSOP", [0, 0, 0, 2, 67, 76, 80, 83, 0, 0, 0, 0]),
            ])
        XCTAssertEqual(peer.enter(), Wire.packet("CINN", [6, 184, 2, 208, 0, 0, 0, 1, 0, 0]))
        XCTAssertEqual(peer.move(dx: 5000, dy: -5000), Wire.packet("DMMV", [13, 111, 0, 0]))
        XCTAssertEqual(
            peer.key(code: 0, symbol: 65, mask: 1, down: true), Wire.packet("DKDN", [0, 65, 0, 1, 0, 1]))
        XCTAssertEqual(
            peer.key(code: 0, symbol: 65, mask: 1, down: true),
            Wire.packet("DKRP", [0, 65, 0, 1, 0, 1, 0, 1]))
        XCTAssertEqual(peer.button(3, down: true), Wire.packet("DMDN", [3]))
        XCTAssertEqual(
            peer.leave(),
            [Wire.packet("DKUP", [0, 65, 0, 0, 0, 1]), Wire.packet("DMUP", [3]), Wire.packet("COUT")])
        XCTAssertNil(peer.key(code: 0, symbol: 65, mask: 1, down: false))
        XCTAssertEqual(try peer.receive(info), [Wire.packet("CIAK")])
    }

    func testRejectInvalidMessages() throws {
        var peer = DeskflowProtocol()
        XCTAssertThrowsError(try peer.receive(info))
        XCTAssertThrowsError(try peer.receive(hello + [0]))
        _ = try peer.receive(hello)
        XCTAssertThrowsError(try peer.receive(Array(info.dropLast())))
        XCTAssertThrowsError(try peer.receive(Array("DINF".utf8) + Array(repeating: 0, count: 14)))
        XCTAssertThrowsError(try peer.receive(Array("DKDN".utf8)))
        XCTAssertFalse(peer.ready)
        XCTAssertNil(SharingIdentity.normalize("1234"))
        XCTAssertNil(SharingIdentity.normalize(String(repeating: "X", count: 64)))
        XCTAssertEqual(
            SharingIdentity.normalize(String(repeating: "ef:", count: 32)), String(repeating: "EF", count: 32)
        )
    }

    func testLoopbackTLS() throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: tmp) }
        let mac = try SharingIdentity.load(in: tmp.appendingPathComponent("mac"))
        let linux = try SharingIdentity.load(in: tmp.appendingPathComponent("linux"))
        XCTAssertEqual(
            mac.fingerprint, try SharingIdentity.load(in: tmp.appendingPathComponent("mac")).fingerprint)
        let other = try SharingIdentity.load(in: tmp.appendingPathComponent("other"))
        let server = SharingServer()
        let params = try server.parameters(mac, pin: linux.fingerprint)
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: params)
        let listening = expectation(description: "listening on loopback")
        server.onChange = { if $0 == .waiting { listening.fulfill() } }
        try server.listen(listener)
        defer {
            server.onChange = nil
            server.stop()
        }
        wait(for: [listening], timeout: 4)
        server.onChange = nil
        let port = try XCTUnwrap(listener.port)
        for identity in [nil, other, linux] {
            let tls = NWProtocolTLS.Options()
            if let identity {
                sec_protocol_options_set_local_identity(
                    tls.securityProtocolOptions, try XCTUnwrap(sec_identity_create(identity.identity)))
            }
            sec_protocol_options_set_verify_block(
                tls.securityProtocolOptions,
                { _, trust, complete in
                    let chain =
                        SecTrustCopyCertificateChain(sec_trust_copy_ref(trust).takeRetainedValue())
                        as? [SecCertificate]
                    complete(chain?.first.map(SharingIdentity.digest) == mac.fingerprint)
                }, .main)
            let client = NWConnection(host: "127.0.0.1", port: port, using: NWParameters(tls: tls))
            defer { client.cancel() }
            let result = expectation(description: "TLS peer decision")
            let allowed = identity?.fingerprint == linux.fingerprint
            client.start(queue: .main)
            client.receive(minimumIncompleteLength: 15, maximumLength: 15) { data, _, _, _ in
                XCTAssertEqual(data, allowed ? DeskflowProtocol.hello : nil)
                result.fulfill()
            }
            wait(for: [result], timeout: 5)
            XCTAssertFalse(server.sending)
            if allowed {
                let connected = expectation(description: "protocol ready")
                server.onChange = { if $0 == .connected { connected.fulfill() } }
                client.send(
                    content: Data(Wire.long(hello.count) + hello + Wire.long(info.count) + info),
                    completion: .idempotent)
                wait(for: [connected], timeout: 4)
                XCTAssertFalse(server.sending)
                // Attempts before Enter and after Leave must produce no bytes.
                server.mouseButton(2, down: true)
                server.enter()
                XCTAssertTrue(server.sending)
                server.move(dx: 1, dy: -1)
                server.key(code: 0, symbol: 97, mask: 0, down: true)
                server.mouseButton(1, down: true)
                server.leave()
                XCTAssertFalse(server.sending)
                server.mouseButton(2, down: true)
                server.enter()
                let packets: [Data] = [
                    Wire.packet("QINF"), Wire.packet("CIAK"), Wire.packet("CROP"),
                    Wire.packet("DSOP", [0, 0, 0, 2, 67, 76, 80, 83, 0, 0, 0, 0]),
                    Wire.packet("CINN", [6, 184, 2, 208, 0, 0, 0, 1, 0, 0]),
                    Wire.packet("DMMV", [6, 185, 2, 207]),
                    Wire.packet("DKDN", [0, 97, 0, 0, 0, 1]), Wire.packet("DMDN", [1]),
                    Wire.packet("DKUP", [0, 97, 0, 0, 0, 1]), Wire.packet("DMUP", [1]), Wire.packet("COUT"),
                    Wire.packet("CINN", [6, 185, 2, 207, 0, 0, 0, 2, 0, 0]),
                ]
                let expected = packets.reduce(Data(), +)
                let received = expectation(description: "synthetic input within session only")
                client.receive(minimumIncompleteLength: expected.count, maximumLength: expected.count) {
                    data, _, _, _ in
                    XCTAssertEqual(data, expected)
                    received.fulfill()
                }
                wait(for: [received], timeout: 4)
                let disconnected = expectation(description: "drop input when receiver disconnects")
                server.onChange = { if $0 == .waiting { disconnected.fulfill() } }
                client.cancel()
                wait(for: [disconnected], timeout: 4)
                XCTAssertFalse(server.sending)
            }
        }
    }
}
