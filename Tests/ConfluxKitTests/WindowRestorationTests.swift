import AppKit
import XCTest

@testable import ConfluxKit

final class WindowRestorationTests: XCTestCase {
    typealias Display = WindowRestorationDisplay
    typealias Record = WindowRestorationRecord
    private let id = UUID()
    private let frame = CGRect(x: 200, y: 140, width: 500, height: 350)
    private var display: Display {
        Display(
            id: id, bounds: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            visible: CGRect(x: 0, y: 40, width: 1920, height: 1000))
    }
    private final class Window: WindowRestorationTarget {
        var frame: CGRect?
        var requests = 0
        var ignore = false
        init(_ frame: CGRect) { self.frame = frame }
        func readFrame() -> CGRect? { frame }
        func apply(_ frame: CGRect, from current: CGRect, valid: () -> Bool) -> Bool {
            requests += 1
            if !ignore { self.frame = frame }
            return true
        }
    }

    func testConvertsCocoaToAXCoordinatesAndKeepsVisibleBounds() throws {
        XCTAssertEqual(
            Display.accessibilityRect(CGRect(x: -900, y: 1080, width: 800, height: 600), primaryTop: 1080),
            CGRect(x: -900, y: -600, width: 800, height: 600))
        let layout = try XCTUnwrap(WindowRestorationPlacement(frame: frame, displays: [display]))
        let small = Display(
            id: id, bounds: CGRect(x: -500, y: 10, width: 500, height: 330),
            visible: CGRect(x: -480, y: 30, width: 470, height: 290))
        XCTAssertEqual(layout.destination(on: [small]), small.visible)
        let large = Display(
            id: id, bounds: CGRect(x: -1800, y: 0, width: 1800, height: 1200),
            visible: CGRect(x: -1800, y: 20, width: 1700, height: 1150))
        XCTAssertEqual(layout.destination(on: [large]), CGRect(x: -1600, y: 120, width: 500, height: 350))
    }

    func testRejectsInvalidOrAmbiguousWindowsAndScreens() throws {
        for rect in [
            CGRect.null, .zero, .infinite, frame.offsetBy(dx: -300, dy: 0),
            CGRect(x: CGFloat.nan, y: 0, width: 60, height: 150),
        ] {
            XCTAssertNil(Record(target: Window(rect), displays: [display]))
        }
        XCTAssertNil(Record(target: Window(frame), displays: [display, display]))
        let layout = try XCTUnwrap(WindowRestorationPlacement(frame: frame, displays: [display]))
        XCTAssertNil(layout.destination(on: [display, display]))
        XCTAssertNil(layout.destination(on: []))
        XCTAssertNil(
            layout.destination(on: [Display(id: UUID(), bounds: display.bounds, visible: display.visible)]))
    }

    func testDebounceAndExpiryRequireRealScreenChange() {
        var cycle = WindowRestorationCycle(original: [display])
        cycle.update([display], at: 1)
        XCTAssertEqual(cycle.next([display], at: 3), .stop)
        cycle.returned(at: 5)
        XCTAssertEqual(cycle.next([display], at: 7), .wait)
        cycle.update([], at: 8)
        XCTAssertEqual(cycle.next([], at: 10), .wait)
        cycle.update([display], at: 10)
        cycle.update([display], at: 11)
        XCTAssertEqual(cycle.next([display], at: 12), .wait)
        XCTAssertEqual(cycle.next([display], at: 12.5), .restore)
        XCTAssertEqual(cycle.next([display, display], at: 13), .wait)
        XCTAssertEqual(cycle.next([display], at: 17), .stop)
    }

    func testClosedMovedUnchangedAndIgnoredWindows() throws {
        let window = Window(frame)
        let record = try XCTUnwrap(Record(target: window, displays: [display]))
        XCTAssertEqual(record.restore(on: [display], changed: [id], valid: { true }), .unchanged)
        window.frame = nil
        XCTAssertEqual(record.restore(on: [display], changed: [id], valid: { true }), .skipped)
        XCTAssertEqual(window.requests, 0)
        window.frame = frame.offsetBy(dx: 20, dy: 10)
        XCTAssertEqual(record.restore(on: [display], changed: [], valid: { true }), .skipped)
        XCTAssertEqual(record.restore(on: [display], changed: [id], valid: { false }), .skipped)
        XCTAssertEqual(window.requests, 0)
        window.ignore = true
        XCTAssertEqual(record.restore(on: [display], changed: [id], valid: { true }), .skipped)
        XCTAssertEqual(window.requests, 1)
        window.ignore = false
        XCTAssertEqual(record.restore(on: [display], changed: [id], valid: { true }), .restored)
        XCTAssertEqual(window.frame, frame)
    }

    @MainActor
    func testOwnHiddenWindowWithoutAccessibilityAccess() throws {
        guard ProcessInfo.processInfo.environment["CONFLUX_TEST_OWN_WINDOW"] == "1" else {
            throw XCTSkip("Set CONFLUX_TEST_OWN_WINDOW=1 on a Mac with a graphical session.")
        }
        // Exercise real AppKit geometry with a private test window that is
        // never shown. No permission request or interaction with other apps.
        @MainActor final class OwnedWindow: WindowRestorationTarget {
            let window = NSWindow(
                contentRect: CGRect(x: 120, y: 150, width: 320, height: 240),
                styleMask: .borderless, backing: .buffered, defer: true)
            nonisolated func readFrame() -> CGRect? { MainActor.assumeIsolated { window.frame } }
            nonisolated func apply(_ frame: CGRect, from current: CGRect, valid: () -> Bool) -> Bool {
                guard valid() else { return false }
                MainActor.assumeIsolated { window.setFrame(frame, display: false) }
                return true
            }
        }
        _ = NSApplication.shared
        let owned = OwnedWindow()
        let original = owned.window.frame
        let record = try XCTUnwrap(Record(target: owned, displays: [display]))
        owned.window.setFrame(original.offsetBy(dx: 240, dy: 80), display: false)
        XCTAssertNotEqual(owned.window.frame, original)
        XCTAssertEqual(record.restore(on: [display], changed: [id], valid: { true }), .restored)
        XCTAssertEqual(owned.window.frame, original)
        XCTAssertFalse(owned.window.isVisible)
    }
}
