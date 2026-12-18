import AppKit
import Network

/// Only the negotiated relative pointer subset is accepted. The selected
/// local keyboard must be present before entering, and leaving ends the trip.
struct PointerDecoder {
    enum Event: Equatable {
        case send(Data), ready, active, move(Int, Int), scroll(Int, Int), button(Int, Bool), end
    }
    private var stage = 0
    private(set) var active = false
    private(set) var held = Set<Int>()
    private static let setup = [
        DeskflowProtocol.hello, Wire.packet("QINF"), Wire.packet("CIAK"), Wire.packet("CROP"),
        Wire.packet("DSOP", Wire.long(2) + Array("CLPS".utf8) + Wire.long(0))
    ]

    mutating func decode(_ body: [UInt8], connected: Bool) throws -> Event {
        let invalid = MonitorError("Unexpected pointer frame.")
        guard (4...64).contains(body.count) else { throw invalid }
        if stage < Self.setup.count {
            guard body.elementsEqual(Self.setup[stage].dropFirst(4)) else { throw invalid }
            stage += 1
            switch stage {
            case 1: return .send(Wire.packet("Synergy", [0, 1, 0, 6] + Wire.long(16) + Array("ConfluxPointer/1".utf8)))
            case 2: return .send(Wire.packet("DINF", [0,0,0,0,7,128,4,56,0,0,0,0,0,0]))
            case 5: return .ready
            default: return .send(Data())
            }
        }
        let cmd = String(decoding: body.prefix(4), as: UTF8.self)
        if cmd == "CALV", body.count == 4 { return .send(Wire.packet("CALV")) }
        if cmd == "COUT", body.count == 4 { return .end }
        guard connected else { throw invalid }
        if cmd == "CINN", body.count == 14, !active {
            active = true
            return .active
        }
        guard active else { throw invalid }
        switch cmd {
        case "DMRM", "DMWM":
            guard body.count == 8 else { throw invalid }
            let x = Int(Int16(truncatingIfNeeded: Wire.number(body[4..<6])))
            let y = Int(Int16(truncatingIfNeeded: Wire.number(body[6..<8])))
            return cmd == "DMRM" ? .move(x,y) : .scroll(x,y)
        case "DMDN", "DMUP":
            guard body.count == 5, (1...5).contains(body[4]) else { throw invalid }
            let id = Int(body[4]), down = cmd == "DMDN"
            guard down != held.contains(id) else { throw invalid }
            if down { held.insert(id) } else { held.remove(id) }
            return .button(id, down)
        default: throw invalid
        }
    }
}

public final class PointerReceiver: ObservableObject {
    @Published public private(set) var fingerprint = ""
    @Published public private(set) var running = false
    @Published public private(set) var message = ""
    public var onChange: (() -> Void)?
    private var identity: SharingIdentity?
    private var peer: NWConnection?
    private var timer: DispatchSourceTimer?
    private var decoder = PointerDecoder()
    private var connected = false
    private var ready = false
    private var lastBeat = 0.0
    private var expires = 0.0
    private var uptime: Double { ProcessInfo.processInfo.systemUptime }
    public init() {}

    public func prepare() {
        guard !running else { return }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            identity = try SharingIdentity.load(in: dir)
            fingerprint = identity?.fingerprint ?? ""
            message = ""
        } catch { stop("Couldn’t create a session identity.") }
    }

    public func start(address: String, pin: String, keyboard: Peripheral) {
        guard !running, keyboard.keyboard, let identity,
            ClipboardSync.validHost(address), SharingIdentity.normalize(pin) != nil else {
            message = "Check the sender address and fingerprint."
            return
        }
        guard CGPreflightPostEventAccess() || CGRequestPostEventAccess() else {
            message = "Allow Conflux under Accessibility, then try again."
            return
        }
        do {
            let params = try SharingServer().parameters(identity, pin: pin)
            connect(NWConnection(host: NWEndpoint.Host(address), port: 24800, using: params),
                keyboard: {
                    guard let devices = BluetoothPair.available() else { return nil }
                    let matches = devices.filter { $0.keyboard && $0.id == keyboard.id }
                    return matches.count > 1 ? nil : !matches.isEmpty
                })
        } catch { message = error.localizedDescription }
    }

    func connect(_ c: NWConnection, keyboard: @escaping () -> Bool?) {
        guard peer == nil else { return }
        peer = c
        running = true
        message = "Connecting…"
        onChange?()
        lastBeat = uptime
        expires = uptime + 1800
        c.stateUpdateHandler = { [weak self, weak c] state in
            guard let self, let c, self.peer === c else { return }
            switch state {
            case .ready: self.read(c)
            case .failed, .cancelled, .waiting: self.stop("Check the address and fingerprints.")
            default: break
            }
        }
        c.start(queue: .main)
        let tick = DispatchSource.makeTimerSource(queue: .main)
        tick.schedule(deadline: .now(), repeating: .milliseconds(500))
        tick.setEventHandler { [weak self, weak c] in
            guard let self, let c, self.peer === c else { return }
            guard self.uptime < self.expires, self.uptime - self.lastBeat < 8, let current = keyboard() else {
                self.stop("Session ended.")
                return
            }
            if current != self.connected {
                self.connected = current
                if self.ready {
                    self.send(Wire.packet("KBRD", [current ? 1 : 0]))
                    if !current && self.decoder.active { self.stop("Keyboard disconnected.") }
                }
            }
        }
        timer = tick
        tick.resume()
    }

    public func stop(_ reason: String = "") {
        let wasRunning = running
        peer?.cancel()
        peer = nil
        timer?.cancel()
        timer = nil
        for button in decoder.held { post(.button(button, false)) }
        decoder = PointerDecoder()
        connected = false
        ready = false
        identity = nil
        fingerprint = ""
        running = false
        message = reason
        if wasRunning { onChange?() }
    }

    private func send(_ frame: Data) {
        guard let peer, !frame.isEmpty else { return }
        peer.send(content: frame, completion: .contentProcessed { [weak self, weak peer] error in
            if let self, let peer, self.peer === peer, error != nil { self.stop("Sender disconnected.") }
        })
    }

    private func read(_ c: NWConnection, count: Int = 4, header: Bool = true) {
        c.receive(minimumIncompleteLength: count, maximumLength: count) {
            [weak self, weak c] data, _, end, error in
            guard let self, let c, self.peer === c else { return }
            guard let data, data.count == count, !end, error == nil else {
                self.stop("Sender disconnected.")
                return
            }
            if header {
                let size = data.reduce(0) { $0 << 8 | Int($1) }
                guard (4...64).contains(size) else { self.stop("Invalid pointer frame."); return }
                self.read(c, count: size, header: false)
                return
            }
            do {
                let event = try self.decoder.decode(Array(data), connected: self.connected)
                switch event {
                case .send(let frame):
                    if frame == Wire.packet("CALV") { self.lastBeat = self.uptime }
                    self.send(frame)
                case .ready:
                    self.ready = true
                    self.message = "Waiting for the sender"
                    self.send(Wire.packet("KBRD", [self.connected ? 1 : 0]))
                case .active: self.message = "Receiving Mouse"
                case .end: self.stop("Session ended."); return
                default: self.post(event)
                }
                self.read(c)
            } catch { self.stop("Invalid pointer frame.") }
        }
    }

    private func post(_ event: PointerDecoder.Event) {
        guard var point = CGEvent(source: nil)?.location else { return }
        let types: [(CGMouseButton?, CGEventType, CGEventType, CGEventType)] = [
            (.left, .leftMouseDown, .leftMouseUp, .leftMouseDragged),
            (.center, .otherMouseDown, .otherMouseUp, .otherMouseDragged),
            (.right, .rightMouseDown, .rightMouseUp, .rightMouseDragged),
            (CGMouseButton(rawValue: 3), .otherMouseDown, .otherMouseUp, .otherMouseDragged),
            (CGMouseButton(rawValue: 4), .otherMouseDown, .otherMouseUp, .otherMouseDragged)
        ]
        let output: CGEvent?
        switch event {
        case .move(let dx, let dy):
            point.x += CGFloat(dx)
            point.y += CGFloat(dy)
            let pressed = decoder.held.min().map { types[$0-1] }
            output = CGEvent(mouseEventSource: nil, mouseType: pressed?.3 ?? .mouseMoved,
                mouseCursorPosition: point, mouseButton: pressed?.0 ?? .left)
        case .button(let id, let down):
            let (button, press, release, _) = types[id-1]
            guard let button else { return }
            output = CGEvent(mouseEventSource: nil, mouseType: down ? press : release,
                mouseCursorPosition: point, mouseButton: button)
            output?.setIntegerValueField(.mouseEventClickState, value: 1)
        case .scroll(let x, let y):
            output = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                wheel1: Int32(y), wheel2: Int32(x), wheel3: 0)
        default: return
        }
        output?.post(tap: .cghidEventTap)
    }
}
