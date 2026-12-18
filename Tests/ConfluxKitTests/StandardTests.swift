import XCTest

@testable import ConfluxKit

final class StandardTests: XCTestCase {
    func testPortNamesKeepUnknownInputsDistinct() {
        XCTAssertEqual(StandardInput.label(0x0f), "DisplayPort 1")
        XCTAssertEqual(StandardInput.label(0x11), "HDMI 1")
        XCTAssertEqual(StandardInput.label(0x1b), "Input 0x1B")
    }

    func testMCCSRequiresRealSelectorList() throws {
        let caps = "(prot(monitor)model(Monitor 60(FF))vcp(10 12 60(0f 11 12) D6(01 04)))"
        XCTAssertEqual(try StandardInput.selectors(caps), [15, 17, 18])
        for invalid in [
            "(vcp(10 12 60))", "(vcp(60(0f)))", "(vcp(60(11 11)))", "(vcp(60(00 12)))",
            "(vcp(60(11 1z)))", "(vcp(60(11 12)60(13 14)))", "(vcp(01(60(11 12))))",
            "(other(60(11 12)))", "(vcp(60(11 12))",
        ] {
            XCTAssertThrowsError(try StandardInput.selectors(invalid))
        }
    }
    func testProfileRequiresAnotherDiscoveredInput() throws {
        let screen = StandardInput(id: Data([1]), ports: [15, 17], current: 15)
        XCTAssertThrowsError(try screen.profile(other: 15, arrivalOnly: false))
        XCTAssertThrowsError(try screen.profile(other: 18, arrivalOnly: false))
        let saved = try screen.profile(other: 17, arrivalOnly: true)
        XCTAssertEqual(
            try JSONDecoder().decode(StandardProfile.self, from: JSONEncoder().encode(saved)), saved)
        XCTAssertThrowsError(try saved.select(local: false))
    }
    func testArbitraryDeviceIdentity() {
        let keyboard = Peripheral(id: "a", name: "Same", keyboard: true)
        let mouse = Peripheral(id: "b", name: "Same", keyboard: false)
        let spare = Peripheral(id: "c", name: "Same", keyboard: true)
        XCTAssertNil(BluetoothPair.match([keyboard, keyboard], keyboard: keyboard, mouse: mouse))
        XCTAssertNil(BluetoothPair.match([keyboard, mouse], keyboard: mouse, mouse: keyboard))
        XCTAssertEqual(
            BluetoothPair.match([spare, mouse], keyboard: keyboard, mouse: mouse),
            BluetoothPair(keyboard: false, mouse: true))
    }
    func testArrivalOnlyNeverChoosesDestinationOnDeparture() {
        var follow = BluetoothFollow()
        let both = BluetoothPair(keyboard: true, mouse: true)
        let away = BluetoothPair(keyboard: false, mouse: false)
        let one = BluetoothPair(keyboard: true, mouse: false)
        for (index, state) in [both, both, one, away, away, one, both, one, both, both].enumerated() {
            XCTAssertNil(follow.update(state, at: Double(index), arrivalOnly: true))
        }
        XCTAssertEqual(follow.update(both, at: 10, arrivalOnly: true), .usbC)
        XCTAssertNil(follow.update(both, at: 11, arrivalOnly: true))
    }
}
