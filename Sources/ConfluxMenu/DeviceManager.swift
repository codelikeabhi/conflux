import ConfluxKit
import SwiftUI
import SystemConfiguration

final class DeviceManager: ObservableObject {
    enum Mode: String, CaseIterable {
        case off = "Off"
        case bluetooth = "Bluetooth"
        case network = "Network"
    }
    @Published private(set) var mode: Mode =
        UserDefaults.standard.bool(forKey: "followBluetooth") ? .bluetooth : .off
    @Published private(set) var pair: BluetoothPair?
    @Published private(set) var following = BluetoothFollow()
    @Published private(set) var status: SharingServer.Status = .stopped
    @Published private(set) var identity: SharingIdentity?
    @Published private(set) var listening = false
    @Published private(set) var window: LinuxWindow?
    @Published var message: String?
    @Published var pin = UserDefaults.standard.string(forKey: "receiverPin") ?? ""
    var request: ((InputSourceManager) -> Void)?
    var resetQueue: (() -> Void)?
    var activeMode: (() -> DisplayModeManager?)?
    var host: String {
        (SCDynamicStoreCopyLocalHostName(nil) as String?).map { $0 + ".local" } ?? "Mac IP address"
    }
    private var observer: BluetoothObserver?
    private var confirmation: DispatchWorkItem?
    private var asleep = false
    private let server = SharingServer()
    private var switched = false

    init() {
        server.onChange = { [weak self] status in
            guard let self else { return }
            self.status = status
            if status != .connected { self.stopSending() }
            if case .failed(let error) = status {
                self.message = error
                self.listening = false
            }
        }
    }

    func select(_ new: Mode) {
        guard new != mode else { return }
        resetQueue?()
        stopListening()
        message = nil
        mode = new
        UserDefaults.standard.set(new == .bluetooth, forKey: "followBluetooth")
        restart()
    }

    func sleep() {
        asleep = true
        observer = nil
        confirmation?.cancel()
        stopListening()
    }

    func restart() {
        asleep = false
        observer = nil
        confirmation?.cancel()
        following = BluetoothFollow()
        if mode == .bluetooth {
            observer = BluetoothObserver { [weak self] in self?.sample() }
            sample()
        }
    }

    func sample() {
        guard !asleep else { return }
        pair = BluetoothPair.connected()
        guard mode == .bluetooth else { return }
        guard observer != nil else {
            message = "Device notifications unavailable."
            return
        }
        let target = following.update(pair, at: ProcessInfo.processInfo.systemUptime)
        if following.awaitingConfirmation {
            confirmation?.cancel()
            let item = DispatchWorkItem { [weak self] in self?.sample() }
            confirmation = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.05, execute: item)
        }
        if let target {
            if activeMode?() == .single { request?(target) } else { following = BluetoothFollow() }
        }
    }

    func startListening() {
        guard mode == .network, !asleep, !listening, let digest = SharingIdentity.normalize(pin) else {
            return
        }
        message = nil
        do {
            let local = try SharingIdentity.load()
            try server.start(identity: local, pin: digest)
            identity = local
            UserDefaults.standard.set(digest, forKey: "receiverPin")
            listening = true
        } catch { message = error.localizedDescription }
    }

    func stopListening() {
        stopSending()
        server.stop()
        listening = false
    }

    func begin() {
        guard status == .connected, window == nil, let layout = activeMode?(), !asleep else { return }
        message = nil
        let screen = LinuxWindow(server: server)
        window = screen
        screen.cancel = { [weak self] in self?.stopSending() }
        NSApp.activate(ignoringOtherApps: true)
        screen.makeKeyAndOrderFront(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self, weak screen] in
            guard let self, let screen, self.window === screen else { return }
            guard screen.isKeyWindow, NSApp.isActive else {
                self.message = "Couldn’t focus the Linux window."
                self.stopSending()
                return
            }
            if layout == .single {
                self.switched = true
                self.request?(.hdmi1)
            } else {
                self.displayReady(success: true)
            }
        }
    }

    func displayReady(success: Bool) {
        guard let window else { return }
        if !success || !window.begin() {
            message = "Sharing stopped. Check display and receiver."
            stopSending()
        }
    }

    func stopSending() {
        guard let current = window else { return }
        window = nil
        current.finish()
        if switched && !asleep { request?(.usbC) }
        switched = false
    }
}
