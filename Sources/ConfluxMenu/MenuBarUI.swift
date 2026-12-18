import Combine
import ConfluxKit
import OSLog
import SwiftUI

@main
struct ConfluxMenu: App {
    @StateObject private var model = MenuModel()
    var body: some Scene {
        MenuBarExtra {
            MenuBarUI(model: model, keys: model.keys)
        } label: {
            Label("Conflux", systemImage: model.devices.window != nil ? "keyboard.fill" :
                model.error == nil ? "display.2" : "exclamationmark.triangle")
                .onAppear { model.start() }
        }
        .menuBarExtraStyle(.window)
    }
}

final class MenuModel: ObservableObject {
    @Published var snapshot: MonitorState?
    @Published var pane: MenuBarUI.Pane?

    func toggle(_ target: MenuBarUI.Pane) {
        pane = pane == target ? nil : target
    }

    @Published var busy = false
    @Published private(set) var feedback: String?
    @Published private(set) var operation: String?
    private var clearFeedback: DispatchWorkItem?
    @Published var error: String?
    let keys = KeyboardShortcutManager()
    let devices = DeviceManager()
    private var deviceChanges: AnyCancellable?
    private var queuedSource: InputSourceManager?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var sleeping = false
    private var pending: DispatchWorkItem?
    private var lastRefresh = Date.distantPast
    private let queue = DispatchQueue(label: "local.conflux.io", qos: .userInitiated)
    private let log = Logger(subsystem: "local.conflux.monitor", category: "Menu")

    init() {
        keys.invoke = { [weak self] action in self?.invoke(action) }
        deviceChanges = devices.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }
        devices.activeMode = { [weak self] in self?.snapshot?.mode }
        devices.resetQueue = { [weak self] in self?.queuedSource = nil }
        devices.request = { [weak self] source in
            guard let self, !self.sleeping else { return }
            if self.busy { self.queuedSource = source }
            else { self.run(.input(source)) }
        }
    }

    func invoke(_ action: Action) {
        if devices.window != nil {
            if action == .input(.usbC) { devices.stopSending() }
        } else if action == .input(.hdmi1), devices.listening {
            guard !busy, devices.status == .connected, snapshot?.mode != nil else {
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

    func start() {
        guard observers.isEmpty else { return }
        devices.restart()
        let ws = NSWorkspace.shared.notificationCenter
        func observe(_ center: NotificationCenter, _ name: Notification.Name, sleep: Bool) {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                guard let self else { return }
                if name != NSApplication.didChangeScreenParametersNotification, self.sleeping != sleep {
                    self.sleeping = sleep
                    if sleep {
                        self.queuedSource = nil
                        self.devices.sleep()
                    } else {
                        self.devices.restart()
                    }
                }
                self.pending?.cancel()
                if self.sleeping {
                    self.snapshot = nil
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
                self?.devices.stopSending()
            }
            observers.append((center, token))
        }
        log.info("Started with \(self.keys.selected.count) shortcut preferences")
        run()
    }

    func opened() {
        start()
        if Date().timeIntervalSince(lastRefresh) > 4 { run() }
    }

    func run(_ action: Action? = nil) {
        guard !busy, !sleeping else { return }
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
        queue.async { [self] in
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
                    self.error = error.localizedDescription
                }
                do {
                    if let reply = try result.get(), self.error == nil {
                        if case .input(let source) = action {
                            self.feedback = "\(source.name) requested · Input unverified"
                        } else {
                            self.feedback = reply
                        }
                        let clear = DispatchWorkItem { [weak self] in self?.feedback = nil }
                        self.clearFeedback = clear
                        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: clear)
                    }
                } catch { self.error = error.localizedDescription }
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
}

struct MenuBarUI: View {
    @ObservedObject var model: MenuModel
    @ObservedObject var keys: KeyboardShortcutManager
    @Environment(\.colorScheme) private var scheme
    enum Pane { case shortcuts, devices, help }
    private var pane: Pane? { model.pane }

    private var detailColor: Color {
        Color(white: scheme == .dark ? 0.74 : 0.39)
    }
    private var mode: DisplayModeManager? { model.snapshot?.mode }
    private var status: String {
        guard let snapshot = model.snapshot else {
            return model.busy ? "Connecting…" : "Display unavailable"
        }
        if let operation = model.operation { return operation }
        if model.devices.listening {
            return model.devices.status == .connected ? "Linux receiver connected" : "Waiting for Linux receiver"
        }
        if keys.warning != nil { return "Check keyboard shortcuts" }
        if !snapshot.healthy { return "Incomplete DDC response" }
        if let feedback = model.feedback { return feedback }
        if model.devices.mode == .bluetooth {
            let follow = model.devices.following
            if mode != .single { return "Bluetooth follow paused" }
            if follow.ready { return "Bluetooth follow ready" }
            if follow.waitingForSecond { return "Waiting for second device" }
            if follow.awaitingConfirmation { return "Checking device switch…" }
            if follow.expectingReturn { return "Waiting for both to return" }
            return "Reconnect both devices to arm"
        }
        return "DDC connected  ·  34U640B"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.frame(height: 70)
            Divider()
            // Changing the window's intrinsic height makes MenuBarExtra recenter
            // when it shrinks. Keep the same frame and swap only the middle pane.
            ZStack {
                switch pane {
                case .shortcuts: shortcutList
                case .devices:
                    VStack(alignment: .leading, spacing: 10) {
                        paneHeader("Keyboard & mouse")
                        DevicesPane(devices: model.devices, busy: model.busy, mode: mode)
                    }
                case .help: help
                case nil:
                    if let problem = model.error {
                        errorView(problem)
                    } else if let snapshot = model.snapshot {
                        controls(snapshot)
                    } else {
                        Text(status).foregroundStyle(detailColor)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            footer.frame(height: 45)
        }
        .padding(.horizontal, 18)
        .frame(width: 356, height: 396)
        .foregroundStyle(.primary)
        .background(scheme == .dark ? Color(white: 0.135) : Color(white: 0.968))
        .controlSize(.regular)
        .onAppear { model.opened() }
        .onDisappear { model.pane = nil }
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
                Text("Refresh status").padding(.horizontal, 16).frame(height: 32)
            }.buttonStyle(PanelButton(selected: true)).disabled(model.busy)
        }.padding(.horizontal, 16)
    }

    private var header: some View {
        HStack(spacing: 11) {
            Image(systemName: "display")
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(Color.blue.gradient, in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 3) {
                Text("LG UltraWide").font(.system(size: 16, weight: .semibold))
                HStack(spacing: 6) {
                    Circle().fill(model.snapshot?.healthy == true ? Color.green : Color.orange)
                        .frame(width: 7, height: 7)
                    Text(status).font(.system(size: 12)).foregroundStyle(detailColor)
                        .lineLimit(1).minimumScaleFactor(0.9)
                }
            }
            Spacer(minLength: 0)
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
                    .buttonStyle(PanelButton())
                    .accessibilityLabel("Refresh").help("Refresh monitor readings")
                }
            }.frame(width: 30, height: 30)
        }
    }

    private var sources: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                heading("Input source")
                Spacer()
                Group {
                    switch mode {
                    case .single:
                        Text("Active input unknown")
                            .help("The LG reports the same value on USB-C and HDMI 1.")
                    case .pip: Text("Close PIP to switch")
                    case .pbp: Text("Select Single to switch")
                    case nil: Text("Refresh to check mode")
                    }
                }
                .font(.system(size: 11)).foregroundStyle(detailColor)
            }
            HStack(spacing: 10) {
                input(.usbC, device: "MacBook", icon: "laptopcomputer")
                input(.hdmi1, device: model.devices.listening ? "Linux + input" : "Linux", icon: "desktopcomputer")
                    .disabled(model.devices.listening && model.devices.status != .connected)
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
                Image(systemName: icon).font(.system(size: 19)).frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(device).font(.system(size: 13, weight: .semibold))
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
            heading("Display mode")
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
                .background(Color.primary.opacity(0.075), in: RoundedRectangle(cornerRadius: 10))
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

    private func paneHeader(_ title: String) -> some View {
        HStack {
            Text(title).font(.system(size: 15, weight: .semibold))
            Spacer()
            Button {
                model.pane = nil
            } label: {
                Text("Done").font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 11).frame(height: 27)
            }.buttonStyle(PanelButton(tile: true))
        }
    }

    private var shortcutList: some View {
        VStack(alignment: .leading, spacing: 12) {
            paneHeader("Keyboard shortcuts")
            Text("Hold Control, Option and Command with the key you choose.").font(.system(size: 12))
                .foregroundStyle(detailColor)
            Divider()
            ForEach(Shortcut.allCases) { item in
                HStack {
                    Text(item.title)
                    Spacer()
                    Text("⌃⌥⌘").foregroundStyle(detailColor)
                    Picker(
                        item.title,
                        selection: Binding(
                            get: { keys.selected[item] ?? 0 },
                            set: { keys.bind(item, to: $0) })
                    ) {
                        ForEach(KeyboardShortcutManager.keys.indices, id: \.self) { i in
                            Text(KeyboardShortcutManager.keys[i]).tag(i)
                        }
                    }.labelsHidden().frame(width: 76)
                }
            }
            if let problem = keys.warning { warning(problem) }
        }.font(.system(size: 13))
    }

    private var help: some View {
        VStack(alignment: .leading, spacing: 8) {
            paneHeader("Monitor help")
            Divider()
            heading("Linux on HDMI 1")
            Text(
                "Use 3440 × 1440 at 100 Hz for HDMI 2.1 or 50 Hz for HDMI 1.4. For PBP, choose 1720 × 1440 at 60 Hz."
            )
            heading("Picture in Picture")
            Text("Choose PIP and the second source on the monitor. Close PIP here to return to Single.")
            heading("Recover the Mac display")
            Text("Use the joystick to select Input → USB-C.")
        }
        .font(.system(size: 12))
        .fixedSize(horizontal: false, vertical: true)
    }

    private var footer: some View {
        HStack(spacing: 4) {
            footerButton("Shortcuts", icon: "keyboard", target: .shortcuts)
            footerButton("Devices", icon: "computermouse", target: .devices)
            footerButton("Help", icon: "questionmark.circle", target: .help)
            Spacer()
            Button("Quit") { NSApp.terminate(nil) }
                .buttonStyle(PanelButton(padded: true)).keyboardShortcut("q")
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(detailColor)
        .padding(.horizontal, -6)
    }

    private func footerButton(_ name: String, icon: String, target: Pane) -> some View {
        Button {
            model.toggle(target)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon)
                Text(name)
            }
        }.buttonStyle(PanelButton(selected: pane == target, padded: true))
    }
}

// The system menu button style can compress multiline labels to a single line.
struct PanelButton: ButtonStyle {
    var selected = false
    var tile = false
    var padded = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: tile ? 11 : 7, style: .continuous)
        let base = scheme == .dark ? Color(white: 0.205) : .white
        configuration.label
            .padding(padded ? 7 : 0)
            .foregroundStyle(selected ? .white : Color.primary)
            .background(
                selected ? Color(red: 0.07, green: 0.40, blue: 0.88) : tile ? base : .clear, in: shape
            )
            .overlay(
                shape.fill(
                    Color.primary.opacity(!enabled ? 0 : configuration.isPressed ? 0.14 : hovered ? 0.07 : 0))
            )
            .overlay(shape.strokeBorder(Color.primary.opacity(tile ? 0.10 : 0), lineWidth: 1))
            .contentShape(shape)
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
