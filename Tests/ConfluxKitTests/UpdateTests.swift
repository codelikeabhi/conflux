import CryptoKit
import XCTest

@testable import ConfluxKit

final class UpdateTests: XCTestCase {
    let payload = Data("sample".utf8)
    func release(
        _ version: String, preview: Bool = false, draft: Bool = false, substitute: Bool = false
    ) -> [String: Any] {
        let name = "Conflux-\(version)-macOS-arm64.zip"
        let repo = substitute ? "https://github.com/others/elsewhere" : SoftwareUpdate.repo
        let hash = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
        return [
            "tag_name": "v" + version, "prerelease": preview, "draft": draft,
            "assets": [
                [
                    "name": name, "size": payload.count, "state": "uploaded", "digest": "sha256:" + hash,
                    "browser_download_url": repo + "/releases/download/v" + version + "/" + name,
                ]
            ],
        ]
    }
    func testChannelsAndNumericOrder() throws {
        let data = try JSONSerialization.data(withJSONObject: [
            release("1.9.2"), release("1.10.0"), release("2.0.0", preview: true),
            release("7.0.0", draft: true),
            release("8.0.4-rc"), release("v3.0.0"), release("12.3.04"), release("5.3.1/../bad"),
        ])
        XCTAssertEqual(
            try SoftwareUpdate.select(data, after: "1.9.1", previews: false)?.version, "1.10.0")
        XCTAssertEqual(
            try SoftwareUpdate.select(data, after: "1.9.1", previews: true)?.version, "2.0.0")
        XCTAssertNil(try SoftwareUpdate.select(data, after: "2.0.0", previews: true))
        XCTAssertNil(ReleaseVersion("-1.0.0"))
        XCTAssertNil(ReleaseVersion("2.0.0.1"))
        XCTAssertNil(ReleaseVersion("2..0"))
    }
    func testStableMayBeOnALaterPage() async throws {
        let first = try JSONSerialization.data(
            withJSONObject: Array(repeating: release("3.0.0", preview: true), count: 100))
        let next = try JSONSerialization.data(withJSONObject: [release("2.9.9")])
        let match = try await SoftwareUpdate.check(after: "1.8.0", previews: false) {
            $0 == 1 ? first : next
        }
        XCTAssertEqual(match?.version, "2.9.9")
        do {
            _ = try await SoftwareUpdate.check(after: "1.8.0", previews: false) { _ in first }
            XCTFail("An incomplete feed must not be treated as current")
        } catch let e as MonitorError {
            XCTAssertTrue(e.description.contains("too large"))
        }
    }

    func testRejectSpoofsAndUnsafeRedirects() throws {
        let bad = try JSONSerialization.data(withJSONObject: [release("3.0.0", substitute: true)])
        XCTAssertThrowsError(try SoftwareUpdate.select(bad, after: "1.0.0", previews: true))
        for url in [
            "https://github.com.evil.test/", "https://github.com:888/", "http://github.com/",
            "https://fake@github.com",
        ] {
            XCTAssertFalse(SoftwareUpdate.trusted(URL(string: url)))
        }
        XCTAssertTrue(
            SoftwareUpdate.trusted(URL(string: "https://release-assets.githubusercontent.com/path")))
    }
    func testVerifyAndQuarantine() throws {
        let data = try JSONSerialization.data(withJSONObject: [release("2.1.1")])
        let update = try XCTUnwrap(SoftwareUpdate.select(data, after: "1.0.0", previews: true))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        XCTAssertThrowsError(try update.save(Data("tamper".utf8), in: folder))
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
        let url = try update.save(payload, in: folder)
        XCTAssertEqual(try Data(contentsOf: url), payload)
        XCTAssertGreaterThan(getxattr(url.path, "com.apple.quarantine", nil, 0, 0, 0), 0)
        XCTAssertThrowsError(try update.save(payload, in: folder))
    }
}
