import Carbon
import ConfluxKit
import SwiftUI

enum Shortcut: Int, CaseIterable, Identifiable {
    case mac = 1
    case linux, pbp, closePIP
    var id: Int { rawValue }
    var title: String { ["USB-C", "HDMI 1", "Toggle PBP", "Close PIP"][rawValue - 1] }
    var action: Action { [.input(.usbC), .input(.hdmi1), .togglePBP, .closePIP][rawValue - 1] }
}

final class KeyboardShortcutManager: ObservableObject {
    static let keys = ["Off", "1", "2", "3", "4", "5", "6", "7", "8", "9", "M", "L", "P", "U", "H", "I"]
    static let codes = [
        0, kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
        kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9, kVK_ANSI_M,
        kVK_ANSI_L, kVK_ANSI_P, kVK_ANSI_U, kVK_ANSI_H, kVK_ANSI_I,
    ]
    @Published var selected: [Shortcut: Int] = [:]
    @Published var warning: String?
    private var refs: [Shortcut: EventHotKeyRef] = [:]
    private var handler: EventHandlerRef?
    var invoke: ((Action) -> Void)?

    init() {
        var event = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let result = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, context in
                guard let context, let event else { return OSStatus(eventNotHandledErr) }
                var key = EventHotKeyID()
                guard
                    GetEventParameter(
                        event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                        nil, MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr,
                    key.signature == 0x4346_4C58,
                    let shortcut = Shortcut(rawValue: Int(key.id))
                else { return OSStatus(eventNotHandledErr) }
                Unmanaged<KeyboardShortcutManager>.fromOpaque(context).takeUnretainedValue().invoke?(
                    shortcut.action)
                return noErr
            }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard result == noErr else {
            warning = "Global shortcuts unavailable."
            return
        }
        for item in Shortcut.allCases {
            let saved = UserDefaults.standard.object(forKey: item.title) as? Int
            let defaultKey: Int
            switch item {
            case .mac, .linux: defaultKey = item.rawValue
            case .pbp: defaultKey = 12
            case .closePIP: defaultKey = 15
            }
            bind(item, to: saved ?? defaultKey)
        }
    }

    func bind(_ item: Shortcut, to index: Int) {
        guard Self.keys.indices.contains(index), selected[item] != index else { return }
        var replacement: EventHotKeyRef?
        if index > 0 {
            let id = EventHotKeyID(signature: 0x4346_4C58, id: UInt32(item.id))
            guard
                RegisterEventHotKey(
                    UInt32(Self.codes[index]), UInt32(controlKey | optionKey | cmdKey),
                    id, GetApplicationEventTarget(), 0, &replacement) == noErr
            else {
                warning = "\(item.title) shortcut unavailable. Choose another key."
                return
            }
        }
        if let old = refs[item] { UnregisterEventHotKey(old) }
        refs[item] = replacement
        selected[item] = index
        UserDefaults.standard.set(index, forKey: item.title)
        warning = nil
    }
    deinit {
        refs.values.forEach { UnregisterEventHotKey($0) }
        if let handler { RemoveEventHandler(handler) }
    }
}
