import XCTest
@testable import ConfluxKit

final class MenuPanelPlacementTests: XCTestCase {
    private let pbp = CGRect(x: 0, y: 0, width: 1720, height: 1440)
    private let full = CGRect(x: 0, y: 0, width: 3440, height: 1440)
    private let detached = CGRect(x: 1259, y: 654, width: 356, height: 396)

    private func origin(_ frame: CGRect, _ screen: CGRect, _ x: CGFloat?, _ visible: CGRect? = nil) -> CGPoint? {
        let bar = x.map { CGRect(x: $0 - 20, y: screen.maxY - 30, width: 40, height: 30) }
        return MenuPanelPlacement.correction(
            panel: frame, screen: screen, visible: visible ?? screen.insetBy(dx: 0, dy: 30),
            button: bar, menuHeight: 30)
    }

    func testPBPGapAndRepeatedLayoutChanges() throws {
        var frame = detached
        XCTAssertEqual(pbp.maxY - frame.maxY, 390)
        for _ in 0..<5 {
            for screen in [pbp, full] {
                let x = screen.maxX - 427
                frame.origin = try XCTUnwrap(origin(frame, screen, x))
                XCTAssertEqual(frame.midX, x)
                XCTAssertEqual(screen.maxY - frame.maxY, 30)
                XCTAssertNil(origin(frame, screen, x))
            }
        }
    }

    func testClamshellFallbackThenPBPWithLateStatusItem() throws {
        let fallback = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        var panel = detached
        // The stale origin was valid on the temporary 1080p desktop.
        XCTAssertNil(origin(panel, fallback, nil))
        panel.origin = try XCTUnwrap(origin(panel, pbp, nil))
        XCTAssertEqual(panel.minX, detached.minX)
        XCTAssertEqual(pbp.maxY - panel.maxY, 30)
        // A later status item layout provides the correct horizontal position.
        panel.origin = try XCTUnwrap(origin(panel, pbp, 1077))
        XCTAssertEqual(panel.minX, 899)
        XCTAssertNil(origin(panel, pbp, 1077))
    }

    func testOtherScreenAndSideDock() throws {
        let screen = CGRect(x: -1720, y: -240, width: 1720, height: 1080)
        let usable = CGRect(x: -1640, y: -240, width: 1640, height: 1050)
        XCTAssertEqual(origin(detached, screen, -1690, usable), CGPoint(x: -1640, y: 414))
        XCTAssertEqual(origin(detached, screen, -30, usable), CGPoint(x: -356, y: 414))
        XCTAssertEqual(origin(detached, screen, 200, usable), origin(detached, screen, nil, usable))
    }

    func testHiddenBarMissingAnchorAndNativeInsets() {
        XCTAssertEqual(origin(detached, pbp, nil, pbp), CGPoint(x: 1259, y: 1014))
        XCTAssertEqual(origin(detached, pbp, 600, pbp), CGPoint(x: 422, y: 1014))
        XCTAssertNil(origin(CGRect(x: 6, y: 1010, width: 356, height: 396), pbp, 60))
        XCTAssertNil(origin(detached, pbp, 600, .zero))
        XCTAssertNil(origin(detached, pbp, 600, CGRect(x: 0, y: 0, width: 300, height: 900)))
    }
}

final class SelectorPlacementTests: XCTestCase {
    func testMenuStaysInsidePanelAndClearOfField() {
        let panel = CGRect(x: 0, y: 0, width: 356, height: 396)
        for count in [1, 2, 5, 6, 40] {
            for y in stride(from: 70, to: 325, by: 5) {
                for anchor in [CGRect(x: 30, y: y, width: 296, height: 30),
                               CGRect(x: 270, y: y, width: 68, height: 30)] {
                    let menu = SelectorPlacement.frame(anchor: anchor, panel: panel.size, count: count)
                    XCTAssertTrue(panel.insetBy(dx: 18, dy: 9).contains(menu))
                    XCTAssertFalse(menu.intersects(anchor))
                    XCTAssertEqual(menu.maxX, anchor.maxX)
                    let rows = (menu.height - 2 * SelectorPlacement.padding) / SelectorPlacement.rowHeight
                    XCTAssertEqual(rows, rows.rounded())
                    XCTAssertTrue((1...min(count, 6)).contains(Int(rows)))
                }
            }
        }
    }
}
