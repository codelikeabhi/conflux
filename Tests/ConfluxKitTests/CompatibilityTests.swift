import XCTest
@testable import ConfluxKit

final class CompatibilityTests: XCTestCase {
    func testRequestIsNotProof() {
        let state = MonitorState(mode: .single, brightness: 33, contrast: 44,
            lastRequest: InputRequest(source: .hdmi1, monitor: Data("PRIVATE".utf8)))
        let text = CompatibilityReport(standard: false, screens: [], profiles: [], lg: state,
                                       outcome: .notTested).text
        XCTAssertTrue(text.contains("cannot be read"))
        XCTAssertTrue(text.contains("Not tested"))
        XCTAssertFalse(text.contains("PRIVATE"))
        XCTAssertFalse(text.contains("confirmed"))
    }

    func testReportsAreScopedAndDoNotDiscloseFingerprints() throws {
        let a = StandardInput(id: Data("confidential".utf8), ports: [15, 17], current: 15,
                              modelName: "Panel\n<34>")
        let b = StandardInput(id: Data([2]), ports: [16, 18], current: 18)
        let profile = try a.profile(other: 17, arrivalOnly: false)
        let report = CompatibilityReport(standard: true, screens: [a, b], profiles: [profile],
                                         lg: nil, outcome: .returnFailed).text
        XCTAssertTrue(report.contains("Panel34"))
        XCTAssertTrue(report.contains("Saved · DisplayPort 1 ↔ HDMI 1"))
        XCTAssertTrue(report.contains("Available · DisplayPort 2, HDMI 2"))
        XCTAssertTrue(report.contains("Return failed"))
        XCTAssertFalse(report.contains("confidential"))
        XCTAssertFalse(report.contains(a.id.base64EncodedString()))
    }
}
