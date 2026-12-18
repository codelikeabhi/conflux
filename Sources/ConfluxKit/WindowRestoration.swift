import CoreGraphics
import Foundation

/// Coordinates are in global accessibility points, with Y increasing downward.
public struct WindowRestorationDisplay: Equatable {
    public let id: UUID
    public let bounds: CGRect
    public let visible: CGRect

    public init(id: UUID, bounds: CGRect, visible: CGRect) {
        self.id = id
        self.bounds = bounds
        self.visible = visible
    }

    public static func accessibilityRect(_ frame: CGRect, primaryTop: CGFloat) -> CGRect {
        CGRect(x: frame.minX, y: primaryTop - frame.maxY, width: frame.width, height: frame.height)
    }
}

extension CGRect {
    fileprivate var validWindowRect: Bool {
        [origin.x, origin.y, size.width, size.height].allSatisfy { $0.isFinite && abs($0) < 1_000_000 }
            && size.width > 0 && size.height > 0
    }
}

public struct WindowRestorationPlacement {
    public let display: WindowRestorationDisplay
    private let frame: CGRect

    // Deliberately skip windows spanning screens. Accept slight overlap with
    // a Dock or menu bar and clamp into the usable area on the return trip.
    public init?(frame: CGRect, displays: [WindowRestorationDisplay]) {
        guard frame.validWindowRect else { return nil }
        let owners = displays.filter { $0.bounds.contains(frame) }
        guard owners.count == 1, let owner = owners.first,
            displays.filter({ $0.id == owner.id }).count == 1,
            owner.visible.validWindowRect, owner.bounds.contains(owner.visible)
        else { return nil }
        self.display = owner
        self.frame = frame
    }

    public func destination(on displays: [WindowRestorationDisplay]) -> CGRect? {
        let candidates = displays.filter { $0.id == display.id }
        guard candidates.count == 1, let screen = candidates.first,
            screen.bounds.validWindowRect, screen.visible.validWindowRect,
            screen.bounds.contains(screen.visible)
        else { return nil }
        let usable = screen.visible
        let width = min(usable.width, frame.width)
        let height = min(usable.height, frame.height)
        let x = usable.minX + frame.minX - display.visible.minX
        let y = usable.minY + frame.minY - display.visible.minY
        return CGRect(
            x: max(usable.minX, min(x, usable.maxX - width)),
            y: max(usable.minY, min(y, usable.maxY - height)), width: width, height: height)
    }

    public static func near(_ a: CGRect, _ b: CGRect) -> Bool {
        a.validWindowRect && b.validWindowRect && abs(a.minX - b.minX) <= 1 && abs(a.minY - b.minY) <= 1
            && abs(a.width - b.width) <= 1 && abs(a.height - b.height) <= 1
    }
}

/// A return must complete and the original screen must have disappeared or
/// changed geometry. A plain input switch should never undo normal window edits.
public struct WindowRestorationCycle {
    public let original: [WindowRestorationDisplay]
    public private(set) var changed: Set<UUID> = []
    private var settled: TimeInterval = 0
    private var expires: TimeInterval?
    public init(original: [WindowRestorationDisplay]) { self.original = original }

    public mutating func update(_ displays: [WindowRestorationDisplay], at time: TimeInterval) {
        for display in original {
            let matches = displays.filter { $0.id == display.id }
            if matches.count != 1 || matches.first?.bounds != display.bounds { changed.insert(display.id) }
        }
        settled = time + 1.5
    }

    public mutating func returned(at time: TimeInterval) {
        settled = time + 1.5
        expires = time + 12
    }

    public enum Step: Equatable { case wait, restore, stop }
    public func next(_ displays: [WindowRestorationDisplay], at time: TimeInterval) -> Step {
        guard let expires, time < expires else { return .stop }
        guard time >= settled, !changed.isEmpty else { return .wait }
        for id in changed where displays.filter({ $0.id == id }).count != 1 { return .wait }
        return .restore
    }
}

/// Hold the original window object itself across the round trip. No fallback
/// matching by application name, title, process ID or array index.
public protocol WindowRestorationTarget: AnyObject {
    func readFrame() -> CGRect?
    func apply(_ frame: CGRect, from current: CGRect, valid: () -> Bool) -> Bool
}

public struct WindowRestorationRecord {
    private let target: WindowRestorationTarget
    private let placement: WindowRestorationPlacement
    public init?(target: WindowRestorationTarget, displays: [WindowRestorationDisplay]) {
        guard let frame = target.readFrame(),
            let placement = WindowRestorationPlacement(frame: frame, displays: displays)
        else { return nil }
        self.target = target
        self.placement = placement
    }

    public enum Result: Equatable { case unchanged, skipped, restored }
    public func restore(
        on screens: [WindowRestorationDisplay], changed: Set<UUID>,
        valid: () -> Bool
    ) -> Result {
        guard valid(), changed.contains(placement.display.id),
            let frame = placement.destination(on: screens),
            let before = target.readFrame(), before.validWindowRect
        else { return .skipped }
        if WindowRestorationPlacement.near(before, frame) { return .unchanged }
        guard valid(), target.apply(frame, from: before, valid: valid),
            let actual = target.readFrame(), WindowRestorationPlacement.near(actual, frame)
        else { return .skipped }
        return .restored
    }
}
