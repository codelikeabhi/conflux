import CryptoKit
import Foundation
import Network

/// First contact is isolated from transport. Only fixed pairing frames are
/// accepted here. A fresh connection with both pins is required to sync text.
public final class ClipboardPairing: ObservableObject {
    @Published public private(set) var active = false
    @Published public private(set) var code = ""
    @Published public private(set) var confirmed = false
    @Published public private(set) var error = ""
    public private(set) var joining: String?
    public private(set) var temporary = false
    private var temporaryIdentity: SharingIdentity?
    private var syncPort: NWEndpoint.Port = 24801
    private var hello: String { temporary ? "TEMP" : "PAIR" }
    private var approval: String { temporary ? "ONCE" : "SAVE" }
    private var completion: String { temporary ? "OK30" : "DONE" }
    private var attempt: UUID?
    private let beacon = NearbyBeacon()
    private var peerPin: String?
    var port: NWEndpoint.Port? { server?.port }
    private var server: NWListener?
    private var peer: NWConnection?
    private var timeout: DispatchWorkItem?
    private var accepted = false
    private let sync: ClipboardSync

    public init(sync: ClipboardSync) { self.sync = sync }

    static func comparison(host: String, client: String) -> String {
        let bytes = Data(("Conflux Clipboard 1|" + host + "|" + client).utf8)
        return SHA256.hash(data: bytes).prefix(12).map { String(format: "%02X", $0) }.joined()
    }

    // Reuse the system certificate generator without creating a persistent
    // identity for a one-time connection.
    static func oneTimeIdentity() throws -> SharingIdentity {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        return try SharingIdentity.load(in: directory)
    }

    public func start(joining address: String? = nil, temporary: Bool = false) {
        guard !active, !sync.paired, sync.state == .off, !sync.suspended else { return }
        do {
            let identity = try temporary ? Self.oneTimeIdentity() : SharingIdentity.load()
            try start(identity: identity, port: 24802, joining: address, temporary: temporary)
        } catch {
            cancel("Couldn’t start pairing. Check the address and Local Network.")
        }
    }

    func start(
        identity: SharingIdentity, port: NWEndpoint.Port, joining address: String? = nil,
        temporary: Bool = false, syncPort: NWEndpoint.Port = 24801
    ) throws {
        guard !active, !sync.paired, sync.state == .off else { throw MonitorError("Already paired or busy.") }
        if let address, !ClipboardSync.validHost(address) { throw MonitorError("Check the host address.") }
        let id = UUID()
        attempt = id
        let parameters = try SharingServer.localTLS(identity) { [weak self] pin in
            guard let self, self.attempt == id, self.active, self.peer != nil, self.peerPin == nil,
                pin != identity.fingerprint
            else { return false }
            self.peerPin = pin
            return true
        }
        joining = address
        self.temporary = temporary
        self.syncPort = syncPort
        temporaryIdentity = temporary ? identity : nil
        error = ""
        if let address {
            active = true
            connect(
                NWConnection(host: NWEndpoint.Host(address), port: port, using: parameters),
                ownPin: identity.fingerprint)
        } else {
            if port == .any {
                parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
            }
            let listener = try NWListener(using: parameters, on: port)
            server = listener
            active = true
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                guard let self, let listener, self.server === listener else { return }
                if case .ready = state, port == 24802 { self.beacon.start(temporary ? .temporary : .pair) }
                if case .failed = state { self.cancel("Check Local Network and TCP 24802.") }
            }
            listener.newConnectionHandler = { [weak self, weak listener] connection in
                guard let self, let listener, self.server === listener, self.peer == nil else {
                    connection.cancel()
                    return
                }
                self.beacon.stop()
                self.connect(connection, ownPin: identity.fingerprint)
            }
            listener.start(queue: .main)
        }
        let task = DispatchWorkItem { [weak self] in self?.cancel("Pairing expired. Try again.") }
        timeout = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 180, execute: task)
    }

    private func connect(_ connection: NWConnection, ownPin: String) {
        peer = connection
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            guard let self, let connection, self.peer === connection else { return }
            switch state {
            case .ready:
                guard let pin = self.peerPin else {
                    self.cancel("Missing certificate.")
                    return
                }
                if self.joining != nil {
                    self.send(self.hello, to: connection)
                    self.code = Self.comparison(host: pin, client: ownPin)
                    self.expect(self.completion, from: connection) { [weak self] in
                        guard let self, self.confirmed, let host = self.joining else {
                            self?.cancel("Unexpected confirmation.")
                            return
                        }
                        self.approved(pin: pin, host: host)
                    }
                } else {
                    self.expect(self.hello, from: connection) { [weak self, weak connection] in
                        guard let self, let connection else { return }
                        self.code = Self.comparison(host: ownPin, client: pin)
                        self.expect(self.approval, from: connection) { [weak self] in
                            self?.accepted = true
                            self?.finish()
                        }
                    }
                }
            case .failed, .cancelled, .waiting: self.cancel("Check the host address and TCP 24802.")
            default: break
            }
        }
        connection.start(queue: .main)
    }

    private func expect(_ value: String, from connection: NWConnection, then: @escaping () -> Void) {
        connection.receive(minimumIncompleteLength: 4, maximumLength: 4) {
            [weak self, weak connection] data, _, _, error in
            guard let self, let connection, self.peer === connection else { return }
            guard error == nil, data == Data(value.utf8) else {
                self.cancel("Pairing stopped. Choose the same duration on both computers.")
                return
            }
            then()
        }
    }

    private func send(_ value: String, to connection: NWConnection, then: @escaping () -> Void = {}) {
        connection.send(
            content: Data(value.utf8),
            completion: .contentProcessed {
                [weak self, weak connection] error in
                guard let self, let connection, self.peer === connection else { return }
                guard error == nil else {
                    self.cancel("Pairing interrupted.")
                    return
                }
                then()
            })
    }

    public func confirm() {
        guard active, !code.isEmpty, !confirmed, let peer else { return }
        confirmed = true
        if joining != nil { send(approval, to: peer) } else { finish() }
    }

    private func finish() {
        guard accepted, confirmed, let peer, let pin = peerPin else { return }
        send(completion, to: peer) { [weak self] in
            self?.approved(pin: pin, host: nil)
        }
    }

    private func approved(pin: String, host: String?) {
        let identity = temporaryIdentity
        let port = syncPort
        cancel()
        if let identity {
            sync.startTemporary(identity: identity, pin: pin, joining: host, port: port)
        } else {
            sync.remember(pin, host: host)
        }
    }

    public func cancel(_ reason: String = "") {
        beacon.stop()
        attempt = nil
        timeout?.cancel()
        timeout = nil
        server?.cancel()
        server = nil
        peer?.cancel()
        peer = nil
        peerPin = nil
        joining = nil
        temporaryIdentity = nil
        temporary = false
        active = false
        confirmed = false
        accepted = false
        code = ""
        error = reason
    }
}
