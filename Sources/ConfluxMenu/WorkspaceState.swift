import ConfluxKit
import SwiftUI

struct WorkspaceState {
    var desk = StandardWorkspace.load(from: .standard)
    var inputs: [StandardInput] = []
    var tested: StandardProfile?
    var reportInput: StandardInput?
    var issue: String?
    var lastRecovery: String?
    var generation = 0
    var profiles: [StandardProfile] { desk.profiles }
    var ready: Bool { issue == nil && desk.matches(inputs) }
    var profile: StandardProfile? { ready ? profiles.first : nil }
    var input: StandardInput? {
        if ready { return inputs.first { $0.id == profile?.id } }
        return inputs.first { screen in !profiles.contains(where: { $0.id == screen.id }) }
    }

    mutating func clearReadings() {
        generation += 1
        inputs = []
        tested = nil
        issue = nil
        lastRecovery = nil
    }

    mutating func reset() {
        clearReadings()
        reportInput = nil
        desk = StandardWorkspace()
        try? desk.save(to: .standard)
    }

    mutating func refresh(_ screens: [StandardInput]) throws {
        guard Set(profiles.map(\.id)).count == profiles.count,
            profiles.allSatisfy({
                $0.arrivalOnly == profiles.first?.arrivalOnly && screens.contains(where: $0.matches)
            })
        else {
            throw MonitorError("Display changed. Check the cables or reset input setup.")
        }
        inputs = screens
        issue = nil
        if tested?.id != input?.id || tested?.home != input?.current { tested = nil }
    }
}

extension MenuModel {
    func confirmTest() {
        guard let tested, let input, tested.matches(input), tested.home == input.current, !busy else {
            return
        }
        let desk = StandardWorkspace(
            profiles: workspace.profiles + [tested],
            workIsLocal: workspace.desk.workIsLocal)
        do {
            try desk.save(to: .standard)
            workspace.desk = desk
            UserDefaults.standard.set(true, forKey: "standardDDC")
            workspace.tested = nil
            compatibilityOutcome = workspace.ready ? .confirmed : .notTested
            keys.configure(availableShortcuts)
            devices.arrivalOnly = tested.arrivalOnly
            devices.restart()
        } catch { self.error = "Couldn’t save these inputs. Test them again." }
    }

    func changeWorkComputer(_ local: Bool) {
        guard standardReady, !busy else { return }
        var desk = workspace.desk
        desk.workIsLocal = local
        do {
            try desk.save(to: .standard)
            workspace.desk = desk
        } catch { self.error = "Couldn’t save the workspace." }
    }

    func runStandard(_ source: InputSourceManager? = nil, trial: StandardProfile? = nil) {
        if let source {
            applyWorkspace(source == .usbC ? .local : .other)
        } else if let trial {
            guard let input, trial.matches(input), trial.home == input.current else { return }
            workspace.reportInput = input
            performStandard("Testing both inputs…", trial: trial) { [try trial.test(canContinue: $0)] }
        } else {
            performStandard("Reading inputs…") { _ in try StandardInput.all() }
        }
    }

    func applyWorkspace(_ preset: WorkspacePreset) {
        guard standardReady, let profile, !profile.arrivalOnly || preset == .local else { return }
        let desk = workspace.desk
        let returning: Bool?
        switch preset {
        case .local: returning = true
        case .other: returning = false
        case .work: returning = desk.workIsLocal
        case .personal: returning = !desk.workIsLocal
        case .mixed:
            windows.cancel()
            returning = nil
        }
        performStandard("Switching inputs…", returning: returning) { check in
            try desk.apply(preset, canContinue: check)
        }
    }

    func returnScreen(_ route: StandardProfile, handBack: Bool = false) {
        let desk = workspace.desk
        guard standard, !busy, !sleeping, let index = desk.profiles.firstIndex(of: route) else { return }
        windows.cancel()
        queuedSource = nil
        workspace.lastRecovery = nil
        performStandard(handBack ? "Handing display back…" : "Returning display…", recovering: route) {
            [try desk.recover(display: index + 1, handBack: handBack, canContinue: $0)]
        }
    }

    private func performStandard(
        _ title: String, trial: StandardProfile? = nil, recovering: StandardProfile? = nil,
        returning: Bool? = nil, operation read: @escaping (() -> Bool) throws -> [StandardInput]
    ) {
        guard standard, !busy, !sleeping else { return }
        busy = true
        error = nil
        operation = title
        let generation = workspace.generation
        let usbGuard = devices.usbWriteGuard
        let layout = returning.flatMap { windows.begin(returning: $0) }
        queue.async { [self] in
            layout?.capture()
            let result = Result {
                try read {
                    DispatchQueue.main.sync {
                        !self.sleeping && self.workspace.generation == generation && (usbGuard?() ?? true)
                    }
                }
            }
            DispatchQueue.main.async { [self] in
                self.busy = false
                self.operation = nil
                guard !self.sleeping else { return }
                guard generation == self.workspace.generation else {
                    self.devices.stopSending()
                    self.completeShortcut("The display setup changed.")
                    self.runStandard()
                    return
                }
                self.lastRefresh = Date()
                do {
                    let screens = try result.get()
                    if trial != nil || recovering != nil {
                        for screen in screens {
                            if let index = self.workspace.inputs.firstIndex(where: { $0.id == screen.id }) {
                                self.workspace.inputs[index] = screen
                            } else {
                                self.workspace.inputs.append(screen)
                            }
                        }
                        if let trial {
                            self.workspace.tested = trial
                            self.compatibilityOutcome = .unconfirmed
                        } else if let screen = screens.first, let recovering,
                            let index = self.workspace.profiles.firstIndex(of: recovering)
                        {
                            let note =
                                "Display \(index + 1) reports \(StandardInput.label(screen.current)). Check the picture."
                            self.workspace.lastRecovery = note
                            if self.workspace.issue != nil { self.workspace.issue = note }
                        }
                    } else {
                        self.workspace.lastRecovery = nil
                        try self.workspace.refresh(screens)
                        if self.workspace.ready {
                            self.compatibilityOutcome = .confirmed
                        } else if self.tested == nil && self.workspace.reportInput?.id != self.input?.id {
                            self.compatibilityOutcome = .notTested
                        }
                    }
                } catch {
                    self.workspace.tested = nil
                    if trial != nil {
                        self.compatibilityOutcome =
                            error is StandardReturnFailure ? .returnFailed : .inconclusive
                    }
                    if !self.workspace.profiles.isEmpty, trial == nil {
                        if let recovering {
                            self.workspace.lastRecovery = error.localizedDescription
                            self.workspace.inputs.removeAll { $0.id == recovering.id }
                        } else {
                            self.workspace.inputs = (error as? WorkspaceFailure)?.completed ?? []
                        }
                        self.workspace.issue = error.localizedDescription
                    } else {
                        self.workspace.inputs = []
                        self.error = error.localizedDescription
                    }
                }
                self.windows.finish(layout, success: self.error == nil && self.workspace.issue == nil)
                self.completeShortcut(self.error ?? self.workspace.issue)
                if returning == false {
                    self.devices.displayReady(success: self.standardReady)
                }
                self.keys.configure(self.availableShortcuts)
                if recovering != nil || self.workspace.issue != nil || self.error != nil {
                    self.queuedSource = nil
                } else if let next = self.queuedSource {
                    self.queuedSource = nil
                    self.runStandard(next)
                }
            }
        }
    }
}
