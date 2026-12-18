import Foundation

struct FeatureRejected: LocalizedError {
    let code, result: UInt8
    var errorDescription: String? { String(format: "VCP %02X rejected (%02X)", code, result) }
}

public struct Reading: Equatable {
    public let value, maximum: Int
}

enum Frame {
    static func encode(_ payload: [UInt8], source: UInt8 = 0x51) -> [UInt8] {
        let bytes = [0x80 | UInt8(payload.count)] + payload
        return bytes + [bytes.reduce(0x6e ^ source, ^)]
    }

    // IOAV can echo the subaddress in the length slot.
    private static func valid(_ b: [UInt8], length: Int, source: UInt8) -> Bool {
        let tag = 0x80 | UInt8(length)
        return b.count >= length + 3 && b[0] == 0x6e && (b[1] == tag || b[1] == source)
            && b[2...length + 2].reduce(0x50 ^ 0x6e ^ tag, ^) == 0
    }

    static func value(_ b: [UInt8], code: UInt8, source: UInt8 = 0x51) throws -> Reading {
        guard valid(b, length: 8, source: source), b[2] == 2, b[4] == code else {
            throw MonitorError(String(format: "Invalid reply for %02X", code))
        }
        guard b[3] == 0 else { throw FeatureRejected(code: code, result: b[3]) }
        return Reading(value: Int(b[8]) * 256 + Int(b[9]), maximum: Int(b[6]) * 256 + Int(b[7]))
    }

    static func fragment(_ b: [UInt8], offset: Int) throws -> [UInt8] {
        guard b.count >= 6 else { throw MonitorError("Truncated capabilities reply") }
        // This model sends 32 data bytes per full fragment. Never infer a short
        // length by searching for a coincidental XOR match in the payload.
        let length = b[1] == 0x51 ? 35 : Int(b[1] & 0x7f)
        guard (3...35).contains(length), valid(b, length: length, source: 0x51),
            b[2] == 0xe3, Int(b[3]) * 256 + Int(b[4]) == offset
        else {
            throw MonitorError("Invalid capabilities at offset \(offset)")
        }
        return Array(b[5..<(length + 2)])
    }
}

final class DDCController {
    private let link: MonitorDiscovery
    init(allowPairing: Bool = false) throws {
        link = try MonitorDiscovery(allowPairing: allowPairing)
    }
    init(standardLink: MonitorDiscovery) {
        link = standardLink
    }

    private func query<T>(
        _ payload: [UInt8], source: UInt8, count: Int,
        parse: ([UInt8]) throws -> T
    ) throws -> T {
        let request = Frame.encode(payload, source: source)
        for attempt in 0..<3 {
            usleep(attempt == 0 ? 220_000 : 480_000)
            do {
                try link.send(request, source: source)
                if link.standardID == nil {
                    usleep(12_000)
                    try link.send(request, source: source)
                }
                usleep(50_000)
                return try parse(link.read(count: count, source: source))
            } catch let rejection as FeatureRejected {
                throw rejection
            } catch {
                if attempt == 2 { throw error }
            }
        }
        throw MonitorError("No reply")
    }

    func get(_ code: UInt8, source: UInt8 = 0x51) throws -> Reading {
        try query([1, code], source: source, count: 12) { try Frame.value($0, code: code, source: source) }
    }

    func capabilities() throws -> String {
        var data = [UInt8]()
        for _ in 0..<64 {
            let n = data.count
            let part = try query([0xf3, UInt8(n >> 8), UInt8(n & 255)], source: 0x51, count: 40) {
                try Frame.fragment($0, offset: n)
            }
            data += part.prefix { $0 != 0 }
            if part.isEmpty || part.contains(0) {
                guard let text = String(bytes: data, encoding: .ascii), text.hasPrefix("("),
                    text.hasSuffix(")")
                else { throw MonitorError("Incomplete capabilities") }
                return text
            }
        }
        throw MonitorError("Capabilities exceeded fragment limit")
    }

    func write(_ command: VerifiedCommand) throws {
        guard link.standardID == nil else { throw MonitorError("LG commands blocked on standard display.") }
        let frame = try command.frame()
        usleep(220_000)
        // One absolute operation, two identical transport frames. No retry on failure.
        try link.send(frame, source: command.source)
        usleep(12_000)
        try link.send(frame, source: command.source)
    }
}
