import ConfluxKit
import OSLog
import SwiftUI
import SystemConfiguration

final class DeviceManager: ObservableObject {
    enum Mode: String, CaseIterable {
        case off = "Off"
        case bluetooth = "Bluetooth"
        case usb = "USB"
        case network = "Network"
    }
    @Published private(set) var mode: Mode =
        UserDefaults.standard.bool(forKey: "followBluetooth")
        ? .bluetooth : (UserDefaults.standard.bool(forKey: "followUSB") ? .usb : .off)
    @Published private(set) var usbGroup: [USBDevice] =
        UserDefaults.standard.data(forKey: "usbGroup").flatMap {
            try? JSONDecoder().decode([USBDevice].self, from: $0)
        } ?? []
    @Published private(set) var usbLearning: USBLearning?
    @Published private(set) var usbChoices = [USBDevice]()
    private var usbFollow = USBFollow()
    private var usbGeneration = 0
    private(set) var usbWriteGuard: (() -> Bool)?
    @Published private(set) var usbEnabled = UserDefaults.standard.bool(forKey: "followUSB")
    var usbStatus: String {
        if usbLearning != nil { return "Learning USB Switch" }
        guard usbEnabled else { return "Set Up USB Follow" }
        if usbFollow.partial { return "Waiting for All USB Devices" }
        if usbFollow.checking { return "Checking USB Device…" }
        if usbFollow.waitingForMonitor { return "Waiting for Monitor" }
        switch usbFollow.state {
        case .waiting: return "Connect USB Group"
        case .ready: return "USB Follow Ready"
        case .away: return "USB Group Away"
        }
    }
    @Published private(set) var pair: BluetoothPair?
    @Published private(set) var available: [Peripheral] = []
    @Published private(set) var keyboard = saved("keyboard")
    @Published private(set) var mouse = saved("mouse")
    private static func saved(_ role: String) -> Peripheral? {
        guard let data = UserDefaults.standard.data(forKey: "peripheral." + role) else { return nil }
        return try? JSONDecoder().decode(Peripheral.self, from: data)
    }
    func choose(_ device: Peripheral) {
        resetQueue?()
        confirmation?.cancel()
        following = BluetoothFollow()
        remember(device)
        sample()
    }
    private func remember(_ device: Peripheral) {
        if device.keyboard { keyboard = device } else { mouse = device }
        UserDefaults.standard.set(
            try? JSONEncoder().encode(device),
            forKey: "peripheral." + (device.keyboard ? "keyboard" : "mouse"))
    }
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
    var monitorBusy: (() -> Bool)?
    var standardReady: (() -> Bool)?
    var arrivalOnly = false
    var host: String {
        (SCDynamicStoreCopyLocalHostName(nil) as String?).map { $0 + ".local" } ?? "Mac IP address"
    }
    private var observer: BluetoothObserver?
    private let log = Logger(subsystem: "local.conflux.monitor", category: "Bluetooth")
    private var check: DispatchSourceTimer?
    private var confirmation: DispatchWorkItem?
    private var asleep = false
    private let server = SharingServer()
    private var switched = false

    init() {
        if mode != .usb || usbGroup.isEmpty { usbEnabled = false }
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
        usbChoices = []
        usbEnabled = false
        UserDefaults.standard.set(false, forKey: "followUSB")
        UserDefaults.standard.set(new == .bluetooth, forKey: "followBluetooth")
        restart()
    }

    func sleep() {
        asleep = true
        usbGeneration += 1
        usbLearning = nil
        usbFollow = USBFollow()
        check?.cancel()
        check = nil
        observer = nil
        confirmation?.cancel()
        stopListening()
    }

    func restart() {
        asleep = false
        usbGeneration += 1
        check?.cancel()
        check = nil
        observer = nil
        confirmation?.cancel()
        following = BluetoothFollow()
        usbLearning = nil
        usbFollow = USBFollow()
        if mode == .usb, usbEnabled { startUSBCheck() }
        if mode == .bluetooth {
            log.info("Bluetooth follow enabled")
            observer = BluetoothObserver { [weak self] in self?.sample() }
            // Reconcile missed IOKit notifications without polling the monitor.
            let timer = DispatchSource.makeTimerSource(queue: .main)
            timer.schedule(deadline: .now() + 2, repeating: 2, leeway: .milliseconds(150))
            timer.setEventHandler { [weak self] in self?.sample() }
            check = timer
            timer.resume()
            sample()
        } else {
            log.info("Bluetooth follow disabled")
        }
    }

    func learnUSB() {
        guard mode == .usb, !asleep, !usbEnabled else { return }
        message = nil
        usbChoices = []
        guard let devices = USBDevice.available(), !devices.isEmpty else {
            message = "No USB devices found. Connect the switch to this Mac and retry."
            return
        }
        usbLearning = USBLearning(devices: devices, at: ProcessInfo.processInfo.systemUptime)
        startUSBCheck()
    }

    func enableUSB() {
        let group = usbChoices.isEmpty ? usbGroup : usbChoices
        guard mode == .usb, !asleep, usbLearning == nil, !group.isEmpty else { return }
        guard let devices = USBDevice.available(),
            Set(group.map(\.id)).isSubset(of: devices.map(\.id))
        else {
            message = "Reconnect the group to the same USB ports."
            return
        }
        usbGroup = group
        usbChoices = []
        usbEnabled = true
        message = nil
        UserDefaults.standard.set(try? JSONEncoder().encode(group), forKey: "usbGroup")
        UserDefaults.standard.set(true, forKey: "followUSB")
        restart()
    }

    func stopUSB(forget: Bool = false) {
        guard mode == .usb else { return }
        resetQueue?()
        usbEnabled = false
        UserDefaults.standard.set(false, forKey: "followUSB")
        if forget {
            usbGroup = []
            UserDefaults.standard.removeObject(forKey: "usbGroup")
        }
        usbChoices = []
        message = nil
        restart()
    }

    private func startUSBCheck() {
        // Only read local IOKit metadata, never poll the display. Limit the
        // faster learning interval to one minute after an explicit request.
        check?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(
            deadline: .now(), repeating: usbLearning == nil ? 1 : 0.5, leeway: .milliseconds(80))
        timer.setEventHandler { [weak self] in self?.sampleUSB() }
        check = timer
        timer.resume()
    }

    private func sampleUSB() {
        guard mode == .usb, !asleep else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let devices = USBDevice.available()
        if var learning = usbLearning {
            if let result = learning.sample(devices, at: now) {
                check?.cancel()
                check = nil
                usbLearning = nil
                usbChoices = result
                if result.isEmpty { message = "No complete switch detected. Try again." }
            } else if learning != usbLearning {
                usbLearning = learning
            }
            return
        }
        guard usbEnabled else { return }
        let previous = usbStatus
        let ready = activeMode?() == .single || standardReady?() == true
        let source = usbFollow.update(
            group: usbGroup, devices: ready ? devices : nil, at: now,
            arrivalOnly: arrivalOnly, monitorBusy: monitorBusy?() == true)
        if usbStatus != previous { objectWillChange.send() }
        guard let source, let devices else { return }
        // The workspace captures this guard synchronously and checks it on
        // the main queue before each screen. Manual requests stay independent.
        let expected = devices.map(\.id)
        let generation = usbGeneration
        usbWriteGuard = { [weak self] in
            guard let self, self.usbGeneration == generation, self.usbEnabled,
                self.mode == .usb, !self.asleep, let current = USBDevice.available()
            else { return false }
            return current.map(\.id) == expected
        }
        defer { usbWriteGuard = nil }
        request?(source)
    }

    func sample() {
        guard !asleep else { return }
        let detected = BluetoothPair.available()
        if let detected, detected != available {
            available = detected
            for isKeyboard in [true, false] {
                let candidates = detected.filter { $0.keyboard == isKeyboard }
                if candidates.count == 1, (isKeyboard ? keyboard : mouse) == nil {
                    remember(candidates[0])
                }
            }
        }
        let current = detected.flatMap { BluetoothPair.match($0, keyboard: keyboard, mouse: mouse) }
        if current != pair { pair = current }
        guard mode == .bluetooth else { return }
        let previous = following
        var next = previous
        let target = next.update(current, at: ProcessInfo.processInfo.systemUptime, arrivalOnly: arrivalOnly)
        if next != previous {
            following = next
            log.info(
                "Keyboard on Mac: \(current?.keyboard == true), mouse on Mac: \(current?.mouse == true), ready: \(next.ready), waiting for second: \(next.waitingForSecond), checking departure: \(next.awaitingConfirmation)"
            )
        }
        if following.awaitingConfirmation && !previous.awaitingConfirmation {
            confirmation?.cancel()
            let item = DispatchWorkItem { [weak self] in self?.sample() }
            confirmation = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.05, execute: item)
        }
        if let target {
            if activeMode?() == .single || standardReady?() == true {
                log.info("Bluetooth requested \(target.name, privacy: .public)")
                request?(target)
            } else {
                log.info("Bluetooth request skipped outside Single mode")
                following = BluetoothFollow()
            }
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
