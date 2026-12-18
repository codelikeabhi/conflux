import ConfluxKit
import Foundation

let args = Array(CommandLine.arguments.dropFirst())
let usage = """
    conflux status | capabilities | probe | layout-probe
    conflux usb-c | hdmi-1 | single | pbp | toggle-pbp | pip-off
    conflux brightness 0…100 | contrast 0…100
    Input requests cannot confirm the visible source. Recover with Input → USB-C.
    """
do {
    if args == ["capabilities"] {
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
