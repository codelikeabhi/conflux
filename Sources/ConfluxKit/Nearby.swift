import Darwin
import Foundation

/// The beacon is a hint only. The source IP is the only candidate address.
/// Never accept a port, hostname, key or confirmation from a multicast packet.
public enum NearbyKind: String, Sendable {
    case pair, temporary, transfer
    var packet: [UInt8] { Array("CONFLUX/1 \(rawValue)".utf8) }
}

private let group = in_addr(s_addr: inet_addr("239.255.24.8"))
private let port = UInt16(24804).bigEndian

struct NearbySubnet: Sendable {
    let address: UInt32
    let mask: UInt32
    static func isPrivate(_ ip: UInt32) -> Bool {
        let n = ip.bigEndian
        return n >> 24 == 10 || n >> 20 == 0xac1 || n >> 16 == 0xc0a8
    }

    var broadcast: UInt32? {
        guard (16...30).contains(mask.nonzeroBitCount) else { return nil }
        let end = address | ~mask
        return Self.isPrivate(end) ? end : nil
    }

    static func local() -> [NearbySubnet] {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return [] }
        defer { freeifaddrs(first) }
        var values = [NearbySubnet]()
        var node = first
        while let item = node?.pointee {
            node = item.ifa_next
            let flags = Int32(item.ifa_flags)
            guard flags & (IFF_UP | IFF_MULTICAST) == (IFF_UP | IFF_MULTICAST),
                flags & (IFF_LOOPBACK | IFF_POINTOPOINT) == 0,
                let addr = item.ifa_addr, let mask = item.ifa_netmask,
                addr.pointee.sa_family == AF_INET
            else { continue }
            let ip = UnsafeRawPointer(addr).load(as: sockaddr_in.self).sin_addr.s_addr
            let bits = UnsafeRawPointer(mask).load(as: sockaddr_in.self).sin_addr.s_addr
            if isPrivate(ip) { values.append(.init(address: ip, mask: bits)) }
        }
        return values
    }

    static func accepts(_ bytes: ArraySlice<UInt8>, kind: NearbyKind, from: UInt32, on nets: [Self])
        -> Bool
    {
        isPrivate(from) && bytes.elementsEqual(kind.packet) && !nets.contains { $0.address == from }
            && nets.contains { ($0.address & $0.mask) == (from & $0.mask) }
    }
}

public final class NearbyBeacon {
    private var timer: DispatchSourceTimer?
    public init() {}
    deinit { timer?.cancel() }
    public func stop() {
        timer?.cancel()
        timer = nil
    }
    public func start(_ kind: NearbyKind) {
        stop()
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        let end = DispatchTime.now() + 180
        timer.schedule(deadline: .now(), repeating: 1, leeway: .milliseconds(80))
        timer.setEventHandler {
            guard DispatchTime.now() < end else { return }
            Self.send(kind, fallback: (DispatchTime.now().uptimeNanoseconds / 1_000_000_000) % 2 == 0)
        }
        self.timer = timer
        timer.resume()
    }

    private static func send(_ kind: NearbyKind, fallback: Bool) {
        let fd = socket(AF_INET, SOCK_DGRAM, 0)
        guard fd >= 0 else { return }
        defer { close(fd) }
        var target = sockaddr_in()
        target.sin_family = sa_family_t(AF_INET)
        target.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &one, 4)
        target.sin_port = port
        let bytes = kind.packet
        for net in NearbySubnet.local() {
            var interface = in_addr(s_addr: net.address)
            guard setsockopt(fd, IPPROTO_IP, IP_MULTICAST_IF, &interface, 4) == 0 else { continue }
            var destinations = [group]
            if fallback, let address = net.broadcast { destinations.append(in_addr(s_addr: address)) }
            for dest in destinations {
                target.sin_addr = dest
                _ = withUnsafePointer(to: &target) { addr in
                    addr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        sendto(
                            fd, bytes, bytes.count, MSG_DONTWAIT, $0,
                            socklen_t(MemoryLayout<sockaddr_in>.size))
                    }
                }
            }
        }
    }

    public static func find(_ kind: NearbyKind) async -> [String] {
        await Task.detached(priority: .utility) { listen(kind) }.value
    }

    private static func listen(_ kind: NearbyKind) -> [String] {
        let nets = NearbySubnet.local()
        guard !nets.isEmpty else { return [] }
        let fd = socket(AF_INET, SOCK_DGRAM, 0)
        guard fd >= 0 else { return [] }
        defer { close(fd) }
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, 4)
        setsockopt(fd, SOL_SOCKET, SO_REUSEPORT, &one, 4)
        var local = sockaddr_in()
        local.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        local.sin_family = sa_family_t(AF_INET)
        local.sin_port = port
        let result = withUnsafePointer(to: &local) { address in
            address.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard result == 0 else { return [] }
        for net in nets {
            var req = ip_mreq(imr_multiaddr: group, imr_interface: in_addr(s_addr: net.address))
            setsockopt(fd, IPPROTO_IP, IP_ADD_MEMBERSHIP, &req, socklen_t(MemoryLayout<ip_mreq>.size))
        }
        let end = DispatchTime.now() + .milliseconds(2400)
        var hosts = Set<String>()
        var data = [UInt8](repeating: 0, count: 64)
        var wait = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        for _ in 0..<128 {
            if DispatchTime.now() > end || hosts.count >= 8 { break }
            guard poll(&wait, 1, 150) > 0 else { continue }
            var source = sockaddr_in()
            var size = socklen_t(MemoryLayout<sockaddr_in>.size)
            let n = withUnsafeMutablePointer(to: &source) { addr in
                addr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    recvfrom(fd, &data, 64, MSG_DONTWAIT, $0, &size)
                }
            }
            let ip = source.sin_addr.s_addr
            if n > 0 && NearbySubnet.accepts(data.prefix(n), kind: kind, from: ip, on: nets) {
                let parts = ip.bigEndian
                hosts.insert([24, 16, 8, 0].map { String(parts >> $0 & 255) }.joined(separator: "."))
            }
        }
        return hosts.sorted()
    }
}
