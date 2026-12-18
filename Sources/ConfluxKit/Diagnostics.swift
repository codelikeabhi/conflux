import Foundation

// One pass, no polling or trial writes. A failed DDC read on one display
// doesn't hide the remaining displays. Reports omit identifiers and errors
// that could contain local information.
public struct DeskDiagnostics {
    public struct Finding {
        public let title, detail: String
        public let warning: Bool
        init(_ title: String, _ detail: String, warning: Bool = false) {
            self.title = title
            self.detail = detail
            self.warning = warning
        }
    }

    struct Probe {
        let id: Data
        let code: String?
        let input: StandardInput?
    }

    public let findings: [Finding]
    public let steps: [RecoveryStep]
    public let lgCanReturn: Bool
    public var text: String {
        (["Desk Diagnostics · macOS · Read Only"] + findings.map { "\($0.title) · \($0.detail)" })
            .joined(separator: "\n")
    }

    public static func check(standard: Bool, workspace: StandardWorkspace, defaults: UserDefaults) -> Self {
        let catalog = try? CompatibilityCatalog.load()
        let displays: Self
        if standard {
            do {
                let probes = try Monitor.exclusive {
                    try MonitorDiscovery.standardLinks().compactMap { link -> Probe? in
                        guard let id = link.standardID else { return nil }
                        return Probe(id: id, code: link.productCode, input: try? StandardInput.inspect(link))
                    }
                }
                displays = Self.standard(workspace, probes: probes, catalog: catalog)
            } catch {
                displays = Self.standard(
                    workspace, probes: [], catalog: catalog,
                    issue: (error as? MonitorError)?.description)
            }
        } else {
            do {
                displays = Self.lg(try Monitor.status(allowPairing: false), catalog: catalog)
            } catch {
                displays = Self.lg(nil, catalog: catalog, issue: (error as? MonitorError)?.description)
            }
        }
        var rows = displays.findings
        rows.insert(follow(defaults), at: min(2, rows.count))
        return Self(
            findings: rows, steps: displays.steps,
            lgCanReturn: displays.lgCanReturn)
    }

    static func lg(_ state: MonitorState?, catalog: CompatibilityCatalog?, issue: String? = nil) -> Self {
        guard let state else {
            return Self(
                findings: [
                    .init("LG 34U640B", issue ?? "Check the selected profile and USB-C cable.", warning: true)
                ],
                steps: [], lgCanReturn: false)
        }
        let level: (Int?) -> String = { $0.map { "\($0)%" } ?? "unreadable" }
        var rows = [
            Finding(
                "LG 34U640B · \(state.mode?.name ?? "Unknown layout")",
                "Brightness \(level(state.brightness)) · Contrast \(level(state.contrast))",
                warning: !state.healthy),
            Finding(
                "Input Readback Is Stale", "The LG cannot confirm which picture is visible.", warning: true),
        ]
        if state.mode != .single {
            rows.append(
                .init("Input Switching Paused", "Choose Single before requesting USB-C.", warning: true))
        } else if let last = state.lastRequest {
            rows.append(.init("Last Request", "\(last.source.name) · \(last.date.formatted())"))
        }
        rows += matches("GSM787E", catalog: catalog)
        return Self(findings: rows, steps: [], lgCanReturn: state.mode == .single)
    }

    static func standard(
        _ workspace: StandardWorkspace, probes: [Probe], catalog: CompatibilityCatalog?,
        issue: String? = nil
    ) -> Self {
        let steps = workspace.recoverySteps(probes.compactMap(\.input))
        var rows = [Finding]()
        if probes.isEmpty {
            rows.append(
                .init("Standard DDC/CI", issue ?? "Check monitor power, DDC/CI and the cable.", warning: true)
            )
        }
        for step in steps {
            let route = workspace.profiles[step.number - 1]
            let connected = probes.contains { $0.id == route.id }
            let status =
                step.state == .unreadable
                ? (connected
                    ? "Check DDC/CI or try a direct cable." : "Reconnect the original display and cable.")
                : step.detail
            rows.append(
                .init(
                    "Display \(step.number) · Mac on \(step.home)", status,
                    warning: step.state != .home && step.state != .away))
        }
        for probe in probes {
            if !workspace.profiles.contains(where: { $0.id == probe.id }) {
                if let input = probe.input {
                    rows.append(
                        .init(
                            "Unverified Display · \(input.ports.count) Inputs",
                            "Reports \(StandardInput.label(input.current)). Test both pictures.",
                            warning: true))
                } else {
                    rows.append(
                        .init(
                            "Input List Unavailable", "Enable DDC/CI and try a direct cable.", warning: true))
                }
            }
            if let code = probe.code { rows += matches(code, catalog: catalog) }
        }
        if !steps.isEmpty {
            if steps.contains(where: { $0.state == .ambiguous }) {
                rows.append(.init("Saved Setup", "Check display identities before switching.", warning: true))
            } else {
                rows.append(
                    .init(
                        "Saved Setup",
                        workspace.profiles.first?.arrivalOnly == true
                            ? "Arrival Mode · This Mac only" : "Two-way input test saved"))
            }
        }
        return Self(findings: rows, steps: steps, lgCanReturn: false)
    }

    private static func matches(_ code: String, catalog: CompatibilityCatalog?) -> [Finding] {
        guard let catalog else { return [] }
        return catalog.matches(model: code).filter { $0.edid == code }.map {
            Finding(
                "Model Match · " + $0.title,
                $0.path + "\n" + $0.results + "\nCheck your own cable and controller.")
        }
    }

    static func follow(
        _ defaults: UserDefaults, bluetooth: () -> [Peripheral]? = BluetoothPair.available,
        usb: () -> [USBDevice]? = USBDevice.available
    ) -> Finding {
        func saved<T: Decodable>(_ key: String) -> T? {
            defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
        }
        if defaults.bool(forKey: "followBluetooth") {
            guard let devices = bluetooth(),
                let pair = BluetoothPair.match(
                    devices, keyboard: saved("peripheral.keyboard"),
                    mouse: saved("peripheral.mouse"))
            else {
                return .init("Bluetooth Follow", "Check Bluetooth and reselect both devices.", warning: true)
            }
            if pair.both { return .init("Bluetooth Follow", "Keyboard and mouse connected here") }
            let detail =
                pair.neither
                ? "Neither device is here. They may be asleep."
                : (pair.keyboard
                    ? "Only the keyboard is here. Check the mouse."
                    : "Only the mouse is here. Check the keyboard.")
            return .init("Bluetooth Follow", detail, warning: true)
        }
        if defaults.bool(forKey: "followUSB") {
            guard let group: [USBDevice] = saved("usbGroup"), !group.isEmpty, let devices = usb() else {
                return .init("USB Follow", "Check the switch and relearn the USB group.", warning: true)
            }
            let connected = Set(devices.map(\.id))
            let count = group.filter { connected.contains($0.id) }.count
            return .init(
                "USB Follow",
                "\(count) of \(group.count) devices here"
                    + (count == group.count ? "" : " · Check the switch"),
                warning: count != group.count)
        }
        return .init("Device Follow", "Bluetooth and USB Follow are off.")
    }
}
