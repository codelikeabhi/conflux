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
