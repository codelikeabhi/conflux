import Foundation

/// A foreground pointer session needs matching observations from both computers.
/// Never infer arrival from a local disconnect alone.
public struct LinkedPointer: Equatable {
    public private(set) var armed = false
    public private(set) var away = false
    private var started: TimeInterval?
    private var confirmed: TimeInterval?

    public init() {}

    public mutating func arm(_ local: BluetoothPair?, remote: Bool?) {
        self = LinkedPointer()
        armed = local?.both == true && remote == false
    }

    public mutating func update(_ local: BluetoothPair?, remote: Bool?, at now: TimeInterval,
                                available: Bool) -> InputSourceManager? {
        guard armed else { return nil }
        guard let local, local.mouse, let remote else { return stop() }
        if away {
            if local.keyboard || !remote { return stop() }
            return nil
        }
        if local.keyboard && !remote {
            started = nil
            confirmed = nil
            return nil
        }
        if started == nil { started = now }
        guard let started, (0...15).contains(now - started) else { return stop() }
        guard !local.keyboard && remote else { confirmed = nil; return nil }
        if confirmed == nil { confirmed = now }
        guard let confirmed, now - confirmed >= 1 else { return nil }
        guard available else { return stop() }
        away = true
        return .hdmi1
    }

    private mutating func stop() -> InputSourceManager? {
        let returnHome = away
        self = LinkedPointer()
        return returnHome ? .usbC : nil
    }
}
