import Darwin
import Foundation

/// The beacon is a hint only. The source IP is the only candidate address.
/// Never accept a port, hostname, key or confirmation from a multicast packet.
public enum NearbyKind: String, Sendable {
    case pair, temporary, transfer, offer
    var query: [UInt8]? {
        guard self == .transfer || self == .offer else { return nil }
        return Array("CONFLUX/1 FIND \(rawValue)".utf8)
    }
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
        bytes.elementsEqual(kind.packet) && isNeighbor(from, on: nets)
    }

    static func isNeighbor(_ ip: UInt32, on nets: [Self]) -> Bool {
        guard isPrivate(ip), !nets.contains(where: { $0.address == ip }) else { return false }
        return nets.contains {
            let base = $0.address & $0.mask
            return $0.mask != 0 && base == (ip & $0.mask) && ip != base && ip != (base | ~$0.mask)
        }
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
        let responder = kind.query == nil ? -1 : Self.boundSocket()
        if responder >= 0 { timer.setCancelHandler { close(responder) } }
        timer.schedule(deadline: .now(), repeating: 1, leeway: .milliseconds(80))
        timer.setEventHandler {
            guard DispatchTime.now() < end else { return }
            if responder >= 0 { Self.answer(responder, kind: kind) }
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

    private static func boundSocket() -> Int32 {
        let fd = socket(AF_INET, SOCK_DGRAM, 0)
        guard fd >= 0 else { return -1 }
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
        guard result == 0 else {
            close(fd)
            return -1
        }
        return fd
    }

    private static func direct(_ fd: Int32, _ bytes: [UInt8], to ip: UInt32) {
        var target = sockaddr_in()
        target.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        target.sin_family = sa_family_t(AF_INET)
        target.sin_addr = in_addr(s_addr: ip)
        target.sin_port = port
        _ = withUnsafePointer(to: &target) { addr in
            addr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                sendto(fd, bytes, bytes.count, MSG_DONTWAIT, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
    }

    // At most one small reply per announcement tick. Never answer a different
    // role, send to a supplied address or advertise an item name.
    private static func answer(_ fd: Int32, kind: NearbyKind) {
        guard let query = kind.query else { return }
        var data = [UInt8](repeating: 0, count: 64)
        for _ in 0..<8 {
            var source = sockaddr_in()
            var size = socklen_t(MemoryLayout<sockaddr_in>.size)
            let n = withUnsafeMutablePointer(to: &source) { addr in
                addr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    recvfrom(fd, &data, 64, MSG_DONTWAIT, $0, &size)
                }
            }
            if n < 0 { return }
            let ip = source.sin_addr.s_addr
            if source.sin_port == port, data.prefix(n).elementsEqual(query),
                NearbySubnet.isNeighbor(ip, on: NearbySubnet.local())
            {
                direct(fd, kind.packet, to: ip)
                return
            }
        }
    }

    public static func find(_ kind: NearbyKind, hint: String? = nil) async -> [String] {
        await Task.detached(priority: .utility) { listen(kind, hint: hint) }.value
    }

    private static func listen(_ kind: NearbyKind, hint: String?) -> [String] {
        let nets = NearbySubnet.local()
        guard !nets.isEmpty else { return [] }
        let fd = boundSocket()
        guard fd >= 0 else { return [] }
        defer { close(fd) }
        var peer = in_addr()
        if let query = kind.query, let hint, inet_pton(AF_INET, hint, &peer) == 1,
            NearbySubnet.isNeighbor(peer.s_addr, on: nets)
        {
            direct(fd, query, to: peer.s_addr)
        }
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
