import CryptoKit
import Foundation
import IOKit

public struct MonitorError: LocalizedError, CustomStringConvertible {
    public let description: String
    public var errorDescription: String? { description }
    public init(_ text: String) { description = text }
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
    private(set) var standardID: Data?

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

    init(allowPairing: Bool = false, standard: Bool = false) throws {
        func symbol<T>(_ name: String, _: T.Type) throws -> T {
            guard let p = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) else {
                throw MonitorError("This macOS build lacks \(name).")
            }
            return unsafeBitCast(p, to: T.self)
        }
        let create = try symbol("IOAVServiceCreateWithService", Create.self)
        let read = try symbol("IOAVServiceReadI2C", Transfer.self)
        receive = read
        transmit = try symbol("IOAVServiceWriteI2C", Transfer.self)
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(0, IOServiceMatching("DCPAVServiceProxy"), &it) == 0 else {
            throw MonitorError("Display registry unavailable.")
        }
        defer { IOObjectRelease(it) }
        var match: (service: CFTypeRef, fingerprint: Data)?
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
            if standard {
                guard !bytes[8..<12].elementsEqual([0x1e, 0x6d, 0x7e, 0x78]) else { continue }
                guard match == nil else {
                    throw MonitorError("Connect one standard external monitor for setup.")
                }
                match = (candidate, Data(SHA256.hash(data: Data(bytes))))
                continue
            }
            guard Self.matches(bytes) else { continue }
            guard match == nil else { throw MonitorError("Multiple LG 34U640B monitors. Connect only one.") }
            match = (candidate, Data(SHA256.hash(data: Data(bytes[8..<16]))))
        }
        if standard {
            guard let match else {
                throw MonitorError("No standard monitor found. Check DDC/CI and the cable.")
            }
            standardID = match.fingerprint
            service = match.service
            return
        }
        guard let match else {
            throw MonitorError(
                external
                    ? "Check the LG’s USB-C cable or set up another monitor."
                    : "Wake the monitor or check its cable.")
        }
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: false)
        try Self.verify(
            match.fingerprint, at: support.appendingPathComponent("Conflux/monitor.sha256"),
            allowPairing: allowPairing)
        service = match.service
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
