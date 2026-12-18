import Foundation

/// Translate only named destinations. Never accept a screen identifier or VCP byte from automation.
public enum DisplayRequest: Equatable {
    case dedicated(InputSourceManager)
    case workspace(WorkspacePreset)

    public init(_ target: WorkspacePreset, standard: Bool, desk: StandardWorkspace, ready: Bool) throws {
        guard ready else { throw MonitorError("Open Conflux and finish display setup first.") }
        if standard {
            guard !desk.profiles.isEmpty else { throw MonitorError("Verify both inputs first.") }
            guard target == .local || !desk.profiles.contains(where: \.arrivalOnly) else {
                throw MonitorError("Arrival Mode only allows This Mac.")
            }
            if desk.profiles.count == 1, target != .local, target != .other {
                throw MonitorError("Workspaces require two verified displays.")
            }
            self = .workspace(target)
        } else {
            switch target {
            case .local: self = .dedicated(.usbC)
            case .other: self = .dedicated(.hdmi1)
            default: throw MonitorError("Workspaces require the standard display profile.")
            }
        }
    }
}
