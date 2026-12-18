import AppKit
import ApplicationServices
import ConfluxKit
import SwiftUI

private typealias Display = WindowRestorationDisplay
private typealias Record = WindowRestorationRecord
private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

private func displays() -> [Display] {
    let screens = NSScreen.screens
    guard let top = screens.first?.frame.maxY else { return [] }
    return screens.compactMap { screen in
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        else { return nil }
        let id = number.uint32Value
        guard CGDisplayIsBuiltin(id) == 0, CGDisplayIsInMirrorSet(id) == 0,
            let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue(),
            let key = UUID(uuidString: CFUUIDCreateString(nil, uuid) as String)
        else { return nil }
        return Display(
            id: key, bounds: Display.accessibilityRect(screen.frame, primaryTop: top),
            visible: Display.accessibilityRect(screen.visibleFrame, primaryTop: top))
    }
}

// Only read geometry and eligibility attributes. Never request window titles,
// document paths, text or screenshots. Keep the exact AX object until return.
private final class DesktopWindow: WindowRestorationTarget {
    let app: NSRunningApplication
    let window: AXUIElement

    init(_ app: NSRunningApplication, _ window: AXUIElement) {
        self.app = app
        self.window = window
    }

    static func windows(_ app: NSRunningApplication) -> [DesktopWindow] {
        guard !app.isTerminated, !app.isHidden else { return [] }
        let client = AXUIElementCreateApplication(app.processIdentifier)
        var value: CFTypeRef?
        guard AXUIElementSetMessagingTimeout(client, 0.08) == .success,
            AXUIElementCopyAttributeValue(client, kAXWindowsAttribute as CFString, &value) == .success,
            let elements = value as? [AXUIElement]
        else { return [] }
        return elements.prefix(24).compactMap { window in
            guard AXUIElementSetMessagingTimeout(window, 0.08) == .success else { return nil }
            return DesktopWindow(app, window)
        }
    }

    func readFrame() -> CGRect? {
        var pid: pid_t = 0
        guard !app.isTerminated, !app.isHidden, AXUIElementGetPid(window, &pid) == .success,
            pid == app.processIdentifier
        else { return nil }
        let keys = [
            kAXRoleAttribute, kAXSubroleAttribute, kAXMinimizedAttribute,
            "AXFullScreen", kAXPositionAttribute, kAXSizeAttribute,
        ]
        var result: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(window, keys as CFArray, [], &result) == .success,
            let values = result as? [AnyObject], values.count == keys.count,
            values[0] as? String == kAXWindowRole, values[1] as? String == kAXStandardWindowSubrole,
            values[2] as? Bool == false, values[3] as? Bool == false,
            CFGetTypeID(values[4]) == AXValueGetTypeID(), CFGetTypeID(values[5]) == AXValueGetTypeID()
        else { return nil }
        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(values[4] as! AXValue, .cgPoint, &point),
            AXValueGetValue(values[5] as! AXValue, .cgSize, &size)
        else { return nil }
        return CGRect(origin: point, size: size)
    }

    private func writable(_ attribute: String) -> Bool {
        var result: DarwinBoolean = false
        return AXUIElementIsAttributeSettable(window, attribute as CFString, &result) == .success
            && result.boolValue
    }

    func apply(_ frame: CGRect, from current: CGRect, valid: () -> Bool) -> Bool {
        guard valid(), writable(kAXPositionAttribute) else { return false }
        var origin = frame.origin
        var size = frame.size
        if current.size != size {
            guard writable(kAXSizeAttribute), let value = AXValueCreate(.cgSize, &size), valid(),
                AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value) == .success,
                let actual = readFrame(), abs(actual.width - size.width) <= 1,
                abs(actual.height - size.height) <= 1
            else { return false }
        }
        guard let value = AXValueCreate(.cgPoint, &origin), valid() else { return false }
        return AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value) == .success
    }
}

final class WindowRestoration: ObservableObject {
    private static let key = "restoreExternalWindows"
    @Published private(set) var enabled = UserDefaults.standard.bool(forKey: key)
    @Published private(set) var authorized = false
    @Published private(set) var message = ""
    private var trip: RoundTrip?
    private var pending: DispatchWorkItem?
    private let queue = DispatchQueue(label: "local.conflux.windows", qos: .utility)

    final class RoundTrip {
        fileprivate var cycle: WindowRestorationCycle
        fileprivate let created = now
        fileprivate var returning = false
        fileprivate var finished = false
        fileprivate var records: [Record] = []
        fileprivate var truncated = false
        private let screens: [Display]
        private let applications: [NSRunningApplication]
        private let lock = NSLock()
        private var stopped = false

        fileprivate init(_ screens: [Display]) {
            self.screens = screens
            cycle = WindowRestorationCycle(original: screens)
            applications = NSWorkspace.shared.runningApplications.filter {
                $0.activationPolicy == .regular && $0 != NSRunningApplication.current && !$0.isHidden
            }
        }

        fileprivate func cancel() { lock.withLock { stopped = true } }
        fileprivate func valid() -> Bool { lock.withLock { !stopped } && AXIsProcessTrusted() }

        // Called on the monitor queue before any input request. The original
        // displays are immutable while screen notifications update the cycle.
        func capture() {
            guard !returning else { return }
            let deadline = now + 0.85
            for app in applications {
                guard valid(), now < deadline else {
                    truncated = true
                    return
                }
                for window in DesktopWindow.windows(app) {
                    guard records.count < 60, valid(), now < deadline else {
                        truncated = true
                        return
                    }
                    if let record = Record(target: window, displays: screens) { records.append(record) }
                }
            }
        }
    }

    func refreshPermission() {
        authorized = AXIsProcessTrusted()
        if !authorized { cancel() }
    }

    func setEnabled(_ value: Bool) {
        if !value { cancel() }
        enabled = value
        UserDefaults.standard.set(value, forKey: Self.key)
        if value {
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            authorized = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        }
    }

    func begin(returning: Bool) -> RoundTrip? {
        guard enabled else { return nil }
        refreshPermission()
        guard authorized else { return nil }
        if returning {
            guard let trip, !trip.returning, now - trip.created < 8 * 3600 else { return nil }
            trip.returning = true
            return trip
        }
        if let trip, !trip.returning { return nil }
        cancel()
        let screens = displays()
        guard !screens.isEmpty else { return nil }
        let snapshot = RoundTrip(screens)
        trip = snapshot
        message = "Remembering window positions…"
        return snapshot
    }

    func finish(_ layout: RoundTrip?, success: Bool) {
        guard let layout, layout === trip else { return }
        guard success, layout.valid() else {
            cancel()
            return
        }
        layout.cycle.update(displays(), at: now)
        if layout.returning {
            layout.finished = true
            layout.cycle.returned(at: now)
            schedule(after: 1.6)
        } else {
            message =
                layout.truncated
                ? "Saved a partial layout." : "Saved \(layout.records.count) windows in memory."
            schedule(after: 8 * 3600)
        }
    }

    func screenChanged() {
        guard let trip else { return }
        trip.cycle.update(displays(), at: now)
    }

    func cancel() {
        trip?.cancel()
        trip = nil
        pending?.cancel()
        pending = nil
        message = ""
    }

    private func schedule(after delay: TimeInterval) {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.settle() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func settle() {
        guard let trip, trip.finished, trip.valid() else {
            cancel()
            return
        }
        let screens = displays()
        switch trip.cycle.next(screens, at: now) {
        case .stop:
            cancel()
            message = "No matching display change. Layout cleared."
        case .wait: schedule(after: 0.5)
        case .restore:
            let changed = trip.cycle.changed
            let records = trip.records
            queue.async { [weak self] in
                let deadline = now + 2
                func valid() -> Bool {
                    guard now < deadline, trip.valid() else { return false }
                    return DispatchQueue.main.sync {
                        displays() == screens && NSEvent.pressedMouseButtons == 0
                    }
                }
                var count = 0
                var skipped = trip.truncated
                for record in records {
                    guard valid() else {
                        skipped = true
                        break
                    }
                    switch record.restore(on: screens, changed: changed, valid: valid) {
                    case .restored: count += 1
                    case .skipped: skipped = true
                    case .unchanged: break
                    }
                }
                let summary = "Restored \(count) windows." + (skipped ? " Some skipped." : "")
                DispatchQueue.main.async { [weak self] in
                    guard let self, trip === self.trip else { return }
                    self.cancel()
                    self.message = summary
                }
            }
        }
    }
}

struct WindowRestorationPane: View {
    @ObservedObject var windows: WindowRestoration

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: Binding(get: { windows.enabled }, set: windows.setEnabled)) {
                HStack {
                    Text("Restore on Return").fontWeight(.semibold)
                    Spacer()
                }
            }.toggleStyle(.switch)
            Text("Put open windows back on their external displays after Conflux switches away and back.")
            if windows.enabled && !windows.authorized {
                Text("Allow Conflux in System Settings → Privacy & Security → Accessibility.")
                Button("Check Permission") { windows.refreshPermission() }
            } else {
                Text("Requires Accessibility access. Layouts stay in memory until return, sleep or expiry.")
                    .foregroundStyle(.secondary)
                if !windows.message.isEmpty { Text(windows.message).fontWeight(.medium) }
            }
        }
        .font(.system(size: 13))
        .onAppear { windows.refreshPermission() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) {
            _ in
            windows.refreshPermission()
        }
    }
}
