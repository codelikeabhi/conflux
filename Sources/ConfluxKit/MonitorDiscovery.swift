import CryptoKit
import Foundation
import IOKit

public struct MonitorError: LocalizedError, CustomStringConvertible {
    public let description: String
    public var errorDescription: String? { description }
    public init(_ text: String) { description = text }
}

// Lets first launch offer the standard setup instead of an unrelated LG error.
public struct StandardDisplayDetected: LocalizedError {
    public var errorDescription: String? { "Open standard setup to check this display’s inputs." }
}

// Resolve the private ABI lazily so the menu can report missing OS support.
final class MonitorDiscovery {
    typealias Service = Unmanaged<CFTypeRef>
    typealias Create = @convention(c) (CFAllocator?, io_service_t) -> Service?
    typealias Transfer =
        @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn
    private let service: CFTypeRef
    private let receive: Transfer
    private let transmit: Transfer
    let standardID: Data?
    let modelName: String
    let productCode: String?

    // Public manufacturer + product only. Never include the EDID serial.
    static func productCode(_ bytes: [UInt8]) -> String? {
        guard validEDID(bytes) else { return nil }
        let vendor = Int(bytes[8]) << 8 | Int(bytes[9])
        let letters = [10, 5, 0].map { UInt8((vendor >> $0) & 31) }
        guard vendor < 0x8000, letters.allSatisfy({ (1...26).contains($0) }) else { return nil }
        return String(decoding: letters.map { $0 + 64 }, as: UTF8.self)
            + String(format: "%02X%02X", bytes[11], bytes[10])
    }

    // Only the display-name descriptor (FC), never the serial descriptor (FF).
    static func modelName(_ bytes: [UInt8]) -> String {
        guard validEDID(bytes) else { return "External Display" }
        for start in stride(from: 54, through: 108, by: 18) {
            guard bytes[start..<(start + 5)].elementsEqual([0, 0, 0, 0xfc, 0]) else { continue }
            let name = bytes[(start + 5)..<(start + 18)].prefix { $0 != 10 && $0 != 0 }
            if name.allSatisfy({ (32...126).contains($0) }),
                let text = String(bytes: name, encoding: .ascii)?.trimmingCharacters(in: .whitespaces),
                !text.isEmpty
            {
                return text
            }
        }
        return String(format: "Display %02X%02X-%02X%02X", bytes[8], bytes[9], bytes[11], bytes[10])
    }

    static func validEDID(_ edid: [UInt8]) -> Bool {
        edid.count == 128 && edid.prefix(8).elementsEqual([0, 255, 255, 255, 255, 255, 255, 0])
            && edid.reduce(UInt8(0), &+) == 0
    }
    static func matches(_ edid: [UInt8]) -> Bool {
        guard validEDID(edid) else { return false }
        // GSM 0x787E is the 34U640B's USB-C identity. Require a usable serial.
        let serial = edid[12..<16]
        return edid[8..<12].elementsEqual([0x1e, 0x6d, 0x7e, 0x78])
            && !serial.allSatisfy { $0 == 0 } && !serial.allSatisfy { $0 == 0xff }
    }

    static func verify(_ fingerprint: Data, at file: URL, allowPairing: Bool) throws {
        if !FileManager.default.fileExists(atPath: file.path) {
            guard allowPairing else {
                throw MonitorError("Open Conflux or run conflux status to pair your monitor first.")
            }
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(),
                withIntermediateDirectories: true)
            try fingerprint.write(to: file, options: .withoutOverwriting)
        }
        guard try Data(contentsOf: file) == fingerprint else {
            throw MonitorError("This LG is not the paired monitor. Controls locked.")
        }
    }

    private struct Candidate {
        let service: CFTypeRef
        let bytes: [UInt8]
        let receive, transmit: Transfer
    }

    private init(_ candidate: Candidate, id: Data?) {
        service = candidate.service
        receive = candidate.receive
        transmit = candidate.transmit
        standardID = id
        modelName = Self.modelName(candidate.bytes)
        productCode = Self.productCode(candidate.bytes)
    }

    private static func scan() throws -> (external: Bool, screens: [Candidate]) {
        func symbol<T>(_ name: String, _: T.Type) throws -> T {
            guard let p = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) else {
                throw MonitorError("This macOS build lacks \(name).")
            }
            return unsafeBitCast(p, to: T.self)
        }
        let create = try symbol("IOAVServiceCreateWithService", Create.self)
        let read = try symbol("IOAVServiceReadI2C", Transfer.self)
        let write = try symbol("IOAVServiceWriteI2C", Transfer.self)
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(0, IOServiceMatching("DCPAVServiceProxy"), &it) == 0 else {
            throw MonitorError("Display registry unavailable.")
        }
        defer { IOObjectRelease(it) }
        var screens: [Candidate] = []
        var external = false
        while true {
            let entry = IOIteratorNext(it)
            if entry == 0 { break }
            defer { IOObjectRelease(entry) }
            guard
                IORegistryEntryCreateCFProperty(entry, "Location" as CFString, nil, 0)?
                    .takeRetainedValue() as? String == "External"
            else { continue }
            external = true
            guard let candidate = create(nil, entry)?.takeRetainedValue() else { continue }
            var bytes = [UInt8](repeating: 0, count: 128)
            guard read(candidate, 0x50, 0, &bytes, 128) == 0, Self.validEDID(bytes) else { continue }
            screens.append(Candidate(service: candidate, bytes: bytes, receive: read, transmit: write))
        }
        return (external, screens)
    }

    static func standardLinks() throws -> [MonitorDiscovery] {
        let screens = try scan().screens.filter {
            !$0.bytes[8..<12].elementsEqual([0x1e, 0x6d, 0x7e, 0x78])
        }
        guard !screens.isEmpty else {
            throw MonitorError("No standard monitor found. Check DDC/CI and the cable.")
        }
        let identifiers = try standardIdentifiers(screens.map(\.bytes))
        return zip(screens, identifiers).map { MonitorDiscovery($0, id: $1) }
    }

    static func standardIdentifiers(_ screens: [[UInt8]]) throws -> [Data] {
        guard screens.allSatisfy(validEDID) else { throw MonitorError("Unreadable monitor identity.") }
        let ids = screens.map { Data(SHA256.hash(data: Data($0))) }
        guard Set(ids).count == ids.count else {
            throw MonitorError("Displays have identical IDs. Connect only one for setup.")
        }
        return ids
    }

    static func standardLink(id: Data) throws -> MonitorDiscovery {
        guard let link = try standardLinks().first(where: { $0.standardID == id }) else {
            throw MonitorError("Monitor disconnected. Use its Input menu to return.")
        }
        return link
    }

    convenience init(allowPairing: Bool = false) throws {
        let (external, screens) = try Self.scan()
        let matches = screens.filter { Self.matches($0.bytes) }
        guard matches.count <= 1 else {
            throw MonitorError("Multiple LG 34U640B monitors. Connect only one.")
        }
        guard let match = matches.first else {
            if screens.contains(where: { !$0.bytes[8..<12].elementsEqual([0x1e, 0x6d, 0x7e, 0x78]) }) {
                throw StandardDisplayDetected()
            }
            throw MonitorError(
                external
                    ? "Check the LG’s USB-C cable or set up another monitor."
                    : "Wake the monitor or check its cable.")
        }
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: false)
        try Self.verify(
            Data(SHA256.hash(data: Data(match.bytes[8..<16]))),
            at: support.appendingPathComponent("Conflux/monitor.sha256"),
            allowPairing: allowPairing)
        self.init(match, id: nil)
    }

    func send(_ bytes: [UInt8], source: UInt8) throws {
        var data = bytes
        let result = transmit(service, 0x37, UInt32(source), &data, UInt32(bytes.count))
        guard result == 0 else { throw MonitorError(String(format: "DDC request error %08x", result)) }
    }

    func read(count: Int, source: UInt8) throws -> [UInt8] {
        var data = [UInt8](repeating: 0, count: count)
        let result = receive(service, 0x37, UInt32(source), &data, UInt32(count))
        guard result == 0 else { throw MonitorError(String(format: "DDC read error %08x", result)) }
        return data
    }
}
