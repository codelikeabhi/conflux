import CoreGraphics

/// All rectangles are in AppKit's global, bottom-up coordinate system.
/// Do not cache a screen height across mode changes.
public enum MenuPanelPlacement {
    public static func correction(
        panel: CGRect, screen: CGRect, visible: CGRect, button: CGRect?, menuHeight: CGFloat
    ) -> CGPoint? {
        let usable = screen.intersection(visible)
        guard !usable.isEmpty, panel.width > 0, panel.height > 0,
            panel.width <= usable.width, panel.height <= usable.height else { return nil }

        // With an automatically hidden menu bar, visibleFrame can include the
        // bar. Use the revealed button itself when it belongs to this screen.
        let barHeight = max(menuHeight, screen.maxY - usable.maxY)
        let anchor = button.flatMap { rect -> CGRect? in
            guard !rect.isEmpty, screen.contains(CGPoint(x: rect.midX, y: rect.midY)),
                rect.maxY >= screen.maxY - 2, rect.minY >= screen.maxY - barHeight - 2
            else { return nil }
            return rect
        }
        let top = min(usable.maxY, anchor?.minY ?? (screen.maxY - menuHeight))
        let x = anchor.map { ($0.midX - panel.width / 2).rounded() } ?? panel.minX
        let origin = CGPoint(x: min(max(x, usable.minX), usable.maxX - panel.width),
                             y: max(usable.minY, top - panel.height))

        // Keep native edge insets and fractional alignment. Returning nil
        // also breaks the feedback loop from NSWindow.didMoveNotification.
        let aligned = abs(panel.minY - origin.y) <= 1 && abs(panel.minX - origin.x) <= 1
        let native = usable.contains(panel) && (0...8).contains(top - panel.maxY)
            && abs(panel.minX - origin.x) <= 8
        return aligned || native ? nil : origin
    }
}

/// In-panel menus use SwiftUI's top-down coordinates. Keep the field visible
/// and scroll whole rows when neither side can fit every option.
public enum SelectorPlacement {
    public static let rowHeight: CGFloat = 35
    public static let padding: CGFloat = 6

    public static func frame(anchor: CGRect, panel: CGSize, count: Int) -> CGRect {
        let gap: CGFloat = 5
        let above = anchor.minY - gap - 9
        let below = panel.height - anchor.maxY - gap - 9
        let rows = min(count, 6, max(1, Int((max(above, below) - 2 * padding) / rowHeight)))
        let height = CGFloat(rows) * rowHeight + 2 * padding
        let width = min(panel.width - 36, max(204, anchor.width))
        let x = min(max(18, anchor.minX), panel.width - width - 18)
        let y = below >= height ? anchor.maxY + gap : anchor.minY - height - gap
        return CGRect(x: x, y: y, width: width, height: height)
    }
}
