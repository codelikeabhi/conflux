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
    private var attempt: UUID?
    private var peerPin: String?
    var port: NWEndpoint.Port? { server?.port }
    private var server: NWListener?
    private var peer: NWConnection?
    private var timeout: DispatchWorkItem?
    private var accepted = false
    private let sync: ClipboardSync

    public init(sync: ClipboardSync) { self.sync = sync }

    static func comparison(mac: String, linux: String) -> String {
        let bytes = Data(("Conflux Clipboard 1|" + mac + "|" + linux).utf8)
        return SHA256.hash(data: bytes).prefix(12).map { String(format: "%02X", $0) }.joined()
    }

    public func start() {
        guard !active, !sync.paired, sync.state == .off else { return }
        do { try start(identity: SharingIdentity.load(), port: 24802) }
        catch { cancel("Couldn’t start pairing. Check Local Network.") }
    }

    func start(identity: SharingIdentity, port: NWEndpoint.Port) throws {
        let id = UUID()
        attempt = id
        let parameters = try SharingServer.localTLS(identity) { [weak self] pin in
            guard let self, self.attempt == id, self.active, self.peer != nil, self.peerPin == nil,
                  pin != identity.fingerprint else { return false }
            self.peerPin = pin
            return true
        }
        if port == .any {
            parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        }
        let listener = try NWListener(using: parameters, on: port)
        server = listener
        active = true
        error = ""
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            guard let self, let listener, self.server === listener else { return }
            if case .failed = state { self.cancel("Check Local Network and TCP 24802.") }
        }
        listener.newConnectionHandler = { [weak self, weak listener] connection in
            guard let self, let listener, self.server === listener, self.peer == nil else {
                connection.cancel()
                return
            }
            self.peer = connection
            connection.stateUpdateHandler = { [weak self, weak connection] state in
                guard let self, let connection, self.peer === connection else { return }
                switch state {
                case .ready:
                    self.expect("PAIR", from: connection) { [weak self, weak connection] in
                        guard let self, let connection, let pin = self.peerPin else { return }
                        self.code = Self.comparison(mac: identity.fingerprint, linux: pin)
                        self.expect("SAVE", from: connection) { [weak self] in
                            self?.accepted = true
                            self?.finish()
                        }
                    }
                case .failed, .cancelled: self.cancel("Pairing interrupted. Try again.")
                default: break
                }
            }
            connection.start(queue: .main)
        }
        listener.start(queue: .main)
        let task = DispatchWorkItem { [weak self] in self?.cancel("Pairing expired. Try again.") }
        timeout = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 180, execute: task)
    }

    private func expect(_ value: String, from connection: NWConnection, then: @escaping () -> Void) {
        connection.receive(minimumIncompleteLength: 4, maximumLength: 4) {
            [weak self, weak connection] data, _, end, error in
            guard let self, let connection, self.peer === connection else { return }
            guard !end, error == nil, data == Data(value.utf8) else {
                self.cancel("Pairing canceled. No device saved.")
                return
            }
            then()
        }
    }

    public func confirm() {
        guard active, !code.isEmpty, !confirmed else { return }
        confirmed = true
        finish()
    }

    private func finish() {
        guard accepted, confirmed, let peer, let pin = peerPin else { return }
        peer.send(content: Data("DONE".utf8), completion: .contentProcessed {
            [weak self, weak peer] error in
            guard let self, let peer, self.peer === peer else { return }
            guard error == nil else { self.cancel("Pairing interrupted."); return }
            self.cancel()
            self.sync.remember(pin)
        })
    }

    public func cancel(_ reason: String = "") {
        attempt = nil
        timeout?.cancel()
        timeout = nil
        server?.cancel()
        server = nil
        peer?.cancel()
        peer = nil
        peerPin = nil
        active = false
        confirmed = false
        accepted = false
        code = ""
        error = reason
    }
}
