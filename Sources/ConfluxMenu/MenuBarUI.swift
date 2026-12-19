import Combine
import ConfluxKit
import OSLog
import ServiceManagement
import SwiftUI

enum Brand {
    static let mark: NSImage? = {
        if let url = Bundle.main.url(forResource: "Mark", withExtension: "png"),
            let image = NSImage(contentsOf: url)
        {
            return image
        }
        #if SWIFT_PACKAGE
            if Bundle.main.bundleURL.pathExtension != "app" {
                return Bundle.module.url(forResource: "Conflux", withExtension: "png")
                    .flatMap(NSImage.init(contentsOf:))
            }
        #endif
        return NSImage(named: NSImage.applicationIconName)
    }()
    static let menuIcon: NSImage? = {
        guard let icon = mark?.copy() as? NSImage else { return nil }
        icon.size = NSSize(width: 20, height: 20)
        icon.isTemplate = true
        return icon
    }()
}

@main
struct ConfluxMenu: App {
    @StateObject private var model = MenuModel()
    var body: some Scene {
        MenuBarExtra {
            MenuBarUI(model: model, keys: model.keys)
                .background(MenuPanelAnchor())
        } label: {
            Group {
                if model.devices.receiver.running {
                    Image(systemName: "computermouse.fill")
                } else if model.devices.window != nil {
                    Image(systemName: "keyboard.fill")
                } else if model.clipboard.state == .syncing && !model.clipboard.paired {
                    Image(systemName: "doc.on.clipboard.fill")
                } else if model.error != nil {
                    Image(systemName: "exclamationmark.triangle")
                } else if let icon = Brand.menuIcon {
                    Image(nsImage: icon).renderingMode(.template)
                } else {
                    Image(systemName: "display.2")
                }
            }.accessibilityLabel("Conflux").onAppear { model.start() }
        }
        .menuBarExtraStyle(.window)
    }
}

final class MenuModel: ObservableObject {
    static weak var active: MenuModel?
    var shortcutReply: ((String?) -> Void)?
    @Published var standard = UserDefaults.standard.bool(forKey: "standardDDC")
    @Published var workspace = WorkspaceState()
    @Published var compatibilityOutcome: CompatibilityOutcome = .notTested
    var input: StandardInput? { workspace.input }
    var profile: StandardProfile? { workspace.profile }
    var tested: StandardProfile? { workspace.tested }
    var standardReady: Bool { standard && workspace.ready && error == nil }
    @Published var snapshot: MonitorState?
    @Published var pane: MenuBarUI.Pane?

    func toggle(_ target: MenuBarUI.Pane) {
        pane = pane == target ? nil : target
    }

    @Published var busy = false
    @Published var feedback: String?
    @Published var operation: String?
    private var clearFeedback: DispatchWorkItem?
    @Published var error: String?
    let keys = KeyboardShortcutManager()
    let windows = WindowRestoration()
    let clipboard = ClipboardSync()
    lazy var pairing = ClipboardPairing(sync: clipboard)
    private var clipboardBlocks = Set<String>()
    private func clipboardAvailability(_ key: String, blocked: Bool) {
        if blocked {
            clipboardBlocks.insert(key)
            slots.stop()
            if devices.receiver.running { devices.receiver.stop("Session ended.") }
            pairing.cancel()
            clipboard.suspend()
        } else {
            clipboardBlocks.remove(key)
            if clipboardBlocks.isEmpty { clipboard.wake() }
        }
    }
    private var clipboardChanges: AnyCancellable?
    let updates = UpdateController()
    let slots = SlotController()
    let devices = DeviceManager()
    private var deviceChanges: AnyCancellable?
    var queuedSource: InputSourceManager?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    var sleeping = false
    private var pending: DispatchWorkItem?
    var lastRefresh = Date.distantPast
    let queue = DispatchQueue(label: "local.conflux.io", qos: .userInitiated)
    private let log = Logger(subsystem: "local.conflux.monitor", category: "Menu")

    init() {
        Self.active = self
        clipboardChanges = clipboard.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }
        keys.invoke = { [weak self] key in
            guard let self, self.availableShortcuts.contains(key) else { return }
            if let action = key.action {
                self.invoke(action)
            } else if self.devices.window == nil {
                let index = key == .returnFirst ? 0 : 1
                guard self.workspace.profiles.indices.contains(index) else { return }
                self.returnScreen(self.workspace.profiles[index])
            }
        }
        deviceChanges = devices.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }
        devices.activeMode = { [weak self] in self?.snapshot?.mode }
        devices.monitorBusy = { [weak self] in self?.busy == true }
        devices.standardReady = { [weak self] in self?.standardReady == true }
        devices.arrivalOnly = standard && workspace.profiles.first?.arrivalOnly == true
        devices.resetQueue = { [weak self] in self?.queuedSource = nil }
        devices.request = { [weak self] source in
            guard let self, !self.sleeping else { return }
            if self.busy { self.queuedSource = source } else { self.run(.input(source)) }
        }
    }

    func invoke(_ action: Action) {
        if devices.window != nil {
            if action == .input(.usbC) { devices.stopSending() }
        } else if action == .input(.hdmi1), devices.listening, !devices.pointerReceiver {
            guard !busy, devices.status == .connected, snapshot?.mode != nil || standardReady else {
                pane = .devices
                return
            }
            devices.begin()
        } else if busy, action == .input(.usbC) {
            queuedSource = .usbC
        } else {
            run(action)
        }
    }

    var availableShortcuts: [Shortcut] {
        guard standard else { return [.mac, .linux, .pbp, .closePIP] }
        // Keep individual rescue keys available when one screen disappears.
        var keys: [Shortcut] = []
        if let profile { keys = profile.arrivalOnly ? [.mac] : [.mac, .linux] }
        for (route, key) in zip(workspace.profiles, [Shortcut.returnFirst, .returnSecond]) {
            if !route.arrivalOnly { keys.append(key) }
        }
        return keys
    }

    func start() {
        guard observers.isEmpty else { return }
        if CommandLine.arguments.contains("--enable-login"),
            Bundle.main.bundleURL.pathExtension == "app" {
            let login = SMAppService.mainApp
            if login.status == .notRegistered || login.status == .notFound {
                do { try login.register() }
                catch {
                    let failure = error as NSError
                    FileHandle.standardError.write(Data("Conflux login error \(failure.domain) \(failure.code): \(failure.localizedDescription)\n".utf8))
                }
            }
            let result: String
            switch login.status {
            case .enabled: result = "enabled"
            case .requiresApproval: result = "approval required"
            case .notFound: result = "app unavailable"
            case .notRegistered: result = "not registered"
            @unknown default: result = "check Login Items"
            }
            FileHandle.standardOutput.write(Data("Conflux Launch at Login: \(result)\n".utf8))
        }
        keys.configure(availableShortcuts)
        updates.schedule()
        devices.restart()
        clipboard.wake()
        let distributed = DistributedNotificationCenter.default()
        for (event, locked) in [("com.apple.screenIsLocked", true), ("com.apple.screenIsUnlocked", false)] {
            let token = distributed.addObserver(forName: .init(event), object: nil, queue: .main) {
                [weak self] _ in self?.clipboardAvailability("lock", blocked: locked)
            }
            observers.append((distributed, token))
        }
        let ws = NSWorkspace.shared.notificationCenter
        func observe(_ center: NotificationCenter, _ name: Notification.Name, sleep: Bool) {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                guard let self else { return }
                switch name {
                case NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification:
                    self.clipboardAvailability("sleep", blocked: sleep)
                case NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification:
                    self.clipboardAvailability("display", blocked: sleep)
                case NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification:
                    self.clipboardAvailability("session", blocked: sleep)
                default: break
                }
                if name != NSApplication.didChangeScreenParametersNotification, self.sleeping != sleep {
                    self.sleeping = sleep
                    if sleep {
                        self.completeShortcut("The Mac went to sleep.")
                        self.windows.cancel()
                        self.queuedSource = nil
                        self.devices.sleep()
                    } else {
                        self.devices.restart()
                    }
                }
                if name == NSApplication.didChangeScreenParametersNotification && !self.sleeping {
                    self.windows.screenChanged()
                }
                self.pending?.cancel()
                if self.sleeping {
                    self.snapshot = nil
                    self.workspace.clearReadings()
                    self.feedback = nil
                    return
                }
                let item = DispatchWorkItem { [weak self] in self?.run() }
                self.pending = item
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: item)
            }
            observers.append((center, token))
        }
        observe(ws, NSWorkspace.willSleepNotification, sleep: true)
        observe(ws, NSWorkspace.screensDidSleepNotification, sleep: true)
        observe(ws, NSWorkspace.didWakeNotification, sleep: false)
        observe(ws, NSWorkspace.screensDidWakeNotification, sleep: false)
        observe(ws, NSWorkspace.sessionDidResignActiveNotification, sleep: true)
        observe(ws, NSWorkspace.sessionDidBecomeActiveNotification, sleep: false)
        observe(.default, NSApplication.didChangeScreenParametersNotification, sleep: false)
        let center = NotificationCenter.default
        for event in [NSApplication.didResignActiveNotification, NSApplication.willTerminateNotification] {
            let token = center.addObserver(forName: event, object: nil, queue: .main) { [weak self] _ in
                // Closing the menu after arming must not cancel a pending handoff.
                if self?.devices.window != nil { self?.devices.stopSending() }
            }
            observers.append((center, token))
        }
        log.info("Started with \(self.keys.selected.count) shortcut preferences")
        run()
    }

    func opened() {
        start()
        if Date().timeIntervalSince(lastRefresh) > (standard ? 30 : 4) { run() }
    }

    func run(_ action: Action? = nil) {
        guard !busy, !sleeping else { return }
        if standard {
            if case .input(let source) = action {
                runStandard(source)
            } else if action == nil {
                runStandard()
            }
            return
        }
        busy = true
        error = nil
        clearFeedback?.cancel()
        feedback = nil
        switch action {
        case .input(let source): operation = "Requesting \(source.name)…"
        case .mode, .togglePBP, .closePIP: operation = "Changing display mode…"
        case .brightness, .contrast: operation = "Updating display…"
        case nil: operation = nil
        }
        let layout: WindowRestoration.RoundTrip?
        if case .input(let source) = action {
            layout = windows.begin(returning: source == .usbC)
        } else {
            layout = nil
        }
        queue.async { [self] in
            layout?.capture()
            let result = Result { try action.map(Monitor.perform) }
            let state = Result { try Monitor.status() }
            DispatchQueue.main.async { [self] in
                self.busy = false
                self.operation = nil
                guard !self.sleeping else { return }
                self.lastRefresh = Date()
                do {
                    self.snapshot = try state.get()
                    self.log.info("LG status complete: \(self.snapshot?.healthy == true)")
                } catch {
                    self.snapshot = nil
                    if action == nil, error is StandardDisplayDetected,
                       UserDefaults.standard.object(forKey: "standardDDC") == nil {
                        self.standard = true
                        self.queuedSource = nil
                        self.keys.configure([])
                        self.runStandard()
                        return
                    }
                    self.error = error.localizedDescription
                }
                do {
                    if let reply = try result.get(), self.error == nil {
                        if case .input(let source) = action {
                            self.feedback = "\(source.name) requested"
                        } else {
                            self.feedback = reply
                        }
                        let clear = DispatchWorkItem { [weak self] in self?.feedback = nil }
                        self.clearFeedback = clear
                        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: clear)
                    }
                } catch { self.error = error.localizedDescription }
                self.windows.finish(layout, success: self.error == nil)
                self.completeShortcut(self.error)
                if action == .input(.hdmi1) {
                    self.devices.displayReady(success: self.error == nil && self.snapshot?.mode == .single)
                }
                if let source = self.queuedSource {
                    self.queuedSource = nil
                    if self.snapshot?.mode == .single || source == .usbC {
                        self.run(.input(source))
                    }
                }
            }
        }
    }

    func useStandard(_ enabled: Bool) {
        guard !busy else { return }
        devices.select(.off)
        queuedSource = nil
        windows.cancel()
        workspace.reset()
        compatibilityOutcome = .notTested
        snapshot = nil
        pane = nil
        devices.arrivalOnly = false
        standard = enabled
        keys.configure(availableShortcuts)
        UserDefaults.standard.set(enabled, forKey: "standardDDC")
        run()
    }

}

struct MenuBarUI: View {
    @ObservedObject var model: MenuModel
    @ObservedObject var keys: KeyboardShortcutManager
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque
    enum Pane: String {
        case shortcuts = "Keyboard Shortcuts"
        case devices = "Keyboard & Mouse"
        case help = "Help & Settings"
        case compatibility = "Compatibility"
        case windows = "Restore Windows"
        case clipboard = "Clipboard Sync"
        case transfer = "Send & Receive"
        case desk = "Desk Diagnostics"
        case slots = "Switch Pair"
        case updates = "Software Updates"
        case tips = "Monitor Help & Setup"

        var nested: Bool { [.windows, .compatibility, .transfer, .desk, .slots, .updates, .tips].contains(self) }
        var subtitle: String {
            switch self {
            case .clipboard: return "Conflux  ·  Plain Text"
            case .windows, .compatibility, .transfer, .desk, .slots, .updates, .tips: return "Conflux  ·  Help & Settings"
            default: return "Conflux"
            }
        }
    }
    private var pane: Pane? { model.pane }
    @StateObject private var options = PanelOptions()
    @State private var resetTarget: Bool?
    @State private var helpTopic: HelpTopic?
    private enum HelpTopic { case recovery, timing, inset, missing }

    private var detailColor: Color {
        Color(white: scheme == .dark ? 0.84 : 0.29)
    }
    private var mode: DisplayModeManager? { model.snapshot?.mode }
    private var status: String {
        if model.devices.receiver.running { return "Mouse Receiver On" }
        if model.devices.link.armed { return "Mouse Link Ready" }
        if model.standard {
            if let operation = model.operation { return operation }
            if model.workspace.issue != nil { return "Check Displays" }
            guard let input = model.input else { return "Check DDC/CI" }
            if model.workspace.inputs.count > 1 && model.standardReady { return "\(model.workspace.inputs.count) Displays Ready" }
            if model.standardReady { return "Input  ·  " + StandardInput.label(input.current) }
            return model.tested == nil ? "Monitor Setup" : "Confirm Inputs"
        }
        guard let snapshot = model.snapshot else {
            return model.busy ? "Connecting…" : "Display Unavailable"
        }
        if let operation = model.operation { return operation }
        if model.devices.listening {
            return model.devices.status == .connected
                ? "Peer Connected" : "Waiting for Peer"
        }
        if keys.warning != nil { return "Check Keyboard Shortcuts" }
        if !snapshot.healthy { return "Incomplete DDC Response" }
        if let feedback = model.feedback { return feedback }
        if model.devices.mode == .usb {
            return mode == .single ? model.devices.usbStatus : "USB Follow Paused"
        }
        if model.devices.mode == .bluetooth {
            let follow = model.devices.following
            if mode != .single { return "Bluetooth Follow Paused" }
            if follow.ready { return "Bluetooth Follow Ready" }
            if follow.waitingForSecond { return "Waiting for Second Device" }
            if follow.awaitingConfirmation { return "Checking device switch…" }
            if follow.expectingReturn { return "Both Devices Away" }
            return "Reconnect Both Devices"
        }
        return "DDC Connected"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if let pane, resetTarget == nil {
                    PanelHeader(title: pane.rawValue, subtitle: pane.subtitle, nested: pane.nested) {
                        model.pane = pane.nested ? .help : nil
                    }
                } else { header }
            }.frame(height: 70)
            Divider()
            // Changing the window's intrinsic height makes MenuBarExtra recenter
            // when it shrinks. Keep the same frame and swap only the middle pane.
            ZStack {
                if let target = resetTarget {
                    resetConfirmation(target)
                } else {
                    content
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            footer.frame(height: 45).disabled(resetTarget != nil)
        }
        .padding(.horizontal, 18)
        .frame(width: 356, height: 396)
        .foregroundStyle(.primary)
        .background {
            if opaque {
                Color(nsColor: .windowBackgroundColor)
            } else {
                Rectangle().fill(.regularMaterial)
                    .overlay(Color(nsColor: .windowBackgroundColor).opacity(0.55))
            }
        }
        .buttonStyle(PanelButton(tile: true, padded: true))
        .modifier(PanelCorners())
        .controlSize(.regular)
        .disabled(options.list != nil)
        .allowsHitTesting(options.list == nil)
        .accessibilityHidden(options.list != nil)
        .overlay {
            if let list = options.list { PanelOptionsOverlay(options: options, list: list) }
        }
        .coordinateSpace(name: "panel")
        .environmentObject(options)
        .onChange(of: model.pane) { _ in options.list = nil }
        .onAppear { model.opened() }
        .onDisappear { model.pane = nil; resetTarget = nil; options.list = nil }
    }

    private func changeProfile(_ standard: Bool) {
        if !model.workspace.profiles.isEmpty {
            resetTarget = standard
        } else {
            model.useStandard(standard)
        }
    }

    private func resetConfirmation(_ standard: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Reset Saved Inputs?").font(.headline)
            Text("This pauses device following and clears every display’s inputs. Test them again to resume.")
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Cancel") { resetTarget = nil }
                Spacer()
                Button("Reset Inputs", role: .destructive) {
                    model.useStandard(standard)
                    resetTarget = nil
                }.disabled(model.busy)
            }
        }.font(.system(size: 13))
    }

    @ViewBuilder private var content: some View {
        switch pane {
        case .shortcuts: shortcutList
        case .clipboard:
            ClipboardPane(sync: model.clipboard, pairing: model.pairing, host: model.devices.host) {
                model.pane = .transfer
            }
        case .devices:
            DevicesPane(devices: model.devices, busy: model.busy, mode: mode, standard: model.standard)
        case .help: help
        case .tips: monitorTips
        case .transfer: TransferPane(savedHost: model.clipboard.hostAddress).padding(.vertical, 12)
        case .desk: DeskPane(model: model).padding(.vertical, 12)
        case .updates: UpdatesPane(updates: model.updates)
        case .slots: SlotPane(controller: model.slots).padding(.vertical, 12)
        case .windows:
            WindowRestorationPane(windows: model.windows)
        case .compatibility:
            CompatibilityPane(model: model).padding(.vertical, 14)
        case nil:
            if let problem = model.error {
                errorView(problem)
            } else if model.standard, model.workspace.issue != nil {
                WorkspaceRecovery(model: model)
            } else if model.standard, let input = model.input {
                StandardPane(model: model, input: input).id(input.id)
            } else if let snapshot = model.snapshot {
                controls(snapshot)
            } else {
                ProgressView().controlSize(.small).accessibilityLabel(status)
            }
        }
    }

    private func controls(_ snapshot: MonitorState) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            sources
            modes
            if snapshot.brightness != nil || snapshot.contrast != nil {
                Divider()
                VStack(spacing: 9) {
                    if let b = snapshot.brightness {
                        Level(name: "Brightness", icon: "sun.max", value: b) { model.run(.brightness($0)) }
                    }
                    if let c = snapshot.contrast {
                        Level(name: "Contrast", icon: "circle.lefthalf.filled", value: c) {
                            model.run(.contrast($0))
                        }
                    }
                }
            }
        }
        .disabled(model.busy)
    }

    private func errorView(_ problem: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle").font(.title).foregroundStyle(.orange)
            Text(problem).font(.system(size: 13)).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                model.run()
            } label: {
                Text("Try Again").padding(.horizontal, 16).frame(height: 32)
            }.buttonStyle(PanelButton(selected: true)).disabled(model.busy)
            Button(model.standard ? "Use LG 34U640B Controls" : "Set Up Another Monitor") {
                changeProfile(!model.standard)
            }.disabled(model.busy)
            if model.standard && !model.workspace.profiles.isEmpty {
                Button("Reset Input Setup") { changeProfile(true) }.disabled(model.busy)
            }
        }.padding(.horizontal, 16)
    }

    private var header: some View {
        HStack(spacing: 11) {
            if let mark = Brand.mark {
                Image(nsImage: mark).resizable().scaledToFit().frame(width: 39, height: 39)
                    .accessibilityHidden(true)
            } else {
                Image(systemName: "display.2").font(.title2).frame(width: 36, height: 38)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text("Conflux").font(
                    .system(size: 16, weight: .semibold))
                HStack(spacing: 6) {
                    Circle().fill(
                        model.snapshot?.healthy == true || model.standardReady ? Color.green : Color.orange
                    )
                    .frame(width: 7, height: 7)
                    Text(status).font(.system(size: 13, weight: .medium)).foregroundStyle(detailColor)
                        .lineLimit(1).minimumScaleFactor(0.9)
                }
            }
            Spacer(minLength: 0)
            Button {
                model.toggle(.clipboard)
            } label: {
                Image(systemName: model.clipboard.state == .off ? "doc.on.clipboard" : "doc.on.clipboard.fill")
                    .font(.system(size: 15, weight: .medium)).frame(width: 30, height: 30)
            }
            .buttonStyle(PanelButton(selected: model.clipboard.state != .off, tile: true))
            .accessibilityLabel("Clipboard Sync").accessibilityValue(model.clipboard.summary)
            .help("Clipboard Sync · " + model.clipboard.summary)
            .disabled(resetTarget != nil)
            ZStack {
                if model.busy {
                    ProgressView().controlSize(.small)
                } else {
                    Button {
                        model.run()
                    } label: {
                        Image(systemName: "arrow.clockwise").font(.system(size: 14, weight: .medium))
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(PanelButton(tile: true))
                    .accessibilityLabel("Refresh").help("Refresh monitor readings")
                }
            }.frame(width: 30, height: 30)
        }
    }

    private var sources: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                heading("Input")
                Spacer()
                Group {
                    switch mode {
                    case .single:
                        if let last = model.snapshot?.lastRequest {
                            Text("Last Request · \(last.source.name)")
                                .help("Sent \(last.date.formatted()). This LG cannot confirm which input is visible.")
                        }
                    case .pip: Text("Close PIP to switch")
                    case .pbp: Text("Select Single to switch")
                    case nil: Text("Refresh to check mode")
                    }
                }
                .font(.system(size: 12)).foregroundStyle(detailColor)
            }
            GlassGroup {
                HStack(spacing: 10) {
                    input(.usbC, device: "This Mac", icon: "laptopcomputer")
                    input(
                        .hdmi1, device: model.devices.listening && !model.devices.pointerReceiver ? "PC + Input" : "Computer 2",
                        icon: "desktopcomputer"
                    )
                    .disabled(model.devices.listening && model.devices.status != .connected)
                }
            }
            .disabled(mode != .single)
            .opacity(mode == .single ? 1 : 0.48)
        }
    }

    private func input(_ source: InputSourceManager, device: String, icon: String) -> some View {
        Button {
            model.invoke(.input(source))
        } label: {
            HStack(spacing: 11) {
                Image(systemName: icon).font(.system(size: 19)).foregroundStyle(Color.accentColor).frame(
                    width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(device).font(.system(size: 13, weight: .semibold))
                        .lineLimit(1).minimumScaleFactor(0.86)
                    Text(source.name).font(.system(size: 12)).foregroundStyle(detailColor)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 56)
        }
        .buttonStyle(PanelButton(tile: true))
        .accessibilityLabel("Switch to \(device) on \(source.name)")
    }

    private var modes: some View {
        VStack(alignment: .leading, spacing: 8) {
            heading("Layout")
            if mode == .pip {
                HStack(spacing: 10) {
                    Image(systemName: "pip").foregroundStyle(Color.blue)
                    Text("Picture in Picture").fontWeight(.medium)
                    Spacer()
                    Button {
                        model.run(.closePIP)
                    } label: {
                        Text("Close PIP").padding(.horizontal, 12).frame(height: 30)
                    }.buttonStyle(PanelButton(selected: true))
                }.font(.system(size: 13)).frame(height: 36)
            } else {
                HStack(spacing: 3) {
                    modeButton(.single, icon: "rectangle")
                    modeButton(.pbp, icon: "rectangle.split.2x1")
                }
                .padding(3)
                .background(
                    Color.primary.opacity(0.065),
                    in: RoundedRectangle(cornerRadius: PanelButton.radius + 3, style: .continuous)
                )
                .disabled(mode == nil)
            }
        }
    }

    private func modeButton(_ target: DisplayModeManager, icon: String) -> some View {
        Button {
            model.run(.mode(target))
        } label: {
            HStack(spacing: 7) {
                Image(systemName: icon)
                Text(target.name)
            }
            .font(.system(size: 13, weight: .medium))
            .frame(maxWidth: .infinity, minHeight: 31)
        }
        .buttonStyle(PanelButton(selected: mode == target))
        .accessibilityAddTraits(mode == target ? .isSelected : [])
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.system(size: 13, weight: .semibold))
    }

    private func warning(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }.font(.system(size: 12))
    }

    private var shortcutList: some View {
        VStack(alignment: .leading, spacing: 12) {
            PanelRows {
                ForEach(model.availableShortcuts) { item in
                    HStack {
                        Text(model.standard && item == .mac ? "This Mac" :
                             model.standard && item == .linux ? "Other Computer" : item.title)
                        Spacer()
                        Text("⌃⌥⌘").foregroundStyle(detailColor)
                        let current = keys.selected[item] ?? 0
                        PanelSelector(label: item.title, value: KeyboardShortcutManager.keys[current],
                            items: KeyboardShortcutManager.keys.indices.map { index in
                                PanelOption(title: KeyboardShortcutManager.keys[index], selected: index == current) {
                                    keys.bind(item, to: index)
                                }
                            }).frame(width: 76)
                    }.frame(height: 39)
                    if item != model.availableShortcuts.last { Divider() }
                }
            }
            Text("⌃ Control     ⌥ Option     ⌘ Command")
                .font(.system(size: 12)).foregroundStyle(detailColor)
                .frame(maxWidth: .infinity)
            if let problem = keys.warning { warning(problem) }
        }.font(.system(size: 13))
    }

    private var help: some View {
        VStack(spacing: 12) {
            LaunchAtLoginToggle().padding(.horizontal, 5).frame(height: 26)
            LazyVGrid(columns: [.init(.flexible()), .init(.flexible())], spacing: 8) {
                ToolButton("Send & Receive", "arrow.left.arrow.right") { model.pane = .transfer }
                ToolButton("Switch Pair", "keyboard") { model.pane = .slots }
                ToolButton("Desk Diagnostics", "stethoscope") { model.pane = .desk }
                ToolButton("Compatibility", "checklist") { model.pane = .compatibility }
                ToolButton("Restore Windows", "macwindow.on.rectangle") { model.pane = .windows }
                UpdateLink(model: model, updates: model.updates)
            }
            PanelLink(name: "Monitor Help & Setup", icon: "display") { model.pane = .tips }
        }
        .font(.system(size: 13))
    }

    private var monitorTips: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if model.standard {
                    topic(.recovery, "Return to This Mac", "Select this Mac’s input on the monitor. USB-C may appear as DisplayPort.")
                    topic(.missing, "Missing Inputs?", "Enable DDC/CI and use full screen.")
                    HStack {
                        if !model.workspace.profiles.isEmpty {
                            Button("Reset Inputs") { changeProfile(true) }
                        }
                        Button("Use LG 34U640B") { changeProfile(false) }
                    }.disabled(model.busy)
                } else {
                    topic(.recovery, "Return to This Mac", "On the LG, choose Input → USB-C.")
                    topic(
                        .timing, "HDMI Resolution",
                        "HDMI 2.1   3440 × 1440 at 100 Hz\nHDMI 1.4   3440 × 1440 at 50 Hz\nPBP           1720 × 1440 at 60 Hz"
                    )
                    topic(
                        .inset, "Picture in Picture",
                        "Start PIP on the LG. Use Close PIP in Conflux to return to Single.")
                    Divider()
                    Button("Set Up Another Monitor") { changeProfile(true) }.disabled(model.busy)
                }
            }.padding(.horizontal, 4).padding(.vertical, 16)
        }
        .font(.system(size: 13))
    }

    private func topic(_ id: HelpTopic, _ title: String, _ tip: String) -> some View {
        DisclosureGroup(
            isExpanded: Binding(
                get: { helpTopic == id },
                set: { open in
                    if open { helpTopic = id } else if helpTopic == id { helpTopic = nil }
                })
        ) {
            Text(tip).foregroundStyle(detailColor)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 3)
        } label: {
            heading(title)
        }
        .buttonStyle(.plain)
    }

    private var footer: some View {
        GlassGroup {
            HStack(spacing: 4) {
                if !model.availableShortcuts.isEmpty {
                    footerButton("Shortcuts", icon: "keyboard", target: .shortcuts)
                }
                footerButton("Devices", icon: "computermouse", target: .devices)
                footerButton("Help", icon: "questionmark.circle", target: .help)
                Spacer(minLength: 0)
                Button {
                    NSApp.terminate(nil)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "xmark.circle").accessibilityHidden(true)
                        Text("Quit")
                    }
                }
                .buttonStyle(PanelButton(padded: true)).keyboardShortcut("q")
                .help("Quit Conflux (⌘Q)")
            }
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(detailColor)
        .lineLimit(1).minimumScaleFactor(0.92)
    }

    private func footerButton(_ name: String, icon: String, target: Pane) -> some View {
        Button {
            model.toggle(target)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: icon)
                Text(name)
            }
        }.buttonStyle(PanelButton(selected: pane == target, padded: true))
    }
}

private struct PanelCorners: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        if #available(macOS 14, *) {
            content.buttonBorderShape(.roundedRectangle(radius: PanelButton.radius))
        } else {
            content.buttonBorderShape(.roundedRectangle)
        }
    }
}

struct GlassGroup<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @ViewBuilder var body: some View {
        #if compiler(>=6.2)
            if #available(macOS 26, *), !opaque {
                GlassEffectContainer(spacing: 3) { content() }
            } else {
                content()
            }
        #else
            content()
        #endif
    }
}

// Preserve multiline labels and a consistent hit area in a MenuBarExtra.
struct PanelButton: ButtonStyle {
    static let radius: CGFloat = 13
    var selected = false
    var tile = false
    var padded = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
        let base = scheme == .dark ? Color(white: 0.205) : .white
        let label = configuration.label
            .padding(.horizontal, padded ? 8 : 0).padding(.vertical, padded ? 7 : 0)
            .foregroundStyle(selected ? .white : Color(white: scheme == .dark ? 0.97 : 0.09))
            .contentShape(shape)
        Group {
            if selected {
                label.background(Color(red: 0.045, green: 0.325, blue: 0.735), in: shape)
            } else {
                #if compiler(>=6.2)
                    if #available(macOS 26, *), !opaque, tile || padded {
                        label.glassEffect(.regular.interactive(), in: shape)
                    } else {
                        label.background(tile ? base : .clear, in: shape)
                    }
                #else
                    label.background(tile ? base : .clear, in: shape)
                #endif
            }
        }
        .overlay(
            shape.fill(
                Color.primary.opacity(!enabled ? 0 : configuration.isPressed ? 0.13 : hovered ? 0.06 : 0))
        )
        .overlay(shape.strokeBorder(Color.primary.opacity(tile ? 0.09 : 0), lineWidth: 1))
        .onHover { hovered = $0 }
    }
}

private struct Level: View {
    let name: String
    let icon: String
    let value: Int
    let commit: (Int) -> Void
    @Environment(\.isEnabled) private var enabled
    @State private var edit: Double?
    private var displayed: Int { Int((edit ?? Double(value)).rounded()) }

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: icon).font(.system(size: 15)).frame(width: 18)
            Text(name).font(.system(size: 13)).frame(width: 70, alignment: .leading)
            // Continuous sliders avoid macOS drawing 101 adjacent tick marks.
            Slider(
                value: Binding(get: { edit ?? Double(value) }, set: { edit = $0 }),
                in: 0...100,
                onEditingChanged: { editing in
                    if !editing, let v = edit {
                        let target = Int(v.rounded())
                        if target == value { edit = nil } else { commit(target) }
                    }
                }
            )
            .tint(.blue)
            .accessibilityLabel(name)
            .accessibilityValue("\(displayed) percent")
            Text("\(displayed)%")
                .font(.system(size: 12, weight: .medium)).monospacedDigit()
                .frame(width: 38, alignment: .trailing)
        }
        .frame(minHeight: 24)
        // Keep the thumb at the requested level until the monitor replies.
        .task(id: enabled) {
            if enabled { edit = nil }
        }
        .onDisappear { edit = nil }
    }
}
