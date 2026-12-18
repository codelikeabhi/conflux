import XCTest

@testable import ConfluxKit

final class WorkspaceTests: XCTestCase {
    private func screen(_ id: UInt8, current: Int = 15, ports: [Int] = [15, 17, 18]) -> StandardInput {
        StandardInput(id: Data([id]), ports: ports, current: current, modelName: "Test Display")
    }

    private func workspace(_ count: UInt8 = 2, arrival: Bool = false) throws -> StandardWorkspace {
        try StandardWorkspace(
            profiles: (1...count).map {
                try screen($0).profile(other: $0 == 1 ? 17 : 18, arrivalOnly: arrival)
            })
    }

    func testPresetMappingIsIndependentOfDiscoveryOrder() throws {
        var desk = try workspace()
        let inputs = [screen(2), screen(1)]
        for local in [true, false] {
            desk.workIsLocal = local
            for preset in WorkspacePreset.allCases {
                let results = try desk.perform(preset, inputs: inputs, canContinue: { true }) {
                    route, toMac in
                    self.screen(route.id[0], current: toMac ? route.home : route.other)
                }
                let expected: [Int]
                switch preset {
                case .work: expected = local ? [15, 15] : [17, 18]
                case .personal: expected = local ? [17, 18] : [15, 15]
                case .mixed: expected = local ? [15, 18] : [17, 15]
                case .local: expected = [15, 15]
                case .other: expected = [17, 18]
                }
                XCTAssertEqual(results.map(\.id), [Data([1]), Data([2])])
                XCTAssertEqual(results.map(\.current), expected)
                XCTAssertTrue(desk.selected(preset, inputs: results.reversed()))
            }
        }
    }

    func testPreflightProtectsEveryDisplayBeforeFirstWrite() throws {
        let desk = try workspace()
        let a = screen(1)
        let b = screen(2)
        for inputs in [
            [a], [a, a], [a, screen(3)], [a, b, screen(3)], [a, screen(2, current: 17)],
            [a, screen(2, ports: [15, 17])],
        ] {
            XCTAssertThrowsError(
                try desk.perform(.other, inputs: inputs, canContinue: { true }) { _, _ in
                    XCTFail("Invalid topology, route or current input should stop the whole group")
                    return a
                })
        }
        let duplicate = StandardWorkspace(profiles: [desk.profiles[0], desk.profiles[0]])
        XCTAssertFalse(duplicate.matches([a, b]))
        XCTAssertFalse(try workspace(1).matches([]))
        XCTAssertThrowsError(
            try workspace(1).perform(.mixed, inputs: [a], canContinue: { true }) { _, _ in
                XCTFail("Mixed requires at least two displays")
                return a
            })
    }

    func testArrivalOnlyCanClaimLocalFromThirdInputButNeverSendAway() throws {
        let desk = try workspace(arrival: true)
        let inputs = [screen(1, current: 18), screen(2, current: 17)]
        for preset in [WorkspacePreset.other, .mixed, .personal] {
            XCTAssertThrowsError(
                try desk.perform(preset, inputs: inputs, canContinue: { true }) { _, _ in
                    XCTFail("Cannot leave the local computer in Arrival Mode")
                    return inputs[0]
                })
        }
        let results = try desk.perform(.local, inputs: inputs, canContinue: { true }) { route, local in
            XCTAssertTrue(local)
            return self.screen(route.id[0])
        }
        XCTAssertEqual(results.map(\.current), [15, 15])
    }

    func testPartialFailureStopsAndKeepsOnlyVerifiedResults() throws {
        let desk = try workspace(3)
        for fault in ["disconnect", "stale input", "wrong display", "sleep"] {
            var called: [Data] = []
            XCTAssertThrowsError(
                try desk.perform(
                    .other, inputs: [screen(1), screen(2), screen(3)],
                    canContinue: { fault != "sleep" || called.isEmpty }
                ) { route, _ in
                    called.append(route.id)
                    if called.count == 1 { return self.screen(1, current: 17) }
                    switch fault {
                    case "disconnect": throw MonitorError("Monitor disconnected")
                    case "stale input": return self.screen(2)
                    default: return self.screen(3, current: 18)
                    }
                }
            ) { error in
                let failure = error as? WorkspaceFailure
                XCTAssertEqual(failure?.completed, [self.screen(1, current: 17)])
                XCTAssertEqual(failure?.failed.id, Data([2]))
            }
            XCTAssertEqual(called.count, fault == "sleep" ? 1 : 2)
        }
    }

    func testLegacyProfileAndMixedOrientationPersist() throws {
        final class MemoryStore: UserDefaults {
            var values = [String: Data]()
            override func set(_ value: Any?, forKey key: String) { values[key] = value as? Data }
            override func data(forKey key: String) -> Data? { values[key] }
            override func removeObject(forKey key: String) { values[key] = nil }
        }
        let defaults = MemoryStore()
        var desk = try workspace()
        defaults.set(try JSONEncoder().encode(desk.profiles[0]), forKey: "standardProfile")
        XCTAssertEqual(StandardWorkspace.load(from: defaults), try workspace(1))
        desk.workIsLocal = false
        try desk.save(to: defaults)
        XCTAssertEqual(StandardWorkspace.load(from: defaults), desk)
        XCTAssertNil(defaults.data(forKey: "standardProfile"))
        try StandardWorkspace().save(to: defaults)
        XCTAssertEqual(StandardWorkspace.load(from: defaults), StandardWorkspace())
    }

    func testEDIDIdentityAndModelNameExcludeSerial() throws {
        func edid(_ serial: UInt8, withName: Bool = true) -> [UInt8] {
            var bytes = [UInt8](repeating: 0, count: 128)
            bytes[0..<13] = [0, 255, 255, 255, 255, 255, 255, 0, 0x12, 0x34, 0x78, 0x56, serial]
            bytes[57] = 0xff
            bytes.replaceSubrange(59..<72, with: "DONOTSHARE123".utf8)
            if withName {
                bytes[75] = 0xfc
                bytes.replaceSubrange(77..<90, with: "Display A\n   ".utf8)
            }
            bytes[127] = 0 &- bytes.reduce(0, &+)
            return bytes
        }
        let first = edid(1)
        let second = edid(2)
        XCTAssertEqual(MonitorDiscovery.modelName(first), "Display A")
        XCTAssertEqual(MonitorDiscovery.modelName(edid(1, withName: false)), "Display 1234-5678")
        XCTAssertThrowsError(try MonitorDiscovery.standardIdentifiers([first, first]))
        XCTAssertThrowsError(try MonitorDiscovery.standardIdentifiers([[1, 2]]))
        let ids = try MonitorDiscovery.standardIdentifiers([first, second])
        XCTAssertNotEqual(ids[0], ids[1])
        XCTAssertEqual(ids[0], try MonitorDiscovery.standardIdentifiers([first])[0])
    }
}
