import XCTest
@testable import ConfluxKit

final class PointerReceiverTests: XCTestCase {
    private func negotiate() throws -> PointerDecoder {
        var host = DeskflowProtocol(), peer = PointerDecoder()
        var queue = [DeskflowProtocol.hello]
        var ready = false
        while !queue.isEmpty {
            let packet = queue.removeFirst()
            switch try peer.decode(Array(packet.dropFirst(4)), connected: false) {
            case .send(let response):
                if !response.isEmpty { queue += try host.receive(Array(response.dropFirst(4))) }
            case .ready: ready = true
            default: XCTFail("Unexpected event before entering")
            }
        }
        XCTAssertTrue(host.pointerReceiver && host.ready && ready)
        return peer
    }

    func testPairedPointerOnly() throws {
        var peer = try negotiate()
        let enter = Array(Wire.packet("CINN", Array(repeating: 0, count: 10)).dropFirst(4))
        let move = Array("DMRM".utf8) + Wire.word(-123) + Wire.word(42)
        XCTAssertThrowsError(try peer.decode(move, connected: true))
        XCTAssertThrowsError(try peer.decode(enter, connected: false))
        XCTAssertEqual(try peer.decode(enter, connected: true), .active)
        XCTAssertThrowsError(try peer.decode(enter, connected: true))
        XCTAssertEqual(try peer.decode(move, connected: true), .move(-123,42))
        for name in ["DKDN","DKUP","TEXT","CCLP","DMMV"] {
            XCTAssertThrowsError(try peer.decode(Array(name.utf8), connected: true))
        }
        XCTAssertEqual(try peer.decode(Array("DMDN".utf8) + [1], connected: true), .button(1,true))
        XCTAssertEqual(peer.held, [1])
        XCTAssertThrowsError(try peer.decode(Array("DMDN".utf8) + [1], connected: true))
        XCTAssertThrowsError(try peer.decode(Array("DMUP".utf8) + [0], connected: true))
        XCTAssertEqual(try peer.decode(Array("DMUP".utf8) + [1], connected: true), .button(1,false))
        XCTAssertTrue(peer.held.isEmpty)
        XCTAssertEqual(try peer.decode(Array("COUT".utf8), connected: false), .end)
    }

    func testInvalidHandshake() {
        var peer = PointerDecoder()
        for bytes in [[], [1,2,3], Array("CALV".utf8), Array(repeating: 1, count: 65)] {
            XCTAssertThrowsError(try peer.decode(bytes, connected: true))
        }
    }
}
