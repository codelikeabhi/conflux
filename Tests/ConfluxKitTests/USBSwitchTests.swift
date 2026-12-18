import XCTest

@testable import ConfluxKit

final class USBSwitchTests: XCTestCase {
    let hub = USBDevice(vendor: 1, product: 2, location: 3, name: "Hub")
    let receiver = USBDevice(vendor: 1, product: 2, location: 4, name: "Receiver")
    let dock = USBDevice(vendor: 3, product: 4, location: 5, name: "Dock")
    var group: [USBDevice] { [hub, receiver] }
    var attached: [USBDevice] { group + [dock] }

    func testRegistryMetadataOnly() throws {
        guard let snapshot = USBDevice.available() else {
            throw XCTSkip("No reliable USB inventory on this host")
        }
        XCTAssertEqual(Set(snapshot.map(\.id)).count, snapshot.count)
        for device in snapshot {
            XCTAssertFalse(device.name.isEmpty)
            XCTAssertEqual(device.port.count, 8)
        }
    }

    func testStableModelAndPortIdentityWithoutSerial() throws {
        let data = try JSONEncoder().encode(group)
        XCTAssertEqual(try JSONDecoder().decode([USBDevice].self, from: data), group)
        XCTAssertNotEqual(hub.id, receiver.id)
        XCTAssertNotEqual(hub.id, USBDevice(vendor: 1, product: 3, location: 3, name: "Hub").id)
        XCTAssertEqual(USBDevice(vendor: 1, product: 2, location: 3, name: "  ").name, "USB 0001:0002")
        XCTAssertEqual(hub.port, "00000003")
    }

    func testLearnOnlyStableGroupAllowStaggeredEnumeration() {
        var learn = USBLearning(devices: attached, at: 0)
        XCTAssertNil(learn.sample([dock, hub], at: 1))
        XCTAssertNil(learn.sample([dock], at: 2))
        XCTAssertNil(learn.sample([dock], at: 4))
        XCTAssertFalse(learn.waitingForReturn)
        XCTAssertNil(learn.sample([dock], at: 5))
        XCTAssertTrue(learn.waitingForReturn)
        XCTAssertNil(learn.sample([dock, hub], at: 8))
        XCTAssertNil(learn.sample(attached, at: 9))
        XCTAssertNil(learn.sample([hub, dock], at: 10))
        XCTAssertNil(learn.sample(attached, at: 11))
        XCTAssertNil(learn.sample(attached, at: 12))
        XCTAssertEqual(learn.sample(attached.reversed(), at: 13), group)
    }

    func testLearnRejectsFailuresChangesTimeoutAndShortResets() {
        var learn = USBLearning(devices: group, at: 0)
        XCTAssertNil(learn.sample([], at: 1))
        XCTAssertNil(learn.sample(group, at: 2))
        XCTAssertNil(learn.sample(group, at: 5))
        XCTAssertFalse(learn.waitingForReturn)
        XCTAssertEqual(learn.sample(group, at: 60), [])
        learn = USBLearning(devices: group, at: 0)
        XCTAssertEqual(learn.sample(nil, at: 1), [])
        learn = USBLearning(devices: group, at: 0)
        XCTAssertEqual(learn.sample(attached, at: 1), [])
        learn = USBLearning(devices: group, at: 0)
        XCTAssertNil(learn.sample([hub], at: 1))
        XCTAssertNil(learn.sample([hub], at: 4))
        XCTAssertEqual(learn.sample([], at: 5), [])
    }

    func testOneRoundTripWithAndWithoutArrivalOnly() {
        for arrivalOnly in [true, false] {
            var follow = USBFollow()
            func sample(_ devices: [USBDevice], _ now: TimeInterval) -> InputSourceManager? {
                follow.update(group: group, devices: devices, at: now, arrivalOnly: arrivalOnly)
            }
            XCTAssertNil(sample(attached, 0))
            XCTAssertNil(sample(attached, 3))
            XCTAssertEqual(follow.state, .ready)
            XCTAssertNil(sample([dock, hub], 4))
            XCTAssertTrue(follow.partial)
            XCTAssertNil(sample([dock], 5))
            XCTAssertNil(sample([dock], 7.99))
            XCTAssertEqual(sample([dock], 8), arrivalOnly ? nil : .hdmi1)
            XCTAssertNil(sample([dock], 9))
            XCTAssertEqual(follow.state, .away)
            XCTAssertNil(sample([dock, hub], 10))
            XCTAssertNil(sample(attached, 11))
            XCTAssertEqual(sample(attached, 14), .usbC)
            XCTAssertNil(sample(attached, 15))
            XCTAssertEqual(follow.state, .ready)
        }
    }

    func testNoActionOnStartupBounceOrAfterWakeAndFailedScan() {
        for sequence: [([USBDevice]?, Double)] in [
            [([dock], 0), ([dock], 3)],
            [(attached, 0), (attached, 3), ([dock], 4), (attached, 6)],
            [(attached, 0), (attached, 3), ([dock], 4), (nil, 5), ([dock], 8)],
            [(attached, 0), (attached, 3), ([dock], 4), ([dock], 10)],
            [(attached, 0), (attached, 3), ([], 4), ([], 8)],
            [
                (attached, 0), (attached, 3), ([hub, dock], 4), ([hub, dock], 8),
                ([hub, dock], 10), ([dock], 11), ([dock], 14),
            ],
        ] {
            var follow = USBFollow()
            for (devices, time) in sequence {
                XCTAssertNil(follow.update(group: group, devices: devices, at: time))
            }
            let last = sequence.last!.1
            XCTAssertNil(follow.update(group: group, devices: attached, at: last + 1))
            XCTAssertNil(follow.update(group: group, devices: attached, at: last + 4))
            XCTAssertEqual(follow.state, .ready)
        }
    }

    func testSlowPartialUnplugAndReplacementDoNotCountAsSwitches() {
        let replacement = USBDevice(vendor: 9, product: 10, location: 3, name: "Replacement")
        for changed in [[dock], [dock, replacement]] {
            var follow = USBFollow()
            for (devices, time) in [(attached, 0.0), (attached, 3), ([dock, hub], 4),
                                    ([dock, hub], 8), (changed, 10), (changed, 14)] {
                XCTAssertNil(follow.update(group: group, devices: devices, at: time))
            }
            XCTAssertEqual(follow.state, .waiting)
        }
    }

    func testBusyMonitorRequiresFreshConfirmation() {
        for result: [USBDevice]? in [[dock], attached, [hub, dock], [], nil] {
            var follow = USBFollow()
            for (devices, time) in [(attached, 0.0), (attached, 3), ([dock], 4), ([dock], 7)] {
                XCTAssertNil(follow.update(group: group, devices: devices, at: time, monitorBusy: true))
            }
            XCTAssertTrue(follow.waitingForMonitor)
            let command = follow.update(group: group, devices: result, at: 8)
            XCTAssertEqual(command, result == [dock] ? .hdmi1 : nil)
            XCTAssertFalse(follow.waitingForMonitor)
            XCTAssertNil(follow.update(group: group, devices: result, at: 9))
        }
    }
}
