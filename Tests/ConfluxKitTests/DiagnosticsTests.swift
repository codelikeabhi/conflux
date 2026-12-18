import XCTest

@testable import ConfluxKit

final class DiagnosticsTests: XCTestCase {
    private var database: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Switch/compatibility.json")
    }

    func testSharedDatabaseAndSearchAreAdvisory() throws {
        let catalog = try CompatibilityCatalog(data: Data(contentsOf: database))
        let lg = try XCTUnwrap(catalog.matches(model: "GSM787E").first)
        XCTAssertEqual(lg.model, "34U640B")
        XCTAssertEqual(lg.inputReadback, "stale")
        XCTAssertEqual(lg.returnHome, "confirmed")
        XCTAssertTrue(lg.text.contains("Docs/Compatibility.md"))
        let hdmi = try XCTUnwrap(catalog.matches(model: "GSM787C").first)
        XCTAssertEqual(hdmi.controller, "Arch Linux")
        XCTAssertEqual(hdmi.returnHome, "unknown")
        XCTAssertFalse(hdmi.text.contains("Return confirmed"))
        XCTAssertTrue(catalog.matches(model: "34u64").isEmpty)
        XCTAssertTrue(catalog.search("...").isEmpty)
        XCTAssertTrue(catalog.search("LG unsupported-model").isEmpty)
        for keyword in ["LG-34U640B", "lg 34u64", "Usb-c hdmi1", "GSM-787e", "  "] {
            XCTAssertTrue(catalog.search(keyword).contains(where: { $0.edid == lg.edid }))
        }
    }

    func testMalformedCatalogIsRejected() throws {
        let valid = try String(contentsOf: database, encoding: .utf8)
        for bad in [
            "{}", "{\"schemaVersion\":2,\"records\":[]}",
            valid.replacingOccurrences(of: "GSM787E", with: "bad"),
            valid.replacingOccurrences(of: "GSM787E", with: "GSM78ZZ"),
            valid.replacingOccurrences(of: "34U640B", with: "34U\\n640B"),
            valid.replacingOccurrences(of: "confirmed", with: "presumed"),
            valid.replacingOccurrences(of: "stale", with: "sometimes"),
            valid.replacingOccurrences(of: "Docs/Compatibility.md", with: "../anything"),
        ] {
            XCTAssertThrowsError(try CompatibilityCatalog(data: Data(bad.utf8)))
        }
    }

    func testEDIDUsesOnlyTheManufacturerAndProductFields() {
        var bytes = [UInt8](repeating: 0, count: 128)
        bytes.replaceSubrange(0..<12, with: [0, 255, 255, 255, 255, 255, 255, 0, 0x1e, 0x6d, 0x7e, 0x78])
        for serial: UInt8 in [0, 124, 255] {
            bytes[12] = serial
            bytes[127] = 0 &- bytes.prefix(127).reduce(0, &+)
            XCTAssertEqual(MonitorDiscovery.productCode(bytes), "GSM787E")
        }
        bytes[8] = 0
        bytes[127] = 0 &- bytes.prefix(127).reduce(0, &+)
        XCTAssertNil(MonitorDiscovery.productCode(bytes))
        XCTAssertNil(MonitorDiscovery.productCode([]))
    }

    func testLGRequestNeverConfirmsPictureAndSplitCannotRecover() throws {
        let db = try CompatibilityCatalog(data: Data(contentsOf: database))
        let request = InputRequest(source: .hdmi1, monitor: Data("secret".utf8))
        for mode: DisplayModeManager? in [.pip, .pbp, .single, nil] {
            let state = MonitorState(mode: mode, brightness: 67, contrast: nil, lastRequest: request)
            let check = DeskDiagnostics.lg(state, catalog: db)
            XCTAssertEqual(check.lgCanReturn, mode == .single)
            XCTAssertEqual(check.text.contains("Last Request"), mode == .single)
            XCTAssertTrue(check.text.contains("Brightness 67%"))
            XCTAssertTrue(check.text.contains("Contrast unreadable"))
            XCTAssertTrue(check.text.contains("cannot confirm"))
            XCTAssertTrue(check.text.contains("Model Match"))
            XCTAssertFalse(check.text.contains("secret"))
        }
        XCTAssertFalse(DeskDiagnostics.lg(nil, catalog: db).lgCanReturn)
    }

    func testPartialDeskReadKeepsSavedOrderWithoutLeakingLabelsOrIdentities() throws {
        let a = StandardInput(id: Data(repeating: 1, count: 32), ports: [15, 17], current: 15)
        let b = StandardInput(
            id: Data(repeating: 2, count: 32), ports: [15, 17], current: 15, modelName: "PRIVATE")
        let workspace = try StandardWorkspace(profiles: [
            a.profile(other: 17, arrivalOnly: false),
            b.profile(other: 17, arrivalOnly: false),
        ])
        let probes = [
            DeskDiagnostics.Probe(id: b.id, code: nil, input: b),
            DeskDiagnostics.Probe(id: a.id, code: nil, input: nil),
        ]
        let report = DeskDiagnostics.standard(workspace, probes: probes, catalog: nil)
        XCTAssertEqual(report.steps.map(\.state), [.unreadable, .home])
        XCTAssertTrue(report.text.contains("Check DDC/CI"))
        XCTAssertTrue(report.text.contains("Reports DisplayPort 1"))
        XCTAssertFalse(report.text.contains("PRIVATE"))
        XCTAssertFalse(report.text.contains(b.id.base64EncodedString()))
        let missing = DeskDiagnostics.standard(workspace, probes: [probes[0]], catalog: nil)
        XCTAssertTrue(missing.text.contains("Reconnect the original display"))
    }

    func testPassiveFollowDiagnosticsAreScopedToSelectedMode() throws {
        final class Memory: UserDefaults {
            var flags = Set<String>()
            var dataByKey = [String: Data]()
            override func bool(forKey key: String) -> Bool { flags.contains(key) }
            override func data(forKey key: String) -> Data? { dataByKey[key] }
        }
        let prefs = Memory()
        let keyboard = Peripheral(id: "K", name: "Private", keyboard: true)
        let mouse = Peripheral(id: "M", name: "Private", keyboard: false)
        prefs.dataByKey["peripheral.keyboard"] = try JSONEncoder().encode(keyboard)
        prefs.dataByKey["peripheral.mouse"] = try JSONEncoder().encode(mouse)
        let unused: () -> [USBDevice]? = {
            XCTFail("USB Follow disabled")
            return []
        }
        XCTAssertFalse(
            DeskDiagnostics.follow(
                prefs,
                bluetooth: {
                    XCTFail()
                    return nil
                }, usb: unused
            ).warning)
        prefs.flags = ["followBluetooth"]
        let partial = DeskDiagnostics.follow(prefs, bluetooth: { [keyboard] }, usb: unused)
        XCTAssertTrue(partial.warning)
        XCTAssertTrue(partial.detail.contains("Check the mouse"))
        XCTAssertFalse(partial.detail.contains("Private"))
        XCTAssertFalse(DeskDiagnostics.follow(prefs, bluetooth: { [keyboard, mouse] }, usb: unused).warning)
        prefs.flags = ["followUSB"]
        let group = [USBDevice(vendor: 1, product: 2, location: 3, name: "Private")]
        prefs.dataByKey["usbGroup"] = try JSONEncoder().encode(group)
        let usb = DeskDiagnostics.follow(
            prefs,
            bluetooth: {
                XCTFail()
                return nil
            }, usb: { group })
        XCTAssertFalse(usb.warning)
        XCTAssertFalse(usb.detail.contains("Private"))
        XCTAssertTrue(DeskDiagnostics.follow(prefs, usb: { [] }).warning)
    }
}
