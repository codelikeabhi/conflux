import AppIntents
import ConfluxKit
import Foundation

enum DisplayDestination: String, AppEnum {
    case local, other, work, personal, mixed
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Display Destination"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .local: "This Mac", .other: "Other Computer", .work: "Work", .personal: "Personal", .mixed: "Mixed"
    ]
}

struct SwitchDisplayIntent: AppIntent {
    static let title: LocalizedStringResource = "Switch Display"
    static let description = IntentDescription("Select a verified computer or workspace. This changes the picture only.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    @Parameter(title: "Destination")
    var destination: DisplayDestination
    static var parameterSummary: some ParameterSummary {
        Summary("Switch display to \(\.$destination)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let model = try await MenuModel.forShortcut()
        guard let target = WorkspacePreset(rawValue: destination.rawValue) else {
            throw MonitorError("Unknown display destination.")
        }
        let result = try await model.runShortcut(target)
        return .result(value: result)
    }
}

struct CheckDisplayIntent: AppIntent {
    static let title: LocalizedStringResource = "Check Display Compatibility"
    static let description = IntentDescription("Read the connected displays without changing their inputs.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let model = try await MenuModel.forShortcut()
        let result = try await model.runShortcut(nil)
        return .result(value: result)
    }
}

struct ConfluxShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: SwitchDisplayIntent(), phrases: [
            "Switch display with \(.applicationName)"
        ], shortTitle: "Switch Display", systemImageName: "display.2")
        AppShortcut(intent: CheckDisplayIntent(), phrases: [
            "Check displays with \(.applicationName)"
        ], shortTitle: "Check Displays", systemImageName: "checklist")
    }
}

extension MenuModel {
    @MainActor static func forShortcut() async throws -> MenuModel {
        // MenuBarExtra can still be starting on a cold launch.
        for _ in 0..<100 {
            try Task.checkCancellation()
            if let model = active {
                model.start()
                if !model.busy { return model }
                if model.operation != nil && model.operation != "Reading inputs…" { break }
            }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        throw MonitorError("Conflux is busy. Check the menu bar and try again.")
    }

    @MainActor func runShortcut(_ target: WorkspacePreset?) async throws -> String {
        guard !busy, !sleeping, shortcutReply == nil, devices.window == nil else {
            throw MonitorError("Wait for Conflux to finish the current operation.")
        }
        let request = try target.map {
            try DisplayRequest($0, standard: standard, desk: workspace.desk,
                ready: standard ? standardReady : snapshot?.mode == .single)
        }
        try Task.checkCancellation()
        return try await withCheckedThrowingContinuation { continuation in
            shortcutReply = { [weak self] result in
                guard let self, result == nil else {
                    continuation.resume(throwing: MonitorError(result ?? "Conflux stopped."))
                    return
                }
                if request == nil {
                    continuation.resume(returning: CompatibilityReport(
                        standard: self.standard, screens: self.workspace.inputs, profiles: self.workspace.profiles,
                        lg: self.snapshot, outcome: self.compatibilityOutcome).text)
                } else {
                    continuation.resume(returning: self.standard
                        ? "The displays reported the requested inputs."
                        : "Input requested. This display cannot confirm the picture.")
                }
            }
            switch request {
            case .dedicated(let source): run(.input(source))
            case .workspace(let preset): applyWorkspace(preset)
            case nil: run()
            }
            if !busy { completeShortcut("Display request unavailable.") }
        }
    }

    func completeShortcut(_ error: String?) {
        let reply = shortcutReply
        shortcutReply = nil
        reply?(error)
    }
}
