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
        var lines = ["Conflux 1.8.0 · macOS \(os.majorVersion).\(os.minorVersion)"]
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

// This catalog is for offline lookup only. It never selects a DDC command,
// creates a profile or substitutes for a successful round trip.
public struct CompatibilityCatalog {
    public struct Record: Decodable {
        public let vendor, model, edid, controller, controllerInput, otherInput, connection: String
        public let profile, switchAway, returnHome, inputReadback, notes, evidence: String

        public var title: String { "\(vendor) \(model)" }
        public var path: String { "\(controller) · \(connection) · \(controllerInput) ↔ \(otherInput)" }
        public var results: String { "Away \(switchAway) · Return \(returnHome) · Readback \(inputReadback)" }
        public var text: String {
            [title + " · " + edid, path, results, notes, "Source · " + evidence].joined(separator: "\n")
        }

        fileprivate var valid: Bool {
            let fields = [
                vendor, model, edid, controller, controllerInput, otherInput, connection,
                profile, switchAway, returnHome, inputReadback, notes, evidence,
            ]
            let directions = ["confirmed", "failed", "unknown"]
            let source =
                #"^(Docs/[A-Za-z0-9_-]+\.md(#[a-z0-9-]+)?|https://github\.com/codelikeabhi/conflux/issues/[0-9]+)$"#
            return edid.range(of: "^[A-Z]{3}[A-F0-9]{4}$", options: .regularExpression) != nil
                && evidence.range(of: source, options: .regularExpression) != nil
                && directions.contains(switchAway) && directions.contains(returnHome)
                && ["accurate", "stale", "unavailable", "unknown"].contains(inputReadback)
                && fields.allSatisfy {
                    !$0.trimmingCharacters(in: .whitespaces).isEmpty
                        && $0.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil
                }
        }

        fileprivate var searchText: String {
            CompatibilityCatalog.term(
                [title, edid, controller, connection, controllerInput, otherInput, profile].joined())
        }
    }

    private struct Catalog: Decodable {
        let schemaVersion: Int
        let records: [Record]
    }

    private let records: [Record]
    public static let noMatch = "No published match. Check DDC/CI and test both inputs on your setup."
    public static let guidance =
        "Results apply to the tested connection. Verify both directions on your own desk."

    public init(data: Data) throws {
        guard data.count < 1_048_576, let file = try? JSONDecoder().decode(Catalog.self, from: data),
            file.schemaVersion == 1, !file.records.isEmpty, file.records.allSatisfy(\.valid)
        else {
            throw MonitorError("The compatibility database is invalid. Reinstall Conflux.")
        }
        records = file.records
    }

    public static func load() throws -> Self {
        let name = "compatibility.json"
        var locations = [URL]()
        if let bundled = Bundle.main.url(forResource: "compatibility", withExtension: "json") {
            locations.append(bundled)
        }
        if let executable = Bundle.main.executableURL?.resolvingSymlinksInPath(),
            Bundle.main.bundleURL.pathExtension != "app"
        {
            let folder = executable.deletingLastPathComponent()
            locations.append(folder.appendingPathComponent(name))
            for root in [
                folder, URL(fileURLWithPath: "/Applications"),
                FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications"),
            ] {
                locations.append(root.appendingPathComponent("Conflux.app/Contents/Resources/" + name))
            }
        }
        #if DEBUG
            let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .deletingLastPathComponent().deletingLastPathComponent()
            locations.insert(source.appendingPathComponent("Switch/" + name), at: 0)
        #endif
        guard let file = locations.first(where: { FileManager.default.fileExists(atPath: $0.path) }),
            try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
        else {
            throw MonitorError("Compatibility database missing. Install the complete Conflux app.")
        }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        return try Self(data: handle.read(upToCount: 1_048_576) ?? Data())
    }

    private static func term(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    public func search(_ query: String) -> [Record] {
        let words = query.split(whereSeparator: \.isWhitespace)
        if words.isEmpty { return records }
        let terms = words.map { Self.term(String($0)) }.filter { !$0.isEmpty }
        guard !terms.isEmpty else { return [] }
        return records.filter { record in
            let haystack = record.searchText
            return terms.allSatisfy { haystack.contains($0) }
        }
    }

    public func matches(model: String) -> [Record] {
        let key = Self.term(model)
        return records.filter {
            key == Self.term($0.model) || key == Self.term($0.title) || key == Self.term($0.edid)
        }
    }
}
