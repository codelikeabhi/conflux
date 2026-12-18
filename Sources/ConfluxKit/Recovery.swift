import Foundation

// An advisory snapshot. No packet can be generated from these rows. A request
// always reopens one saved route and re-reads its capabilities and input.
public struct RecoveryStep {
    public enum State {
        case home, away, unreadable, ambiguous, changed, untested
    }
    public let number: Int
    public let state: State
    public let model: String?
    public let home: String
    public let reading: String?

    public var canRequest: Bool { state == .away || state == .unreadable }
    public var detail: String {
        switch state {
        case .home: return "Reports \(home) · This Mac"
        case .away: return "Reports \(reading ?? "other input")"
        case .unreadable: return "No reading · Recheck before return"
        case .ambiguous: return "Check saved display identities"
        case .changed: return "Input list changed · Repeat setup"
        case .untested: return "Untested input · Use monitor menu"
        }
    }
    public var fallback: String { "Select \(home) in the monitor’s Input menu." }
    public var text: String {
        let target = model.map { " · " + $0 } ?? ""
        return "Display \(number)\(target) · \(detail)\n\(fallback)"
    }
}

extension StandardWorkspace {
    private func verified(_ route: StandardProfile) -> Bool {
        route.id.count == 32 && (1...254).contains(route.home) && (1...254).contains(route.other)
            && route.home != route.other && profiles.filter { $0.id == route.id }.count == 1
    }

    public func recoverySteps(_ inputs: [StandardInput]) -> [RecoveryStep] {
        profiles.enumerated().map { index, route in
            let matching = inputs.filter { $0.id == route.id }
            let screen = matching.first
            let state: RecoveryStep.State
            if !verified(route) || matching.count > 1 {
                state = .ambiguous
            } else if let screen {
                if !route.matches(screen) {
                    state = .changed
                } else if screen.current == route.home {
                    state = .home
                } else if screen.current == route.other {
                    state = .away
                } else {
                    state = .untested
                }
            } else {
                state = .unreadable
            }
            return RecoveryStep(
                number: index + 1, state: state, model: screen?.modelName,
                home: StandardInput.label(route.home),
                reading: screen.map { StandardInput.label($0.current) })
        }
    }

    // Allow a single reachable display to return even if another lost DDC.
    // The underlying operation is serialized with every other Conflux DDC client,
    // does nothing on home, and refuses writes on untested or changed inputs.
    public func recover(display: Int, handBack: Bool = false, canContinue: () -> Bool = { true })
        throws -> StandardInput
    {
        try recover(display: display, handBack: handBack, canContinue: canContinue) { route in
            try route.select(local: true, canContinue: canContinue)
        }
    }

    func recover(
        display: Int, handBack: Bool = false, canContinue: () -> Bool,
        request: (StandardProfile) throws -> StandardInput
    ) throws -> StandardInput {
        guard display > 0, display <= profiles.count else {
            throw MonitorError("Choose a saved display number. Run conflux recover to list them.")
        }
        let saved = profiles[display - 1]
        guard verified(saved) else {
            throw MonitorError("Invalid or duplicate display. Repeat input setup.")
        }
        guard !handBack || !saved.arrivalOnly else {
            throw MonitorError("Hand Back requires a verified two-way profile on this Mac.")
        }
        guard canContinue() else { throw MonitorError("Recovery interrupted.") }
        // Arrival mode may normally claim an untested third input. Manual
        // recovery is deliberately stricter and only acts on a tested pair.
        // Hand Back runs on the computer that still has a picture. It can
        // select only the previously verified opposite end of this route.
        let route = StandardProfile(
            id: saved.id, home: handBack ? saved.other : saved.home,
            other: handBack ? saved.home : saved.other, arrivalOnly: false)
        do {
            let reply = try request(route)
            guard saved.matches(reply), reply.current == route.home else {
                throw MonitorError("The returned display or input did not match.")
            }
            return reply
        } catch {
            throw MonitorError(
                "Display \(display) · \(error.localizedDescription) If needed, select \(StandardInput.label(route.home)) on the monitor."
            )
        }
    }
}
