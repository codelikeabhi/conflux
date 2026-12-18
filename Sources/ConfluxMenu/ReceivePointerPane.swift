import ConfluxKit
import SwiftUI

struct ReceivePointerPane: View {
    @ObservedObject var devices: DeviceManager
    @ObservedObject var receiver: PointerReceiver
    let back: () -> Void
    @State private var address = ""
    @State private var pin = ""
    @State private var next = false
    @State private var approve = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if receiver.running {
                Label(receiver.message, systemImage: "computermouse.fill").font(.headline)
                Text("Only mouse events are accepted. Switching the keyboard away ends the trip.")
                Button("Stop Receiving") { receiver.stop(); back() }
            } else if approve, let keyboard = devices.keyboard {
                Label("Allow Mouse Control?", systemImage: "computermouse").font(.headline)
                Text("The sender can move and click on this Mac when \(keyboard.name) connects. Only approve a sender you trust.")
                    .fixedSize(horizontal: false, vertical: true)
                if !receiver.message.isEmpty { Text(receiver.message).foregroundStyle(.secondary) }
                HStack {
                    Button("Cancel") { receiver.stop(); back() }
                    Spacer()
                    Button("Allow One Trip") {
                        receiver.start(address: address, pin: pin, keyboard: keyboard)
                    }.buttonStyle(PanelButton(selected: true, padded: true))
                }
            } else if next {
                TextField("Sender hostname or IP", text: $address)
                    .textFieldStyle(.roundedBorder)
                Text("Sender SHA-256 Fingerprint").fontWeight(.medium)
                FingerprintField(pin: $pin)
                HStack {
                    Button("Back") { next = false }
                    Spacer()
                    Button("Review Access") { approve = true }
                        .disabled(!ClipboardSync.validHost(address) || SharingIdentity.normalize(pin) == nil)
                }
            } else {
                HStack {
                    Text("Receive Mouse").font(.headline)
                    Spacer()
                    DeviceSelector(devices: devices, keyboard: true).frame(width: 170)
                }
                Text(receiver.message.isEmpty ? "Enter this fingerprint on the sender." : receiver.message)
                Text(String(receiver.fingerprint.prefix(32)) + "\n" + String(receiver.fingerprint.suffix(32)))
                    .font(.system(size: 14, weight: .medium, design: .monospaced)).textSelection(.enabled)
                HStack {
                    Button("Cancel") { receiver.stop(); back() }
                    Spacer()
                    Button("Next") { next = true }
                        .disabled(devices.keyboard == nil || receiver.fingerprint.isEmpty)
                }
            }
        }.font(.system(size: 13))
    }
}
