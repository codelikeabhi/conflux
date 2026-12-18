import AppKit
import ConfluxKit

// Only this foreground window routes events. No event tap, global key monitor
// or Accessibility permission. Resigning key status ends the session.
final class LinuxWindow: NSWindow {
    private let server: SharingServer
    private var detached = false
    private var previousCursor: CGPoint?
    private var activity: NSObjectProtocol?
    private var modifiers = 0
    private let instruction = NSTextField(labelWithString: "Waiting for the display…")
    var cancel: (() -> Void)?

    init(server: SharingServer) {
        self.server = server
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 154), styleMask: [.titled, .closable],
            backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        title = "Conflux"
        acceptsMouseMovedEvents = true
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        let label = NSTextField(labelWithString: server.pointerReceiver
            ? "Switch your keyboard back to return to the Mac."
            : "Press ⌃ Esc to return to this Mac.")
        instruction.font = .systemFont(ofSize: 16, weight: .semibold)
        let mark = NSImageView(image: Brand.mark ?? NSApp.applicationIconImage)
        mark.imageScaling = .scaleProportionallyUpOrDown
        mark.widthAnchor.constraint(equalToConstant: 36).isActive = true
        mark.heightAnchor.constraint(equalToConstant: 36).isActive = true
        let stack = NSStackView(views: [mark, instruction, label])
        stack.orientation = .vertical
        stack.spacing = 11
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView?.addSubview(stack)
        if let view = contentView {
            NSLayoutConstraint.activate([
                stack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
                stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            ])
        }
        center()
    }

    func begin() -> Bool {
        guard isKeyWindow, NSApp.isActive, server.status == .connected,
            let main = NSScreen.screens.first
        else { return false }
        // Park the pointer over our content so a click cannot target another
        // application while the user is looking at the HDMI picture.
        let cursor = NSEvent.mouseLocation
        previousCursor = CGPoint(x: cursor.x, y: main.frame.maxY - cursor.y)
        let center = CGPoint(x: frame.midX, y: main.frame.maxY - frame.midY)
        guard CGWarpMouseCursorPosition(center) == .success,
            CGAssociateMouseAndMouseCursorPosition(0) == .success
        else { return false }
        detached = true
        NSCursor.hide()
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.idleDisplaySleepDisabled, .userInitiated],
            reason: "Controlling Linux from Conflux")
        instruction.stringValue = server.pointerReceiver
            ? "Sending pointer to Linux" : "Sending keyboard and mouse to Linux"
        server.enter()
        return server.sending
    }

    func finish() {
        cancel = nil
        if detached {
            CGAssociateMouseAndMouseCursorPosition(1)
            NSCursor.unhide()
            detached = false
        }
        if let previousCursor { CGWarpMouseCursorPosition(previousCursor) }
        previousCursor = nil
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        server.leave()
        orderOut(nil)
    }

    override func resignKey() {
        super.resignKey()
        cancel?()
    }
    override func close() {
        cancel?()
        super.close()
    }

    override func sendEvent(_ event: NSEvent) {
        guard isKeyWindow, NSApp.isActive, cancel != nil else {
            super.sendEvent(event)
            return
        }
        if event.type == .keyDown && event.keyCode == 53 && event.modifierFlags.contains(.control) {
            cancel?()
            return
        }
        guard server.sending else {
            if event.type != .keyDown && event.type != .keyUp { super.sendEvent(event) }
            return
        }
        if server.pointerReceiver && [.keyDown, .keyUp, .flagsChanged].contains(event.type) { return }
        switch event.type {
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            server.move(dx: Int(event.deltaX.rounded()), dy: Int(event.deltaY.rounded()))
        case .scrollWheel:
            let scale: CGFloat = event.hasPreciseScrollingDeltas ? 4 : 120
            server.scroll(
                dx: Int((event.scrollingDeltaX * scale).rounded()),
                dy: Int((event.scrollingDeltaY * scale).rounded()))
        case .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp:
            let buttons = [1, 3, 2, 4, 5]
            if buttons.indices.contains(event.buttonNumber) {
                server.mouseButton(
                    buttons[event.buttonNumber],
                    down: [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(event.type))
            }
        case .flagsChanged:
            for (flag, bit, symbol, code) in Self.modifierKeys {
                let down = event.modifierFlags.contains(flag)
                if down != (modifiers & bit != 0) {
                    modifiers ^= bit
                    server.key(code: code, symbol: symbol, mask: modifiers, down: down)
                }
            }
        case .keyDown, .keyUp:
            let chars = event.characters(
                byApplyingModifiers: event.modifierFlags.intersection([.shift, .capsLock]))
            let scalar = chars?.unicodeScalars.first?.value ?? 0
            let printable = (32...0xd7ff).contains(scalar) ? Int(scalar) : 0
            server.key(
                code: Int(event.keyCode), symbol: Self.special[event.keyCode] ?? printable,
                mask: modifiers, down: event.type == .keyDown)
        default: super.sendEvent(event)
        }
    }

    private static let modifierKeys: [(NSEvent.ModifierFlags, Int, Int, Int)] = [
        (.shift, 1, 0xefe1, 56), (.control, 2, 0xefe3, 59), (.option, 4, 0xefe9, 58),
        (.command, 16, 0xefeb, 55),
    ]
    private static let special: [UInt16: Int] = [
        51: 0xef08, 48: 0xef09, 36: 0xef0d, 76: 0xef0d, 53: 0xef1b, 117: 0xefff,
        115: 0xef50, 123: 0xef51, 126: 0xef52, 124: 0xef53, 125: 0xef54, 116: 0xef55, 121: 0xef56,
        119: 0xef57,
        122: 0xefbe, 120: 0xefbf, 99: 0xefc0, 118: 0xefc1, 96: 0xefc2, 97: 0xefc3,
        98: 0xefc4, 100: 0xefc5, 101: 0xefc6, 109: 0xefc7, 103: 0xefc8, 111: 0xefc9,
    ]
}
