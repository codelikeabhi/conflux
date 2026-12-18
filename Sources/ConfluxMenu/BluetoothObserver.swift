import ConfluxKit
import Foundation
import IOKit

// All callbacks run on the main queue. Drain each iterator to rearm it.
final class BluetoothObserver {
    private let port: IONotificationPortRef
    private var iterators: [io_iterator_t] = []
    private let changed: () -> Void

    init?(changed: @escaping () -> Void) {
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return nil }
        self.port = port
        self.changed = changed
        IONotificationPortSetDispatchQueue(port, .main)
        for event in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var iterator: io_iterator_t = 0
            let result = IOServiceAddMatchingNotification(
                port, event, IOServiceMatching("IOHIDUserDevice"),
                { context, iterator in
                    guard let context else { return }
                    let owner = Unmanaged<BluetoothObserver>.fromOpaque(context).takeUnretainedValue()
                    owner.drain(iterator)
                    owner.changed()
                }, Unmanaged.passUnretained(self).toOpaque(), &iterator)
            guard result == KERN_SUCCESS else { return nil }
            iterators.append(iterator)
            drain(iterator)
        }
    }

    private func drain(_ iterator: io_iterator_t) {
        while case let entry = IOIteratorNext(iterator), entry != 0 { IOObjectRelease(entry) }
    }

    deinit {
        IONotificationPortDestroy(port)
        iterators.forEach { IOObjectRelease($0) }
    }
}
