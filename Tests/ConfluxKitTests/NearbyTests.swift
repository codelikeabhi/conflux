import Darwin
import XCTest

@testable import ConfluxKit

final class NearbyTests: XCTestCase {
    func testBoundedNearbyHints() {
        let networks = [
            NearbySubnet(address: inet_addr("192.168.86.2"), mask: inet_addr("255.255.255.0"))
        ]
        func accepts(_ input: String, _ ip: String = "192.168.86.7") -> Bool {
            NearbySubnet.accepts(Array(input.utf8)[...], kind: .pair, from: inet_addr(ip), on: networks)
        }
        for ip in ["192.168.86.0", "192.168.86.2", "192.168.86.255", "192.168.87.3", "224.0.0.1", "8.8.8.8"] {
            XCTAssertFalse(NearbySubnet.isNeighbor(inet_addr(ip), on: networks))
        }
        XCTAssertTrue(NearbySubnet.isNeighbor(inet_addr("192.168.86.7"), on: networks))
        XCTAssertNil(NearbyKind.pair.query)
        XCTAssertNil(NearbyKind.temporary.query)
        XCTAssertEqual(NearbyKind.offer.query, Array("CONFLUX/1 FIND offer".utf8))
        XCTAssertEqual(NearbyKind.transfer.query, Array("CONFLUX/1 FIND transfer".utf8))
        XCTAssertFalse(NearbySubnet.accepts(NearbyKind.offer.packet[...], kind: .transfer,
            from: inet_addr("192.168.86.7"), on: networks))
        XCTAssertEqual(networks[0].broadcast, inet_addr("192.168.86.255"))
        XCTAssertNil(
            NearbySubnet(address: inet_addr("10.0.0.10"), mask: inet_addr("255.0.0.0")).broadcast)
        XCTAssertTrue(accepts("CONFLUX/1 pair"))
        XCTAssertFalse(accepts("CONFLUX/1 temporary"))
        XCTAssertFalse(accepts("CONFLUX/1 pair 127.0.0.1"))
        XCTAssertFalse(accepts("CONFLUX/1 pair", "192.168.86.2"))
        XCTAssertFalse(accepts("CONFLUX/1 pair", "192.168.87.3"))
        XCTAssertFalse(accepts("CONFLUX/1 pair", "203.0.113.2"))
        XCTAssertTrue(NearbySubnet.isPrivate(inet_addr("172.31.2.7")))
        XCTAssertFalse(NearbySubnet.isPrivate(inet_addr("172.32.2.7")))
    }
}
