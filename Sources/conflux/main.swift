import ConfluxKit
import Foundation

let args = Array(CommandLine.arguments.dropFirst())
let usage = """
    conflux check [standard]
    conflux diagnostics [standard] | compatibility [QUERY]
    conflux recover [DISPLAY_NUMBER] | handback DISPLAY_NUMBER
    conflux nearby pair | temporary | transfer [KNOWN_IP] | offer [KNOWN_IP]
    conflux workspace local | other | work | personal | mixed
    conflux status | capabilities | probe | layout-probe
    conflux usb-c | hdmi-1 | single | pbp | toggle-pbp | pip-off
    conflux brightness 0…100 | contrast 0…100
    Input requests cannot confirm the visible source. Recover with Input → USB-C.
    Recovery without a display number is read only. Pause Follow before requesting a return.
    """

func inspectDesk(_ args: [String]) throws {
    guard let defaults = UserDefaults(suiteName: "local.conflux.monitor") else {
        throw MonitorError("Cannot read the saved Conflux setup.")
    }
    let standard = defaults.bool(forKey: "standardDDC") || args == ["diagnostics", "standard"]
    let workspace = StandardWorkspace.load(from: defaults)
    if args == ["diagnostics"] || args == ["diagnostics", "standard"] || args == ["recover"] {
        let checks = DeskDiagnostics.check(standard: standard, workspace: workspace, defaults: defaults)
        if args != ["recover"] {
            print(checks.text)
            return
        }
        print("Display Recovery · Read Only")
        if standard {
            if checks.steps.isEmpty { print("No verified inputs. Test both pictures in Conflux first.") }
            for step in checks.steps {
                print(step.text)
                if step.canRequest { print("Check and return · conflux recover \(step.number)") }
            }
        } else {
            print("LG 34U640B · Input readback is stale. Use Input → USB-C if needed.")
            if checks.lgCanReturn {
                print("Request USB-C · conflux recover 1")
            } else {
                print("Check your paired LG and select Single before switching.")
            }
        }
        print("Pause Follow before requesting a return. Verify the picture yourself.")
    } else if args.count == 2, ["recover", "handback"].contains(args[0]), let number = Int(args[1]),
        String(number) == args[1], number > 0
    {
        if standard {
            let screen = try workspace.recover(display: number, handBack: args[0] == "handback")
            print("Display \(number) reports \(StandardInput.label(screen.current)). Check the picture.")
        } else if args[0] == "handback" {
            throw MonitorError("Use a verified two-way standard setup for Hand Back.")
        } else if number == 1 {
            print(try Monitor.perform(.input(.usbC)))
        } else {
            throw MonitorError("The dedicated LG profile has one display. Run conflux recover.")
        }
    } else {
        throw MonitorError(usage)
    }
}

do {
    if args.first == "diagnostics" || args.first == "recover" || args.first == "handback" {
        try inspectDesk(args)
    } else if args.first == "compatibility" {
        let matches = try CompatibilityCatalog.load().search(args.dropFirst().joined(separator: " "))
        print(
            matches.isEmpty
                ? CompatibilityCatalog.noMatch
                : (matches.map(\.text) + [CompatibilityCatalog.guidance]).joined(separator: "\n\n"))
    } else if (2...3).contains(args.count), args[0] == "nearby", let kind = NearbyKind(rawValue: args[1]),
        args.count == 2 || kind == .offer || kind == .transfer
    {
        let candidates = await NearbyBeacon.find(kind, hint: args.count == 3 ? args[2] : nil)
        if candidates.isEmpty {
            print("No nearby hosts found. Check the local network or enter an address manually.")
        } else {
            print("Unverified hosts · Check the address and confirm the code on both computers.")
            for candidate in candidates { print(candidate) }
        }
    } else if args == ["check"] || args == ["check", "standard"] {
        let standard = args.count == 2
        let report = try CompatibilityReport(
            standard: standard, screens: standard ? StandardInput.all() : [],
            profiles: [], lg: standard ? nil : Monitor.status(), outcome: .notTested)
        print(report.text)
    } else if args.count == 2, args[0] == "workspace", let preset = WorkspacePreset(rawValue: args[1]) {
        guard let defaults = UserDefaults(suiteName: "local.conflux.monitor"),
            defaults.bool(forKey: "standardDDC")
        else {
            throw MonitorError("Set up standard displays in the Conflux app first.")
        }
        let workspace = StandardWorkspace.load(from: defaults)
        let screens = try workspace.apply(preset)
        for (index, screen) in screens.enumerated() {
            print("Display \(index + 1) reported " + StandardInput.label(screen.current))
        }
    } else if args == ["capabilities"] {
        print(try Monitor.capabilities())
    } else if args == ["layout-probe"] {
        print(try Monitor.probe(layoutOnly: true))
    } else if args == ["probe"] {
        print(try Monitor.probe())
    } else if args == ["status"] {
        let s = try Monitor.status()
        print("LG 34U640B · DDC \(s.healthy ? "connected" : "incomplete")")
        print("Mode \(s.mode?.name ?? "unknown")")
        if let last = s.lastRequest {
            print("Last Request · \(last.source.name) · \(last.date.formatted())")
        }
        print(
            "Brightness \(s.brightness.map(String.init) ?? "?") · Contrast \(s.contrast.map(String.init) ?? "?")"
        )
        if !s.healthy { exit(1) }
    } else if args == ["--help"] || args.isEmpty {
        print(usage)
    } else if let action = Action(args) {
        print(try Monitor.perform(action))
    } else {
        throw MonitorError(usage)
    }
} catch {
    FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
    exit(1)
}
