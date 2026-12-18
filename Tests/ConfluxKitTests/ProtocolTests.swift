import XCTest

@testable import ConfluxKit

final class DiscoveryTests: XCTestCase {
    func testOnlyValidUSBCEdidWithSerialMatches() {
        func sample(_ product: UInt8, serial: UInt8) -> [UInt8] {
            var data: [UInt8] = [0, 255, 255, 255, 255, 255, 255, 0, 0x1e, 0x6d, product, 0x78, serial]
            data += Array(repeating: 0, count: 127 - data.count)
            data.append(0 &- data.reduce(0, &+))
            return data
        }
        var valid = sample(0x7e, serial: 1)
        XCTAssertTrue(MonitorDiscovery.matches(valid))
        valid[20] ^= 1
        XCTAssertFalse(MonitorDiscovery.matches(valid))
        XCTAssertFalse(MonitorDiscovery.matches(sample(0x7c, serial: 1)))
        XCTAssertFalse(MonitorDiscovery.matches(sample(0x7e, serial: 0)))
    }

    func testPairingRequiresOptInAndNeverReplacesExistingIdentity() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let first = Data(repeating: 1, count: 32)
        let second = Data(repeating: 2, count: 32)
        XCTAssertThrowsError(try MonitorDiscovery.verify(first, at: file, allowPairing: false))
        try MonitorDiscovery.verify(first, at: file, allowPairing: true)
        XCTAssertThrowsError(try MonitorDiscovery.verify(second, at: file, allowPairing: true))
        XCTAssertThrowsError(try MonitorDiscovery.verify(second, at: file, allowPairing: false))
        try MonitorDiscovery.verify(first, at: file, allowPairing: false)
    }
}

final class ProtocolTests: XCTestCase {
    func testRequestVectors() throws {
        XCTAssertEqual(Frame.encode([1, 0x10]), [0x82, 1, 0x10, 0xac])
        XCTAssertEqual(Frame.encode([0xf3, 0, 0]), [0x83, 0xf3, 0, 0, 0x4f])
        XCTAssertEqual(try VerifiedCommand.input(.hdmi1).frame(), [0x84, 3, 0xf4, 0, 0x90, 0xdd])
        XCTAssertEqual(try VerifiedCommand.input(.usbC).frame(), [0x84, 3, 0xf4, 0, 0xd1, 0x9c])
        XCTAssertEqual(try VerifiedCommand.mode(.pbp).frame(), [0x84, 3, 0xd7, 0, 5, 0x6a])
        XCTAssertEqual(try VerifiedCommand.brightness(52).frame(), [0x84, 3, 16, 0, 52, 0x9c])
    }

    func testLGReplyAndCorruption() throws {
        var bytes: [UInt8] = [0x6e, 0x88, 2, 0, 0x10, 0, 0, 100, 0, 51, 0xf3, 0x34]
        let expected = Reading(value: 51, maximum: 100)
        XCTAssertEqual(try Frame.value(bytes, code: 16), expected)
        bytes[1] = 0x51
        XCTAssertEqual(try Frame.value(bytes, code: 16), expected)
        XCTAssertThrowsError(try Frame.value(bytes, code: 18))
        bytes[9] = 52
        XCTAssertThrowsError(try Frame.value(bytes, code: 16))
        XCTAssertThrowsError(try Frame.value([0x6e, 0x80, 0xbe], code: 16))
        XCTAssertThrowsError(try Frame.value([], code: 16))
    }

    func testUnsupportedAndMultiByte() throws {
        var bytes: [UInt8] = [0x6e, 0x88, 2, 0, 0xdf, 1, 0, 255, 2, 1, 0x96]
        XCTAssertEqual(try Frame.value(bytes, code: 0xdf).value, 513)
        bytes[3] = 1
        bytes[10] ^= 1
        XCTAssertThrowsError(try Frame.value(bytes, code: 0xdf))
    }

    func testCapabilitiesOffsetAndLength() throws {
        var b: [UInt8] = [0x6e, 0x83, 0xe3, 1, 0x61, 0x3e]
        XCTAssertEqual(try Frame.fragment(b, offset: 353), [])
        XCTAssertThrowsError(try Frame.fragment(b, offset: 0))
        b.removeLast()
        XCTAssertThrowsError(try Frame.fragment(b, offset: 353))
        XCTAssertThrowsError(try Frame.fragment([], offset: 0))
    }

    func testEchoedLengthCannotTruncateCapabilities() throws {
        var bytes: [UInt8] = [0x6e, 0x51, 0xe3, 1, 0]
        bytes += Array(repeating: 0x41, count: 19)
        // The next data byte accidentally matches the checksum of a 19-byte fragment.
        bytes.append(bytes.reduce(0x50 ^ 0x51 ^ 0x96, ^))
        bytes += Array(repeating: 0x42, count: 12)
        bytes.append(bytes.reduce(0x50 ^ 0x51 ^ 0xa3, ^))
        XCTAssertEqual(try Frame.fragment(bytes, offset: 256).count, 32)
        bytes[37] ^= 1
        XCTAssertThrowsError(try Frame.fragment(bytes, offset: 256))
    }

    func testRestrictions() {
        XCTAssertThrowsError(try VerifiedCommand.mode(.pip).frame())
        XCTAssertThrowsError(try VerifiedCommand.brightness(-1).frame())
        XCTAssertThrowsError(try VerifiedCommand.contrast(101).frame())
        XCTAssertFalse(MonitorDiscovery.matches(Array(repeating: 0, count: 128)))
        XCTAssertFalse(MonitorDiscovery.matches([]))
        for args in [["set", "D6", "04"], ["pip"], ["hdmi-2"], ["brightness", "101"], ["usb-c", "extra"]] {
            XCTAssertNil(Action(args))
        }
        XCTAssertEqual(Action(["hdmi-1"]), .input(.hdmi1))
        XCTAssertEqual(Action(["contrast", "66"]), .contrast(66))
    }
}

private final class Fake: Channel {
    var values: [UInt8: Int] = [0xd7: 1, 0x10: 51, 0x60: 15, 0xf4: 6]
    var modeMaximum = 255
    var modeReadings: [Int] = []
    var writes = 0
    var ignore = false
    func read(_ code: UInt8) throws -> Reading {
        if code == 0xd7 && !modeReadings.isEmpty {
            return Reading(value: modeReadings.removeFirst(), maximum: modeMaximum)
        }
        guard let n = values[code] else { throw MonitorError("No reply") }
        return Reading(value: n, maximum: code == 0xd7 ? modeMaximum : 100)
    }
    func write(_ command: VerifiedCommand) throws {
        _ = try command.frame()
        writes += 1
        if !ignore { values[command.code] = command.value }
    }
}

final class SafetyTests: XCTestCase {
    private let bus = Fake()
    private var tx: Transaction { Transaction(connect: { self.bus }, wait: { _ in }) }

    func testNoBlindWrites() {
        XCTAssertThrowsError(try tx.perform(.contrast(10)))
        XCTAssertThrowsError(try tx.perform(.brightness(300)))
        bus.values[0xd7] = 99
        XCTAssertThrowsError(try tx.perform(.togglePBP))
        XCTAssertThrowsError(try tx.perform(.input(.hdmi1)))
        XCTAssertEqual(bus.writes, 0)
    }

    func testReadbackMismatchAndNoReplay() throws {
        bus.ignore = true
        _ = try tx.perform(.brightness(51))
        XCTAssertEqual(bus.writes, 0)
        XCTAssertThrowsError(try tx.perform(.brightness(52)))
        XCTAssertEqual(bus.writes, 1)
    }

    func testToggleAndPIPExit() throws {
        _ = try tx.perform(.togglePBP)
        XCTAssertEqual(bus.values[0xd7], 5)
        _ = try tx.perform(.togglePBP)
        XCTAssertEqual(bus.values[0xd7], 1)
        bus.values[0xd7] = 0
        XCTAssertThrowsError(try tx.perform(.togglePBP))
        _ = try tx.perform(.mode(.single))
        XCTAssertEqual(bus.values[0xd7], 1)
    }

    func testPIPExitPreservesSingleAndPBP() throws {
        XCTAssertEqual(Action(["pip-off"]), .closePIP)
        XCTAssertNil(Action(["pip-on"]))
        for mode in [1, 5] {
            bus.values[0xd7] = mode
            _ = try tx.perform(.closePIP)
            XCTAssertEqual(bus.values[0xd7], mode)
            XCTAssertEqual(bus.writes, 0)
        }
        bus.values[0xd7] = 0
        XCTAssertThrowsError(try tx.perform(.mode(.pip)))
        XCTAssertThrowsError(try tx.perform(.input(.hdmi1)))
        XCTAssertEqual(bus.writes, 0)
        _ = try tx.perform(.closePIP)
        XCTAssertEqual(bus.values[0xd7], 1)
        XCTAssertEqual(bus.writes, 1)
    }

    func testPIPExitRejectsUnexpectedModeAndRange() {
        bus.modeReadings = [0, 5]
        XCTAssertThrowsError(try tx.perform(.closePIP))
        bus.values[0xd7] = 2
        XCTAssertThrowsError(try tx.perform(.closePIP))
        bus.values[0xd7] = 0
        bus.modeMaximum = 100
        XCTAssertThrowsError(try tx.perform(.closePIP))
        XCTAssertEqual(bus.writes, 0)
    }

    func testPIPExitRejectsIgnoredCommand() {
        bus.values[0xd7] = 0
        bus.ignore = true
        XCTAssertThrowsError(try tx.perform(.closePIP))
        XCTAssertEqual(bus.writes, 1)
    }

    func testInputHistoryIsBoundToPairedMonitor() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let id = root.appendingPathComponent("monitor.sha256")
        XCTAssertNil(InputRequest.load(in: root))
        try Data(repeating: 1, count: 32).write(to: id)
        try InputRequest.save(.hdmi1, in: root)
        XCTAssertEqual(InputRequest.load(in: root)?.source, .hdmi1)
        try InputRequest.save(.usbC, in: root)
        XCTAssertEqual(InputRequest.load(in: root)?.source, .usbC)
        try Data(repeating: 2, count: 32).write(to: id)
        XCTAssertNil(InputRequest.load(in: root))
        try Data([1]).write(to: root.appendingPathComponent("last-input.json"))
        XCTAssertNil(InputRequest.load(in: root))
    }

    func testInputReportsUncertainty() throws {
        bus.ignore = true
        XCTAssertTrue(try tx.perform(.input(.usbC)).contains("cannot confirm"))
        XCTAssertEqual(bus.writes, 1)
        bus.values[0xf4] = nil
        XCTAssertThrowsError(try tx.perform(.input(.hdmi1)))
        XCTAssertEqual(bus.writes, 1)
    }

    func testLinkLostAfterSend() {
        var calls = 0
        let runner = Transaction(
            connect: {
                calls += 1
                if calls > 1 { throw MonitorError("Disconnected") }
                return self.bus
            }, wait: { _ in })
        XCTAssertThrowsError(try runner.perform(.input(.hdmi1))) {
            XCTAssertTrue($0.localizedDescription.contains("joystick"))
        }
        XCTAssertEqual(bus.writes, 1)
    }

    func testConnectedMonitorReadOnly() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CONFLUX_HARDWARE"] == "1")
        XCTAssertTrue(try Monitor.status().healthy)
        let caps = try Monitor.capabilities()
        XCTAssertTrue(caps.contains("mccs_ver(2.1)"))
        XCTAssertTrue(caps.contains("60(11 12 0F 10"))
    }
}
