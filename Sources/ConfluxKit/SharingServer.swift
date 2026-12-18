import Foundation
import Network

// Main-queue only. Never read input from the peer or forward events until
// a local foreground window explicitly enters the authenticated session.
public final class SharingServer {
    public enum Status: Equatable {
        case stopped, waiting, connected
        case failed(String)
    }
    public private(set) var status = Status.stopped {
        didSet { if oldValue != status { onChange?(status) } }
    }
    public var onChange: ((Status) -> Void)?
    public private(set) var sending = false
    public var pointerReceiver: Bool { status == .connected && session.pointerReceiver }
    public var remoteKeyboard: Bool? { pointerReceiver ? session.remoteKeyboard : nil }
    public var onKeyboardChange: (() -> Void)?
    private var listener: NWListener?
    private var client: NWConnection?
    private var session = DeskflowProtocol()
    private var timer: DispatchSourceTimer?
    private var lastReply: TimeInterval = 0
    private var queued = 0

    public init() {}

    func parameters(_ identity: SharingIdentity, pin: String) throws -> NWParameters {
        guard let fingerprint = SharingIdentity.normalize(pin), fingerprint != identity.fingerprint
        else {
            throw MonitorError("Enter the Linux certificate’s SHA-256 fingerprint.")
        }
        return try Self.localTLS(identity) { $0 == fingerprint }
    }

    static func localTLS(_ identity: SharingIdentity, accept: @escaping (String) -> Bool) throws -> NWParameters {
        guard let local = sec_identity_create(identity.identity) else {
            throw MonitorError("Cannot load the Mac certificate.")
        }
        let tls = NWProtocolTLS.Options()
        let options = tls.securityProtocolOptions
        sec_protocol_options_set_local_identity(options, local)
        sec_protocol_options_set_min_tls_protocol_version(options, .TLSv13)
        sec_protocol_options_set_peer_authentication_required(options, true)
        sec_protocol_options_set_verify_block(
            options,
            { _, trust, complete in
                let peer = sec_trust_copy_ref(trust).takeRetainedValue()
                guard let certs = SecTrustCopyCertificateChain(peer) as? [SecCertificate],
                    let leaf = certs.first
                else {
                    complete(false)
                    return
                }
                complete(accept(SharingIdentity.digest(leaf)))
            }, .main)
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        let parameters = NWParameters(tls: tls, tcp: tcp)
        parameters.acceptLocalOnly = true
        return parameters
    }

    public func start(identity: SharingIdentity, pin: String) throws {
        try listen(NWListener(using: parameters(identity, pin: pin), on: 24800))
    }

    func listen(_ server: NWListener) throws {
        guard listener == nil else { throw MonitorError("Stop the current session first.") }
        listener = server
        server.stateUpdateHandler = { [weak self, weak server] state in
            guard let self, let server, self.listener === server else { return }
            switch state {
            case .ready: self.status = .waiting
            case .failed: self.stop("Cannot listen. Check Local Network and port 24800.")
            default: break
            }
        }
        server.newConnectionHandler = { [weak self, weak server] connection in
            guard let self, let server, self.listener === server, self.client == nil else {
                connection.cancel()
                return
            }
            self.accept(connection)
        }
        server.start(queue: .main)
    }

    private func accept(_ connection: NWConnection) {
        client = connection
        session = DeskflowProtocol()
        queued = 0
        lastReply = ProcessInfo.processInfo.systemUptime
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            guard let self, let connection, self.client === connection else { return }
            switch state {
            case .ready:
                self.send(DeskflowProtocol.hello)
                self.read(count: 4, header: true)
            case .failed, .cancelled: self.disconnect()
            default: break
            }
        }
        connection.start(queue: .main)
        let beat = DispatchSource.makeTimerSource(queue: .main)
        beat.schedule(deadline: .now() + 2, repeating: 2)
        beat.setEventHandler { [weak self, weak connection] in
            guard let self, let connection, self.client === connection else { return }
            if ProcessInfo.processInfo.systemUptime - self.lastReply > 6 {
                self.disconnect()
            } else if self.session.ready {
                self.send(Wire.packet("CALV"))
            }
        }
        timer = beat
        beat.resume()
    }

    private func read(count: Int, header: Bool) {
        guard let client else { return }
        client.receive(minimumIncompleteLength: count, maximumLength: count) {
            [weak self, weak client] data, _, end, error in
            guard let self, let client, self.client === client else { return }
            guard let data, data.count == count, error == nil, !end else {
                self.disconnect()
                return
            }
            let bytes = Array(data)
            if header {
                let length = Wire.number(bytes[...])
                guard (4...1024).contains(length) else {
                    self.disconnect()
                    return
                }
                self.read(count: length, header: false)
                return
            }
            do {
                let ready = self.session.ready
                let keyboard = self.remoteKeyboard
                let responses = try self.session.receive(bytes)
                if keyboard != self.remoteKeyboard { self.onKeyboardChange?() }
                responses.forEach(self.send)
                if bytes == Array("CALV".utf8) { self.lastReply = ProcessInfo.processInfo.systemUptime }
                if !ready && self.session.ready { self.status = .connected }
                self.read(count: 4, header: true)
            } catch { self.disconnect() }
        }
    }

    private func send(_ data: Data) {
        guard let client else { return }
        guard queued < 256 else {
            disconnect()
            return
        }
        queued += 1
        client.send(
            content: data,
            completion: .contentProcessed { [weak self, weak client] error in
                guard let self, let client, self.client === client else { return }
                self.queued -= 1
                if error != nil { self.disconnect() }
            })
    }

    private func disconnect() {
        timer?.cancel()
        timer = nil
        sending = false
        client?.cancel()
        client = nil
        if status == .connected { status = .waiting }
    }

    public func stop(_ message: String? = nil) {
        listener?.cancel()
        listener = nil
        disconnect()
        status = message.map(Status.failed) ?? .stopped
    }

    public func enter() {
        guard !sending, status == .connected else { return }
        guard !pointerReceiver || remoteKeyboard == true else { return }
        sending = true
        send(session.enter())
    }
    public func leave() {
        guard sending else { return }
        sending = false
        session.leave().forEach(send)
    }
    public func key(code: Int, symbol: Int, mask: Int, down: Bool) {
        if sending, let packet = session.key(code: code, symbol: symbol, mask: mask, down: down) {
            send(packet)
        }
    }
    public func mouseButton(_ id: Int, down: Bool) {
        if sending, let packet = session.button(id, down: down) { send(packet) }
    }
    public func move(dx: Int, dy: Int) {
        if sending { send(session.move(dx: dx, dy: dy)) }
    }
    public func scroll(dx: Int, dy: Int) {
        if sending { send(Wire.packet("DMWM", Wire.word(dx) + Wire.word(dy))) }
    }
}
