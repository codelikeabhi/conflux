import Foundation

public enum CompatibilityOutcome: String, CaseIterable {
    case notTested = "Not tested"
    case inconclusive = "Inconclusive"
    case returnFailed = "Return failed"
    case unconfirmed = "Awaiting visual confirmation"
    case confirmed = "Both pictures confirmed by user"
}

// A shareable summary is assembled from an allowlist, never from a device dump,
// a serialized profile or raw error strings. The user can inspect it before copying.
public struct CompatibilityReport {
    public let text: String

    public init(standard: Bool, screens: [StandardInput], profiles: [StandardProfile],
                lg: MonitorState?, outcome: CompatibilityOutcome) {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        var lines = ["Conflux 1.6.0 · macOS \(os.majorVersion).\(os.minorVersion)"]
        if standard {
            lines.append("Standard DDC/CI · VCP 60")
            if screens.isEmpty { lines.append("No readable standard display") }
            for screen in screens {
                let name = screen.modelName.unicodeScalars.filter {
                    CharacterSet.alphanumerics.contains($0) || " -+._".unicodeScalars.contains($0)
                }.prefix(32).map(String.init).joined()
                lines.append(name.isEmpty ? "External Display" : name)
                lines.append("Reported · " + StandardInput.label(screen.current))
                if let route = profiles.first(where: { $0.matches(screen) }) {
                    lines.append("Saved · \(StandardInput.label(route.home)) ↔ \(StandardInput.label(route.other))")
                } else {
                    lines.append("Available · " + screen.ports.map(StandardInput.label).joined(separator: ", "))
                }
            }
        } else {
            lines.append("LG 34U640B profile · USB-C ↔ HDMI 1")
            if let lg {
                lines.append("DDC \(lg.healthy ? "connected" : "incomplete") · \(lg.mode?.name ?? "Unknown layout")")
                lines.append("Active picture cannot be read")
            } else {
                lines.append("No response from a paired LG")
            }
        }
        lines.append("Round trip · " + outcome.rawValue)
        text = lines.joined(separator: "\n")
    }
}
