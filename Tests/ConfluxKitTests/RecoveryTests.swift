import XCTest

@testable import ConfluxKit

final class RecoveryTests: XCTestCase {
    private func screen(_ identity: UInt8, _ port: Int = 15, ports: [Int] = [15, 17, 18])
        -> StandardInput
    {
        StandardInput(id: Data(repeating: identity, count: 32), ports: ports, current: port)
    }
    private func desk(arrival: Bool = false) throws -> StandardWorkspace {
        try StandardWorkspace(profiles: [
            screen(1).profile(other: 17, arrivalOnly: arrival),
            screen(2).profile(other: 18, arrivalOnly: arrival),
        ])
    }

    func testPlanDoesNotAssumeDisplayOrderOrMissingInputs() throws {
        let routes = try desk()
        let plan = routes.recoverySteps([screen(2, 18), screen(3)])
        XCTAssertEqual(plan.map(\.state), [.unreadable, .away])
        XCTAssertEqual(plan.map(\.number), [1, 2])
        XCTAssertTrue(plan[1].text.contains("HDMI 2"))
        XCTAssertTrue(plan[1].text.contains("DisplayPort 1"))
        XCTAssertEqual(
            routes.recoverySteps([screen(2), screen(1, 18)]).map(\.state), [.untested, .home])
        XCTAssertEqual(routes.recoverySteps([screen(2, ports: [15, 17])])[1].state, .changed)
        XCTAssertEqual(routes.recoverySteps([screen(1), screen(1)])[0].state, .ambiguous)
        XCTAssertFalse(routes.recoverySteps([screen(2, 17)])[1].canRequest)
    }

    func testOnlyExplicitDisplayUsesLocalRouteWithStrictPairChecks() throws {
        let workspace = try desk(arrival: true)
        var touched = [Data]()
        let result = try workspace.recover(display: 2, canContinue: { true }) { route in
            touched.append(route.id)
            XCTAssertEqual(route.other, 18)
            XCTAssertEqual(route.home, 15)
            XCTAssertFalse(route.arrivalOnly, "Manual recovery must reject an untested third input")
            return self.screen(2)
        }
        XCTAssertEqual(result.current, 15)
        XCTAssertEqual(touched, [screen(2).id])
        XCTAssertTrue(workspace.profiles[1].arrivalOnly)
    }

    func testHandBackOnlyFromVerifiedOppositeEnd() throws {
        let routes = try desk()
        let back = try routes.recover(display: 2, handBack: true, canContinue: { true }) { route in
            XCTAssertEqual(route.id, self.screen(2).id)
            XCTAssertEqual([route.home, route.other], [18, 15])
            return self.screen(2, 18)
        }
        XCTAssertEqual(back.current, 18)
        XCTAssertThrowsError(
            try routes.recover(display: 2, handBack: true, canContinue: { true }) { _ in
                self.screen(2, 15)
            })
        XCTAssertThrowsError(
            try desk(arrival: true).recover(display: 1, handBack: true, canContinue: { true }) { _ in
                XCTFail("Arrival-only profiles never authorize Hand Back")
                return self.screen(1, 17)
            })
    }

    func testBadSavedDataOrSleepCannotReachTransport() throws {
        let workspace = try desk()
        let saved = workspace.profiles[0]
        let invalid: [(StandardWorkspace, Int, Bool)] = [
            (workspace, Int.min, true), (workspace, 0, true), (workspace, 3, true),
            (workspace, 1, false), (StandardWorkspace(), 1, true),
            (StandardWorkspace(profiles: [saved, saved]), 1, true),
            (
                StandardWorkspace(profiles: [.init(id: Data(), home: 15, other: 17, arrivalOnly: false)]),
                1,
                true
            ),
            (
                StandardWorkspace(profiles: [.init(id: saved.id, home: 255, other: 17, arrivalOnly: false)]
                ),
                1, true
            ),
            (
                StandardWorkspace(profiles: [.init(id: saved.id, home: 15, other: 15, arrivalOnly: false)]),
                1, true
            ),
        ]
        for (desk, number, awake) in invalid {
            XCTAssertThrowsError(
                try desk.recover(display: number, canContinue: { awake }) { _ in
                    XCTFail("Malformed or unverified route must be rejected")
                    return self.screen(1)
                })
        }
    }

    func testNoRetryOnStaleWrongMissingOrChangedReply() throws {
        let workspace = try desk()
        for reply in [screen(2, 18), screen(1), screen(2, ports: [15, 17]), nil] {
            var attempts = 0
            XCTAssertThrowsError(
                try workspace.recover(display: 2, canContinue: { true }) { _ in
                    attempts += 1
                    guard let reply else { throw MonitorError("Link lost") }
                    return reply
                }
            ) { error in
                XCTAssertTrue(error.localizedDescription.contains("DisplayPort 1"))
            }
            XCTAssertEqual(attempts, 1)
        }
    }
}
