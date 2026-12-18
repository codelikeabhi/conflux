import CryptoKit
import Foundation
import IOKit

public struct Peripheral: Identifiable, Equatable, Codable {
    public let id: String
    public let name: String
    public let keyboard: Bool
}

public struct BluetoothPair: Equatable {
    public var keyboard: Bool
    public var mouse: Bool
    public var both: Bool { keyboard && mouse }
    public var neither: Bool { !keyboard && !mouse }

    public static func match(_ devices: [Peripheral], keyboard: Peripheral?, mouse: Peripheral?) -> Self? {
        guard let keyboard, keyboard.keyboard, let mouse, !mouse.keyboard, keyboard.id != mouse.id,
            devices.filter({ $0.id == keyboard.id }).count <= 1,
            devices.filter({ $0.id == mouse.id }).count <= 1
        else { return nil }
        return Self(
            keyboard: devices.contains { $0.id == keyboard.id && $0.keyboard },
            mouse: devices.contains { $0.id == mouse.id && !$0.keyboard })
    }

    // Only service metadata is read. Never open an input report stream.
    public static func available() -> [Peripheral]? {
        var iterator: io_iterator_t = 0
        guard
            IOServiceGetMatchingServices(
                kIOMainPortDefault, IOServiceMatching("IOHIDDevice"), &iterator
            ) == KERN_SUCCESS
        else { return nil }
        defer { IOObjectRelease(iterator) }
        var result = [Peripheral]()
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            func read(_ key: String) -> Any? {
                IORegistryEntryCreateCFProperty(service, key as CFString, nil, 0)?.takeRetainedValue()
            }
            guard let transport = read("Transport") as? String, transport.hasPrefix("Bluetooth"),
                let usage = read("PrimaryUsage") as? Int, usage == 6 || usage == 2,
                let product = read("Product") as? String
            else { continue }
            let name = product.trimmingCharacters(in: .whitespacesAndNewlines)
            let physical = (read("PhysicalDeviceUniqueID") as? String) ?? (read("SerialNumber") as? String)
            let model = "\(read("VendorID") as? Int ?? 0)-\(read("ProductID") as? Int ?? 0)-\(name)"
            let identity = physical?.isEmpty == false ? physical! : model
            let id = SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
            result.append(Peripheral(id: id, name: name, keyboard: usage == 6))
        }
        return IOIteratorIsValid(iterator) != 0 ? result.sorted { $0.id < $1.id } : nil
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
    private var arrival: TimeInterval?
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
    public mutating func update(_ pair: BluetoothPair?, at now: TimeInterval, arrivalOnly: Bool = false)
        -> InputSourceManager?
    {
        if arrivalOnly {
            if pair == nil {
                state = .waiting
                arrival = nil
                return nil
            }
            if pair?.neither == true { state = .away }
            guard pair?.both == true else {
                arrival = nil
                return nil
            }
            guard expectingReturn else {
                state = .ready
                return nil
            }
            guard let since = arrival else {
                arrival = now
                return nil
            }
            guard now - since >= 2 else { return nil }
            state = .ready
            arrival = nil
            return .usbC
        }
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
