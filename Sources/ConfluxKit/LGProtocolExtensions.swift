import Foundation

public enum InputSourceManager: String, CaseIterable, Codable {
    case usbC = "usb-c"
    case hdmi1 = "hdmi-1"

    public var name: String {
        switch self {
        case .usbC: return "USB-C"
        case .hdmi1: return "HDMI 1"
        }
    }
    var selector: Int { self == .usbC ? 0xd1 : 0x90 }
}

public enum DisplayModeManager: Int, CaseIterable {
    case pip = 0
    case single = 1
    case pbp = 5

    // D7=0 is a status observation only. It is never a Set operand.
    static func detect(on bus: Channel) throws -> DisplayModeManager {
        let first = try bus.read(0xd7)
        guard first.maximum == 255, let mode = Self(rawValue: first.value) else {
            throw MonitorError("Unrecognized LG mode. Refresh after the display settles.")
        }
        if mode == .pip {
            guard try bus.read(0xd7) == first else {
                throw MonitorError("Display mode changed during the check. Refresh and retry.")
            }
        }
        return mode
    }

    public var name: String {
        switch self {
        case .pip: return "PIP"
        case .single: return "Single"
        case .pbp: return "PBP 50/50"
        }
    }
}

public enum Action: Equatable {
    case input(InputSourceManager)
    case mode(DisplayModeManager)
    case togglePBP
    case closePIP
    case brightness(Int)
    case contrast(Int)

    public init?(_ args: [String]) {
        if args.count == 1, let input = InputSourceManager(rawValue: args[0]) {
            self = .input(input)
        } else if args == ["single"] {
            self = .mode(.single)
        } else if args == ["pbp"] {
            self = .mode(.pbp)
        } else if args == ["pip-off"] {
            self = .closePIP
        } else if args == ["toggle-pbp"] {
            self = .togglePBP
        } else if args.count == 2, let n = Int(args[1]), (0...100).contains(n) {
            switch args[0] {
            case "brightness": self = .brightness(n)
            case "contrast": self = .contrast(n)
            default: return nil
            }
        } else {
            return nil
        }
    }
}

// The only Set constructors. No user-supplied VCP codes, side channels or mode bytes.
enum VerifiedCommand {
    case input(InputSourceManager)
    case mode(DisplayModeManager)
    case brightness(Int)
    case contrast(Int)

    var source: UInt8 {
        if case .input = self { return 0x50 }
        return 0x51
    }
    var code: UInt8 {
        switch self {
        case .input: return 0xf4
        case .mode: return 0xd7
        case .brightness: return 0x10
        case .contrast: return 0x12
        }
    }
    var value: Int {
        switch self {
        case .input(let port): return port.selector
        case .mode(let mode): return mode.rawValue
        case .brightness(let n), .contrast(let n): return n
        }
    }
    func frame() throws -> [UInt8] {
        switch self {
        case .brightness(let n), .contrast(let n):
            guard (0...100).contains(n) else { throw MonitorError("Outside the tested 0–100 scale.") }
        case .mode(.pip): throw MonitorError("PIP enable is unverified.")
        default: break
        }
        return Frame.encode([3, code, 0, UInt8(value)], source: source)
    }
}
