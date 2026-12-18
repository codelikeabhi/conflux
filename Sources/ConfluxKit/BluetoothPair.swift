import Foundation
import IOKit

public struct BluetoothPair: Equatable {
    public var keyboard: Bool
    public var mouse: Bool
    public var both: Bool { keyboard && mouse }
    public var neither: Bool { !keyboard && !mouse }

    // Read service metadata only. The two composite devices advertise overlapping
    // HID collections, so match the primary usage as well as the product IDs.
    public static func connected() -> Self? {
        var iterator: io_iterator_t = 0
        guard
            IOServiceGetMatchingServices(
                kIOMainPortDefault, IOServiceMatching("IOHIDUserDevice"), &iterator
            ) == KERN_SUCCESS
        else { return nil }
        defer { IOObjectRelease(iterator) }
        var result = Self(keyboard: false, mouse: false)
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            func read(_ key: String) -> Any? {
                IORegistryEntryCreateCFProperty(service, key as CFString, nil, 0)?.takeRetainedValue()
            }
            guard let transport = read("Transport") as? String, transport.hasPrefix("Bluetooth"),
                let vendor = read("VendorID") as? Int, let product = read("ProductID") as? Int,
                let usage = read("PrimaryUsage") as? Int
            else { continue }
            switch (vendor, product, usage) {
            case (0x3554, 0xfa07, 6): result.keyboard = true
            case (0x32c2, 0x6621, 2): result.mouse = true
            default: break
            }
        }
        return IOIteratorIsValid(iterator) != 0 ? result : nil
    }
}

public struct BluetoothFollow: Equatable {
    private enum State: Equatable {
        case waiting, ready
        case first(BluetoothPair, TimeInterval)
        case settling(TimeInterval)
        case away
    }
    private var state: State = .waiting
    public init() {}
    public var ready: Bool {
        if case .ready = state { return true }
        return false
    }
    public var waitingForSecond: Bool {
        if case .first = state { return true }
        return false
    }
    public var awaitingConfirmation: Bool {
        if case .settling = state { return true }
        return false
    }
    public var expectingReturn: Bool {
        if case .away = state { return true }
        return false
    }

    // A radio reset usually drops both services at once. Require independent
    // departures and recheck after two seconds before requesting HDMI.
    public mutating func update(_ pair: BluetoothPair?, at now: TimeInterval) -> InputSourceManager? {
        guard let pair else {
            if !expectingReturn { state = .waiting }
            return nil
        }
        if pair.both {
            let returning = expectingReturn
            state = .ready
            return returning ? .usbC : nil
        }
        switch state {
        case .waiting, .away: break
        case .ready: state = pair.neither ? .waiting : .first(pair, now)
        case .first(let first, let time):
            if pair.neither && (0.35...20).contains(now - time) {
                state = .settling(now)
            } else if first != pair || now - time > 20 {
                state = .waiting
            }
        case .settling(let time):
            if !pair.neither {
                state = .waiting
            } else if now - time >= 2 {
                state = .away
                return .hdmi1
            }
        }
        return nil
    }
}
