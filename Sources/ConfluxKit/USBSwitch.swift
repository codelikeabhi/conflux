import Foundation
import IOKit

// Identify a model on a specific USB port. A switch may give the device a new
// USB address on every press. Never inspect serial numbers or HID reports.
public struct USBDevice: Codable, Equatable, Identifiable {
    public let id: UInt64
    public let name: String

    init(vendor: UInt16, product: UInt16, location: UInt32, name: String?) {
        id = UInt64(vendor) << 48 | UInt64(product) << 32 | UInt64(location)
        let label = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.name = label.isEmpty ? String(format: "USB %04X:%04X", vendor, product) : label
    }

    public var port: String { String(format: "%08X", UInt32(truncatingIfNeeded: id)) }

    public static func available() -> [Self]? {
        var iterator: io_iterator_t = 0
        guard
            IOServiceGetMatchingServices(
                kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &iterator
            ) == KERN_SUCCESS
        else { return nil }
        defer { IOObjectRelease(iterator) }
        var devices = [Self]()
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            func read(_ key: String) -> Any? {
                IORegistryEntryCreateCFProperty(service, key as CFString, nil, 0)?.takeRetainedValue()
            }
            if (read("Built-In") as? Bool) == true { continue }
            // An incomplete scan is never evidence that a switch was pressed.
            guard let vendor = read("idVendor") as? NSNumber,
                let product = read("idProduct") as? NSNumber,
                let location = read("locationID") as? NSNumber, location.uint32Value != 0
            else { return nil }
            devices.append(
                Self(
                    vendor: vendor.uint16Value, product: product.uint16Value,
                    location: location.uint32Value, name: read("USB Product Name") as? String))
        }
        guard IOIteratorIsValid(iterator) != 0, Set(devices.map(\.port)).count == devices.count else {
            return nil
        }
        return devices.sorted { $0.id < $1.id }
    }
}

// Learning is read-only. Require a stable group to leave and the original
// topology to return. Devices behind a hub can enumerate at different times.
public struct USBLearning: Equatable {
    private let baseline: [USBDevice]
    private let started: TimeInterval
    private var missing = Set<USBDevice.ID>()
    private var changedAt: TimeInterval
    private var returnedAt: TimeInterval?
    public private(set) var waitingForReturn = false

    public init(devices: [USBDevice], at now: TimeInterval) {
        baseline = devices
        started = now
        changedAt = now
    }

    // nil means keep watching. An empty result ends the attempt without saving.
    public mutating func sample(_ devices: [USBDevice]?, at now: TimeInterval) -> [USBDevice]? {
        guard now - started < 60, let devices else { return [] }
        let original = Set(baseline.map(\.id))
        let current = Set(devices.map(\.id))
        guard current.isSubset(of: original) else { return [] }
        let gone = original.subtracting(current)
        if !waitingForReturn {
            if gone != missing {
                missing = gone
                changedAt = now
            } else if !gone.isEmpty && now - changedAt >= 3 {
                waitingForReturn = true
            }
            return nil
        }
        guard gone.isSubset(of: missing) else { return [] }
        if !gone.isEmpty {
            returnedAt = nil
        } else if let returnedAt {
            if now - returnedAt >= 2 { return baseline.filter { missing.contains($0.id) } }
        } else {
            returnedAt = now
        }
        return nil
    }
}

public struct USBFollow: Equatable {
    public enum State: Equatable {
        case waiting, ready, away
    }
    public private(set) var state: State = .waiting
    private var changedAt: TimeInterval?
    private var lastSample: TimeInterval?
    private var background: Set<USBDevice.ID>?
    private var partialSince: TimeInterval?
    private var pending: InputSourceManager?
    public var waitingForMonitor: Bool { pending != nil }
    public var partial: Bool { partialSince != nil }
    public var checking: Bool { changedAt != nil }
    public init() {}

    // Require a fresh connected baseline after launch, sleep, an unrelated
    // unplug or a failed scan. Never infer a switch from one missing device.
    public mutating func update(
        group: [USBDevice], devices: [USBDevice]?, at now: TimeInterval,
        arrivalOnly: Bool = false, monitorBusy: Bool = false
    ) -> InputSourceManager? {
        if let change = transition(group: group, devices: devices, at: now) {
            pending = change
        }
        // A DDC request can take several seconds. Hold off until a fresh
        // sample still agrees with the request and the monitor is idle.
        if partial || checking || state == .waiting || (arrivalOnly && pending == .hdmi1) {
            pending = nil
        }
        guard !monitorBusy else { return nil }
        defer { pending = nil }
        return pending
    }

    private mutating func transition(
        group: [USBDevice], devices: [USBDevice]?, at now: TimeInterval
    ) -> InputSourceManager? {
        let expected = Set(group.map(\.id))
        guard let devices, !expected.isEmpty, expected.count == group.count else {
            self = Self()
            return nil
        }
        let current = Set(devices.map(\.id))
        let others = current.subtracting(expected)
        if background != others || lastSample.map({ !(0...5).contains(now - $0) }) == true {
            self = Self()
            background = others
        }
        lastSample = now
        let present = expected.isSubset(of: current)
        if let partialSince, now - partialSince > 5 { state = .waiting }
        if !present && !expected.isDisjoint(with: current) {
            changedAt = nil
            if partialSince == nil { partialSince = now }
            return nil
        }
        partialSince = nil
        guard present != (state == .ready) else {
            changedAt = nil
            return nil
        }
        guard let since = changedAt else {
            changedAt = now
            return nil
        }
        guard now - since >= 3 else { return nil }
        changedAt = nil
        let previous = state
        state = present ? .ready : .away
        if previous == .waiting { return nil }
        if present { return .usbC }
        return .hdmi1
    }
}
