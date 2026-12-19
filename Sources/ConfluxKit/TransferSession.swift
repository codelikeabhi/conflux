import AppKit
import CryptoKit
import Network

struct TransferOffer: Equatable {
    let name: String
    let size: Int
    static let maxFile = 256 << 20
    static let maxName = 128

    var valid: Bool {
        if name.isEmpty { return (1...TextClipboard.limit).contains(size) }
        guard (0...Self.maxFile).contains(size), name.utf8.count <= Self.maxName,
            name.first != ".", name.first != " ", name.last != " ", name.last != ".",
            name.unicodeScalars.allSatisfy({
                switch $0.properties.generalCategory {
                case .lowercaseLetter, .uppercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
                    .decimalNumber:
                    return true
                default: return " -_.,()+[]".unicodeScalars.contains($0)
                }
            })
        else { return false }
        let stem = String(name.prefix { $0 != "." }).trimmingCharacters(in: .whitespaces).uppercased()
        if ["CON", "PRN", "AUX", "NUL"].contains(stem) { return false }
        return
            !(stem.count == 4 && (stem.hasPrefix("COM") || stem.hasPrefix("LPT"))
            && "0123456789".contains(stem.last!))
    }

    var header: Data {
        let n = name.utf8.count
        return Data((name.isEmpty ? "TEXT" : "FILE").utf8) + Data(Wire.long(size)) + Data([0, UInt8(n)])
            + Data(name.utf8)
    }

    static func decode(_ header: Data, name: Data) -> TransferOffer? {
        guard header.count == 10, name.count <= maxName,
            header.suffix(2).reduce(0, { $0 << 8 | Int($1) }) == name.count,
            header.starts(with: (name.isEmpty ? "TEXT" : "FILE").utf8),
            let title = String(data: name, encoding: .utf8)
        else { return nil }
        let item = TransferOffer(
            name: title, size: header.dropFirst(4).prefix(4).reduce(0) { $0 << 8 | Int($1) })
        return item.valid ? item : nil
    }
}

// Keep incomplete items private. A hard link publishes the completed content
// in one operation that cannot replace a pre-existing file or symlink.
final class TransferDestination {
    private let temp: URL
    let destination: URL
    private let file: FileHandle
    private var remaining: Int

    init(folder: URL, item: TransferOffer) throws {
        guard item.valid, !item.name.isEmpty, folder.isFileURL,
            try folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]).isDirectory == true,
            try folder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true
        else { throw MonitorError("Choose an existing local folder.") }
        destination = folder.appendingPathComponent(item.name)
        var info = stat()
        guard lstat(destination.path, &info) == -1, errno == ENOENT else {
            throw MonitorError("Name unavailable. No file replaced.")
        }
        temp = folder.appendingPathComponent(".conflux-\(UUID().uuidString).part")
        let fd = Darwin.open(temp.path, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw MonitorError("Check folder access and free space.") }
        file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        remaining = item.size
    }

    deinit { _ = Darwin.unlink(temp.path) }

    func write(_ chunk: Data) throws {
        guard chunk.count <= remaining else { throw MonitorError("File too large.") }
        try file.write(contentsOf: chunk)
        remaining -= chunk.count
    }

    func commit() throws {
        guard remaining == 0 else { throw MonitorError("Incomplete file.") }
        let quarantine =
            "0081;" + String(Int(Date().timeIntervalSince1970), radix: 16) + ";Conflux;" + UUID().uuidString
        let ok = quarantine.withCString {
            fsetxattr(file.fileDescriptor, "com.apple.quarantine", $0, strlen($0), 0, 0)
        }
        guard ok == 0 else { throw MonitorError("Choose a folder that supports macOS quarantine.") }
        try file.close()
        guard Darwin.link(temp.path, destination.path) == 0 else {
            throw MonitorError("Can’t save safely. Check the name and destination.")
        }
    }
}

/// A one-shot TLS 1.3 transfer. Call on the main queue. Only the active
/// connection can publish state. No long-lived identity or pairing is used.
public final class TransferSession: ObservableObject {
    public enum Stage { case idle, listening, connecting, compare, approve, moving, finished, failed }
    @Published public private(set) var stage: Stage = .idle
    @Published public private(set) var message = ""
    @Published public private(set) var progress = 0.0
    public private(set) var code = ""
    public private(set) var receiving = false
    public var name: String { item?.name ?? "" }
    public var size: Int { item?.size ?? 0 }
    public var folderName: String { folder?.lastPathComponent ?? "Downloads" }
    public var allowClipboard: () -> Bool = { true }
    private let pasteboard: () -> NSPasteboard
    private var item: TransferOffer?
    private var folder: URL?
    private var listener: NWListener?
    private var peer: NWConnection?
    private var timeout: DispatchWorkItem?
    private var attempt: UUID?
    private var peerPin: String?
    private var source: FileHandle?
    private var text: Data?
    private var sink: TransferDestination?
    private var target: TextClipboard?
    private var offset = 0
    private var received: String?
    private let port: NWEndpoint.Port = 24803
    private let beacon = NearbyBeacon()
    var listeningPort: NWEndpoint.Port? { listener?.port }
    var testPort: NWEndpoint.Port?  // .any and custom ports are loopback only

    public init(pasteboard: @escaping () -> NSPasteboard = { .general }) { self.pasteboard = pasteboard }
    /// Passing nil hosts the session. The joining peer supplies the host's address.
    public func receive(in folder: URL? = nil, from host: String? = nil) {
        guard stage == .idle else { return }
        receiving = true
        self.folder = folder ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        begin(host)
    }

    public func sendFile(_ file: URL, to host: String?) {
        guard stage == .idle else { return }
        let fd = Darwin.open(file.path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else {
            fail("Can’t open that file.")
            return
        }
        source = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else {
            fail("Choose a regular file.")
            return
        }
        let offer = TransferOffer(
            name: file.lastPathComponent.precomposedStringWithCanonicalMapping, size: Int(info.st_size))
        guard offer.valid else {
            fail("Choose a file up to 256 MiB with a simple name.")
            return
        }
        item = offer
        begin(host)
    }

    public func sendClipboard(to host: String?) {
        guard stage == .idle else { return }
        guard allowClipboard() else {
            fail("Pause Clipboard Sync before sending text once.")
            return
        }
        let board = pasteboard()
        let count = board.changeCount
        guard let types = board.types, types.contains(.string),
            TextClipboard.excluded.isDisjoint(with: types.map(\.rawValue)),
            let items = board.pasteboardItems, items.count == 1,
            let data = items[0].data(forType: .string), TextClipboard.valid(data), board.changeCount == count
        else {
            fail("Copy unprotected plain text up to 64 KiB first.")
            return
        }
        item = TransferOffer(name: "", size: data.count)
        text = data
        begin(host)
    }

    private func begin(_ host: String?) {
        do {
            if let host, !ClipboardSync.validHost(host) {
                throw MonitorError("Check the local network address.")
            }
            let identity = try ClipboardPairing.oneTimeIdentity()
            let own = identity.fingerprint
            let id = UUID()
            attempt = id
            let parameters = try SharingServer.localTLS(identity) { [weak self] pin in
                guard let self, self.attempt == id, self.peer != nil, self.peerPin == nil, pin != own else {
                    return false
                }
                self.peerPin = pin
                return true
            }
            arm(180)
            if let host {
                stage = .connecting
                connect(
                    NWConnection(host: NWEndpoint.Host(host), port: testPort ?? port, using: parameters),
                    own: own)
            } else {
                if testPort == .any {
                    parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
                }
                let server = try NWListener(using: parameters, on: testPort ?? port)
                listener = server
                stage = .connecting
                server.stateUpdateHandler = { [weak self, weak server] state in
                    guard let self, let server, self.listener === server else { return }
                    switch state {
                    case .ready:
                        if self.testPort == nil { self.beacon.start(self.receiving ? .transfer : .offer) }
                        self.stage = .listening
                    case .failed: self.fail("Check Local Network and TCP 24803.")
                    default: break
                    }
                }
                server.newConnectionHandler = { [weak self, weak server] client in
                    guard let self, let server, self.listener === server, self.peer == nil else {
                        client.cancel()
                        return
                    }
                    self.beacon.stop()
                    self.stage = .connecting
                    self.connect(client, own: own)
                }
                server.start(queue: .main)
            }
        } catch { fail("Couldn’t start. Check the address and Local Network.") }
    }

    private func connect(_ connection: NWConnection, own: String) {
        arm(12)
        peer = connection
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            guard let self, let connection, self.peer === connection else { return }
            switch state {
            case .ready:
                guard Self.local(connection.currentPath?.remoteEndpoint ?? connection.endpoint) else {
                    self.fail("Choose a computer on the same local network.")
                    return
                }
                guard let pin = self.peerPin else {
                    self.fail("Missing certificate.")
                    return
                }
                let ids = self.receiving ? own + "|" + pin : pin + "|" + own
                let digest = SHA256.hash(data: Data(("Conflux Transfer 1|" + ids).utf8))
                self.code = digest.prefix(12).map { String(format: "%02X", $0) }.joined()
                // Bind the opener to the joining peer's role. The comparison
                // code stays in receiver/sender order regardless of who hosts.
                if self.listener != nil {
                    self.expect(self.receiving ? "XFR1" : "GET1") { s in
                        s.send(Data("RDY1".utf8)) { $0.compare() }
                    }
                } else {
                    let opening = self.receiving ? "GET1" : "XFR1"
                    self.send(Data(opening.utf8)) { s in s.expect("RDY1") { $0.compare() } }
                }
            case .waiting(.posix(.ETIMEDOUT)), .failed(.posix(.ETIMEDOUT)):
                self.fail("Timed out. Try Host Here on the other computer.")
            case .waiting(.posix(.ECONNREFUSED)), .failed(.posix(.ECONNREFUSED)):
                self.fail("Start Host Here on the other computer and check its address.")
            case .failed, .waiting, .cancelled:
                self.fail("Connection ended. Check the host and TCP 24803.")
            default: break
            }
        }
        connection.start(queue: .main)
    }

    private func compare() {
        arm(180)
        stage = .compare
        if receiving { readHeader() }
    }

    // Network.framework already limits listeners to local peers. Check the
    // resolved endpoint too, so a public address can't be used for sending.
    static func local(_ endpoint: NWEndpoint) -> Bool {
        guard case .hostPort(let host, _) = endpoint else { return false }
        switch host {
        case .ipv4(let ip):
            return ip.isLoopback || ip.isLinkLocal
                || NearbySubnet.isPrivate(ip.rawValue.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
        case .ipv6(let ip):
            return ip.isLoopback || ip.isLinkLocal || ip.isUniqueLocal
        default: return false
        }
    }

    private func readHeader() {
        read(10) { session, header in
            let count = header.suffix(2).reduce(0) { $0 << 8 | Int($1) }
            guard count <= TransferOffer.maxName else {
                session.fail("Invalid name.")
                return
            }
            session.read(count) { s, name in
                guard let item = TransferOffer.decode(header, name: name) else {
                    s.fail("Invalid name or size.")
                    return
                }
                s.item = item
                s.stage = .approve
            }
        }
    }

    public func confirm() {
        guard let item else { return }
        if stage == .compare && !receiving {
            guard !item.name.isEmpty || allowClipboard() else {
                fail("Clipboard Sync resumed. Start again after pausing.")
                return
            }
            stage = .moving
            message = "Waiting for approval…"
            send(item.header) { s in
                s.expect("TAKE") { s in
                    s.arm(600)
                    s.message = "Sending…"
                    s.sendChunk()
                }
            }
        } else if stage == .approve && receiving {
            do {
                if item.name.isEmpty {
                    guard allowClipboard() else {
                        fail("Pause Clipboard Sync to receive text once.")
                        return
                    }
                    target = TextClipboard(pasteboard())
                } else {
                    guard let folder else {
                        fail("Downloads folder unavailable.")
                        return
                    }
                    sink = try TransferDestination(folder: folder, item: item)
                }
                stage = .moving
                message = "Receiving…"
                arm(600)
                send(Data("TAKE".utf8)) { $0.receiveChunk() }
            } catch { fail("Can’t create this file. Check the name and folder access.") }
        }
    }

    private func sendChunk() {
        guard let item else { return }
        guard offset != 0 || !item.name.isEmpty || allowClipboard() else {
            fail("Clipboard Sync resumed. Nothing sent.")
            return
        }
        if offset == item.size {
            message = "Waiting for delivery confirmation…"
            expect("DONE") { $0.finish("Delivery confirmed.") }
            return
        }
        let n = min(65536, item.size - offset)
        guard let bytes = text ?? (try? source?.read(upToCount: n)), !bytes.isEmpty, bytes.count <= n else {
            fail("The file changed or couldn’t be read.")
            return
        }
        send(bytes) { s in
            s.advance(bytes.count, of: item.size)
            s.sendChunk()
        }
    }

    private func receiveChunk() {
        guard let item else { return }
        if offset == item.size {
            if let sink {
                do { try sink.commit() } catch {
                    fail("Couldn’t save without overwriting. Check Downloads.")
                    return
                }
            } else if !allowClipboard() || target?.apply(text ?? Data()) != true {
                fail("Clipboard changed or invalid text. Nothing copied.")
                return
            }
            let status = item.name.isEmpty ? "Copied plain text." : "Saved in " + folderName + "."
            received = status
            send(Data("DONE".utf8)) { $0.finish(status) }
            return
        }
        read(min(65536, item.size - offset)) { s, chunk in
            if let sink = s.sink {
                do { try sink.write(chunk) } catch {
                    s.fail("Couldn’t write the file.")
                    return
                }
            } else {
                s.text = chunk
            }
            s.advance(chunk.count, of: item.size)
            s.receiveChunk()
        }
    }

    private func advance(_ n: Int, of size: Int) {
        offset += n
        let step = Double(offset) / Double(size)
        if step - progress >= 0.01 || offset == size { progress = step }
    }

    private func send(_ data: Data, then: @escaping (TransferSession) -> Void) {
        guard let peer else { return }
        peer.send(
            content: data,
            completion: .contentProcessed { [weak self, weak peer] error in
                guard let self, let peer, self.peer === peer else { return }
                if error != nil {
                    self.fail("Transfer interrupted. Check the receiver.")
                    return
                }
                then(self)
            })
    }

    private func read(_ size: Int, then: @escaping (TransferSession, Data) -> Void) {
        if size == 0 {
            then(self, Data())
            return
        }
        guard let peer else { return }
        peer.receive(minimumIncompleteLength: size, maximumLength: size) {
            [weak self, weak peer] data, _, _, error in
            guard let self, let peer, self.peer === peer else { return }
            guard error == nil, let data, data.count == size else {
                self.fail("Transfer ended. Check the other computer.")
                return
            }
            then(self, data)
        }
    }

    private func expect(_ word: String, then: @escaping (TransferSession) -> Void) {
        read(4) { s, data in
            guard data == Data(word.utf8) else {
                s.fail("Unexpected transfer message.")
                return
            }
            then(s)
        }
    }

    private func arm(_ seconds: Int) {
        timeout?.cancel()
        let task = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.fail(self.stage == .connecting
                ? "Can’t connect. Try Host Here on the other computer."
                : "Transfer timed out.")
        }
        timeout = task
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(seconds), execute: task)
    }

    public func cancel() {
        beacon.stop()
        attempt = nil
        timeout?.cancel()
        timeout = nil
        listener?.cancel()
        listener = nil
        peer?.cancel()
        peer = nil
        peerPin = nil
        code = ""
        receiving = false
        source = nil
        text = nil
        sink = nil
        target = nil
        received = nil
        item = nil
        folder = nil
        offset = 0
        progress = 0
        message = ""
        stage = .idle
    }
    private func fail(_ reason: String) {
        if let received {
            finish(received + " Couldn’t notify the sender.")
            return
        }
        cancel()
        message = reason
        stage = .failed
    }
    private func finish(_ status: String) {
        cancel()
        message = status
        stage = .finished
    }
}
