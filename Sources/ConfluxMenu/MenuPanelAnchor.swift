import AppKit
import ConfluxKit
import SwiftUI

/// Attach to the MenuBarExtra content only. Never reposition a key window,
/// a sheet, or the foreground input-sharing window by looking it up globally.
struct MenuPanelAnchor: NSViewRepresentable {
    func makeNSView(context: Context) -> AnchorView { AnchorView() }
    func updateNSView(_ view: AnchorView, context: Context) {}

    final class AnchorView: NSView {
        private var scheduled = false
        private var settled: DispatchWorkItem?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let center = NotificationCenter.default
            center.removeObserver(self)
            settled?.cancel()
            guard let window else { return }
            window.title = "Conflux"
            for name in [NSWindow.didBecomeKeyNotification, NSWindow.didChangeOcclusionStateNotification,
                         NSWindow.didChangeScreenNotification, NSWindow.didChangeBackingPropertiesNotification,
                         NSWindow.didMoveNotification, NSWindow.didResizeNotification] {
                center.addObserver(self, selector: #selector(schedule), name: name, object: window)
            }
            center.addObserver(self, selector: #selector(screenChanged),
                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
            schedule()
        }

        @objc private func screenChanged() {
            schedule()
            // The status item may be laid out after the old window moves.
            settled?.cancel()
            let check = DispatchWorkItem { [weak self] in self?.align() }
            settled = check
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: check)
        }

        @objc private func schedule() {
            guard !scheduled else { return }
            scheduled = true
            DispatchQueue.main.async { [weak self] in
                self?.scheduled = false
                self?.align()
            }
        }

        private func align() {
            guard let window, window.isVisible, let screen = window.screen ?? NSScreen.main else { return }
            // SwiftUI renders the menu label offscreen. Locate the actual
            // AppKit button in this process on the panel's current screen.
            let button = NSApp.windows.first {
                $0.level == .statusBar && $0.isVisible && $0.screen == screen
                    && $0.contentView.map(hasButton) == true
            }
            guard let point = MenuPanelPlacement.correction(
                panel: window.frame, screen: screen.frame, visible: screen.visibleFrame,
                button: button?.frame, menuHeight: NSStatusBar.system.thickness)
            else { return }
            window.setFrameOrigin(point)
        }

        private func hasButton(_ view: NSView) -> Bool {
            view is NSStatusBarButton || view.subviews.contains(where: hasButton)
        }
    }
}
