import XCTest

@testable import ConfluxKit

final class BluetoothTests: XCTestCase {
    let both = BluetoothPair(keyboard: true, mouse: true)
    let keyboard = BluetoothPair(keyboard: true, mouse: false)
    let mouse = BluetoothPair(keyboard: false, mouse: true)
    let away = BluetoothPair(keyboard: false, mouse: false)

    func testReadinessExpiresAndRearmsAfterMissedSwitch() {
        var follow = BluetoothFollow()
        XCTAssertFalse(follow.ready)
        XCTAssertNil(follow.update(both, at: 0))
        XCTAssertTrue(follow.ready)
        XCTAssertNil(follow.update(mouse, at: 2))
        XCTAssertTrue(follow.waitingForSecond)
        XCTAssertNil(follow.update(mouse, at: 23))
        XCTAssertFalse(follow.waitingForSecond)
        XCTAssertNil(follow.update(away, at: 24))
        XCTAssertFalse(follow.ready)
        XCTAssertNil(follow.update(both, at: 26))
        XCTAssertTrue(follow.ready)
    }

    func testDepartureAndReturnInEitherOrder() {
        for one in [keyboard, mouse] {
            var follow = BluetoothFollow()
            XCTAssertNil(follow.update(both, at: 1))
            XCTAssertNil(follow.update(one, at: 2))
            XCTAssertNil(follow.update(away, at: 5))
            XCTAssertTrue(follow.awaitingConfirmation)
            XCTAssertNil(follow.update(away, at: 6.9))
            XCTAssertEqual(follow.update(away, at: 7), .hdmi1)
            XCTAssertNil(follow.update(away, at: 8))
            XCTAssertNil(follow.update(one, at: 9))
            XCTAssertEqual(follow.update(both, at: 10), .usbC)
            XCTAssertNil(follow.update(both, at: 11))
        }
    }

    func testIgnoreStartupResetStaggeredSleepAndBounces() {
        let scenarios: [[(BluetoothPair?, Double)]] = [
            [(away, 0)], [(both, 0), (away, 1)], [(both, 0), (keyboard, 1), (away, 1.1)],
            [(both, 0), (mouse, 1), (away, 22)], [(both, 0), (mouse, 1), (away, 3), (mouse, 4)],
            [(both, 0), (mouse, 1), (away, 3), (nil, 4)], [(both, 0), (mouse, 1), (keyboard, 3)],
        ]
        for samples in scenarios {
            var follow = BluetoothFollow()
            for (devices, time) in samples + [(away, 30), (away, 35), (both, 40)] {
                XCTAssertNil(follow.update(devices, at: time))
            }
        }
    }
}
