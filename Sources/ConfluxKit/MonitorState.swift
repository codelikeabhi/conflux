import Foundation
import OSLog

public struct MonitorState {
    public let mode: DisplayModeManager?
    public let brightness: Int?
    public let contrast: Int?
    public internal(set) var lastRequest: InputRequest?
    public var healthy: Bool { mode != nil && brightness != nil && contrast != nil }
}

// Kept separate from measured state. The LG can acknowledge DDC while
// returning the same source and frequency values for different pictures.
public struct InputRequest: Codable, Equatable {
    public let source: InputSourceManager
    public let date: Date
    private let monitor: Data

    init(source: InputSourceManager, date: Date = Date(), monitor: Data) {
        self.source = source
        self.date = date
        self.monitor = monitor
    }

    static func directory() throws -> URL {
        try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: false
        )
        .appendingPathComponent("Conflux")
    }
    static func save(_ source: InputSourceManager, in directory: URL) throws {
        let id = try Data(contentsOf: directory.appendingPathComponent("monitor.sha256"))
        let record = Self(source: source, monitor: id)
        try JSONEncoder().encode(record).write(
            to: directory.appendingPathComponent("last-input.json"),
            options: .atomic)
    }
    static func load(in directory: URL) -> Self? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent("last-input.json")),
            let record = try? JSONDecoder().decode(Self.self, from: data),
            let id = try? Data(contentsOf: directory.appendingPathComponent("monitor.sha256")),
            id.count == 32, record.monitor == id
        else { return nil }
        return record
    }
}

protocol Channel {
    func read(_ code: UInt8) throws -> Reading
    func write(_ command: VerifiedCommand) throws
}

extension DDCController: Channel {
    func read(_ code: UInt8) throws -> Reading { try get(code) }
}

struct Transaction {
    let connect: () throws -> Channel
    let wait: (TimeInterval) -> Void
    static func level(_ reading: Reading?) -> Int? {
        guard let r = reading, r.maximum == 100, (0...100).contains(r.value) else { return nil }
        return r.value
    }

    func perform(_ action: Action) throws -> String {
        let bus = try connect()
        let command: VerifiedCommand
        let previous: Reading
        switch action {
        case .input(let target):
            guard try DisplayModeManager.detect(on: bus) == .single else {
                throw MonitorError("Return to Single before switching inputs.")
            }
            // Both registers are stale across input changes. Never deduplicate using them.
            _ = try bus.read(0x60)
            _ = try bus.read(0xf4)
            try bus.write(.input(target))
            wait(5)
            do {
                let link = try connect()
                _ = try link.read(0x60)
                _ = try link.read(0xf4)
            } catch {
                throw MonitorError(
                    "Sent \(target.name). Link lost. If needed, use the joystick → Input → USB-C.")
            }
            return "Requested \(target.name). The LG cannot confirm the picture."
        case .mode, .togglePBP, .closePIP:
            let old = try DisplayModeManager.detect(on: bus)
            previous = Reading(value: old.rawValue, maximum: 255)
            let target: DisplayModeManager
            if action == .closePIP {
                guard old == .pip else { return "PIP is off. No change sent." }
                target = .single
            } else if case .mode(let m) = action {
                target = m
            } else {
                target = old == .pbp ? .single : .pbp
            }
            guard target != .pip else { throw MonitorError("Enable PIP on the monitor.") }
            guard old != .pip || target == .single else {
                throw MonitorError("Close PIP first.")
            }
            command = .mode(target)
        case .brightness(let n), .contrast(let n):
            if case .brightness = action { command = .brightness(n) } else { command = .contrast(n) }
            previous = try bus.read(command.code)
            guard Self.level(previous) != nil else { throw MonitorError("Unexpected monitor range.") }
        }
        if previous.value == command.value { return "Already at the requested setting." }
        try bus.write(command)
        wait(command.code == 0xd7 ? 5 : 0.5)
        let after = try connect().read(command.code)
        guard after.value == command.value && after.maximum == previous.maximum else {
            throw MonitorError("Read back \(after.value), expected \(command.value). No automatic retry.")
        }
        return "Change confirmed by the monitor."
    }
}

public enum Monitor {
    private static let log = Logger(subsystem: "local.conflux.monitor", category: "DDC")
    // Keep the CLI and the menu from interleaving a request/reply on the bus.
    static func exclusive<T>(_ operation: () throws -> T) throws -> T {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("local.conflux.ddc.lock")
        let fd = open(url.path, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw MonitorError("Could not open the DDC lock.") }
        defer { close(fd) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { throw MonitorError("DDC busy. Retry shortly.") }
        do { return try operation() } catch {
            log.error("\(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    public static func status(allowPairing: Bool = true) throws -> MonitorState {
        try exclusive {
            let c = try DDCController(allowPairing: allowPairing)
            let mode = try? DisplayModeManager.detect(on: c)
            let b = Transaction.level(try? c.get(0x10))
            let k = Transaction.level(try? c.get(0x12))
            var state = MonitorState(mode: mode, brightness: b, contrast: k)
            if mode == .single, let directory = try? InputRequest.directory() {
                state.lastRequest = InputRequest.load(in: directory)
            }
            return state
        }
    }

    public static func capabilities() throws -> String {
        try exclusive { try DDCController().capabilities() }
    }

    public static func probe(layoutOnly: Bool = false) throws -> String {
        try exclusive {
            let c = try DDCController()
            // Bracket the diagnostic with D7 reads so a mode change is visible.
            let codes: [UInt8] =
                layoutOnly
                ? [0xd7, 0xed, 0x5a, 0x60, 0xf4, 0xf5, 0xd7]
                : [0xdf, 0x60, 0xf4, 0xd7, 0x10, 0x12, 0xd6, 0x62, 0x8d]
            return codes.map { code in
                do {
                    let r = try c.get(code)
                    return String(format: "51/%02X  value %04X  max %04X", code, r.value, r.maximum)
                } catch { return error.localizedDescription }
            }.joined(separator: "\n")
        }
    }

    public static func perform(_ action: Action) throws -> String {
        try exclusive {
            let result = try Transaction(
                connect: { try DDCController() }, wait: Thread.sleep(forTimeInterval:)
            ).perform(action)
            if case .input(let target) = action {
                do { try InputRequest.save(target, in: InputRequest.directory()) } catch {
                    log.error("Unable to save input request history")
                }
            }
            log.info("\(result, privacy: .public)")
            return result
        }
    }
}
