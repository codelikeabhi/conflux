import Foundation

public enum WorkspacePreset: String, CaseIterable {
    case work, personal, mixed, local, other

    func local(at index: Int, workIsLocal: Bool) -> Bool {
        switch self {
        case .work: return workIsLocal
        case .personal: return !workIsLocal
        case .mixed: return (index == 0) == workIsLocal
        case .local: return true
        case .other: return false
        }
    }
}

public struct WorkspaceFailure: LocalizedError {
    public let completed: [StandardInput]
    public let failed: StandardProfile
    let reason: String

    public var errorDescription: String? {
        "Stopped at display \(completed.count + 1). \(reason)"
    }
}

// Profiles are stored in the order the user confirmed them, never in IOKit
// enumeration order. Mixed keeps the first display on Work and the rest on Personal.
public struct StandardWorkspace: Codable, Equatable {
    public private(set) var profiles: [StandardProfile]
    public var workIsLocal: Bool

    public init(profiles: [StandardProfile] = [], workIsLocal: Bool = true) {
        self.profiles = profiles
        self.workIsLocal = workIsLocal
    }

    private static let key = "standardWorkspace"

    public static func load(from defaults: UserDefaults) -> Self {
        let decoder = JSONDecoder()
        if let data = defaults.data(forKey: key) {
            return (try? decoder.decode(Self.self, from: data)) ?? Self()
        }
        if let data = defaults.data(forKey: "standardProfile"),
            let legacy = try? decoder.decode(StandardProfile.self, from: data)
        {
            return Self(profiles: [legacy])
        }
        return Self()
    }

    public func save(to defaults: UserDefaults) throws {
        if profiles.isEmpty {
            defaults.removeObject(forKey: Self.key)
        } else {
            defaults.set(try JSONEncoder().encode(self), forKey: Self.key)
        }
        defaults.removeObject(forKey: "standardProfile")
    }

    public func matches(_ inputs: [StandardInput]) -> Bool {
        guard let first = profiles.first, profiles.count == inputs.count,
            Set(profiles.map(\.id)).count == profiles.count
        else { return false }
        return profiles.allSatisfy { route in
            route.arrivalOnly == first.arrivalOnly && inputs.contains(where: route.matches)
        }
    }

    public func selected(_ preset: WorkspacePreset, inputs: [StandardInput]) -> Bool {
        guard matches(inputs), preset != .mixed || profiles.count > 1 else { return false }
        return profiles.enumerated().allSatisfy { index, route in
            let local = preset.local(at: index, workIsLocal: workIsLocal)
            return inputs.contains { $0.id == route.id && $0.current == (local ? route.home : route.other) }
        }
    }

    public func apply(_ preset: WorkspacePreset, canContinue: () -> Bool = { true }) throws -> [StandardInput]
    {
        guard !profiles.isEmpty else { throw MonitorError("Test both inputs in Conflux first.") }
        return try Monitor.exclusive {
            try perform(preset, inputs: StandardInput.readAll(), canContinue: canContinue) {
                try $0.switchInput(local: $1, canContinue: canContinue)
            }
        }
    }

    // Validate the entire desk before changing any screen. switchInput also
    // re-resolves the individual display and checks its capabilities at write time.
    func perform(
        _ preset: WorkspacePreset, inputs: [StandardInput], canContinue: () -> Bool,
        switchInput: (StandardProfile, Bool) throws -> StandardInput
    ) throws -> [StandardInput] {
        guard matches(inputs), preset != .mixed || profiles.count > 1 else {
            throw MonitorError("Display setup changed. Check the cables and refresh Conflux.")
        }
        for (index, route) in profiles.enumerated() {
            if route.arrivalOnly {
                guard preset.local(at: index, workIsLocal: workIsLocal) else {
                    throw MonitorError("Only the local input is enabled.")
                }
            } else if !inputs.contains(where: {
                $0.id == route.id && ($0.current == route.home || $0.current == route.other)
            }) {
                throw MonitorError("Display \(index + 1) is on an untested input. No changes sent.")
            }
        }
        var completed: [StandardInput] = []
        for (index, route) in profiles.enumerated() {
            do {
                guard canContinue() else { throw MonitorError("Switch interrupted.") }
                let local = preset.local(at: index, workIsLocal: workIsLocal)
                let reply = try switchInput(route, local)
                guard route.matches(reply), reply.current == (local ? route.home : route.other) else {
                    throw MonitorError("Input readback disagreed. Use the monitor to return.")
                }
                completed.append(reply)
            } catch {
                throw WorkspaceFailure(
                    completed: completed, failed: route, reason: error.localizedDescription)
            }
        }
        return completed
    }
}
