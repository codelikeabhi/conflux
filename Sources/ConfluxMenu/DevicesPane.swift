import ConfluxKit
import SwiftUI

struct DevicesPane: View {
    @ObservedObject var devices: DeviceManager
    let busy: Bool
    let mode: DisplayModeManager?
    var standard = false
    @Environment(\.colorScheme) private var scheme
    @FocusState private var editingPin: Bool
    private var detail: Color { Color(white: scheme == .dark ? 0.84 : 0.29) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 3) {
                ForEach(DeviceManager.Mode.allCases.filter { !standard || $0 != .network }, id: \.self) {
                    choice in
                    Button {
                        devices.select(choice)
                    } label: {
                        Text(choice.rawValue).font(.system(size: 13, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 28)
                    }.buttonStyle(PanelButton(selected: devices.mode == choice))
                }
            }
            .padding(3).background(
                Color.primary.opacity(0.075),
                in: RoundedRectangle(cornerRadius: PanelButton.radius + 3, style: .continuous))
            if devices.mode == .network {
                network
            } else {
                peripheral(true, devices.keyboard, devices.pair?.keyboard)
                peripheral(false, devices.mouse, devices.pair?.mouse)
                Divider()
                if devices.mode == .off {
                    Text(
                        standard
                            ? "Select Bluetooth to follow both devices after testing your inputs."
                            : "Automatic switching is off. Select Bluetooth to follow both devices or Network to send input to a Linux receiver."
                    )
                    .foregroundStyle(detail)
                } else {
                    Text(bluetoothHint).foregroundStyle(detail)
                }
            }
        }
        .font(.system(size: 12))
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { devices.sample() }
    }

    private var bluetoothHint: String {
        if let error = devices.message { return error }
        if devices.pair == nil { return "Connect and select one distinct Bluetooth keyboard and mouse." }
        if standard && devices.arrivalOnly {
            return "This Mac requests its input only when both devices return."
        }
        if !standard && mode != .single { return "Display switching pauses outside Single mode." }
        if devices.following.expectingReturn {
            return "Switch both devices back to the Mac to return to its input."
        }
        if devices.following.awaitingConfirmation {
            return "Checking both devices before switching inputs…"
        }
        if devices.following.waitingForSecond {
            return "Switch the other device within 20 seconds of the first."
        }
        if !devices.following.ready {
            return "Return both devices to the Mac. When ready, switch them about three seconds apart."
        }
        return
            "Switch one device, wait three seconds, then switch the other. Sleeping devices can also disconnect."
    }

    private func peripheral(_ keyboard: Bool, _ selected: Peripheral?, _ connected: Bool?) -> some View {
        let icon = keyboard ? "keyboard" : "computermouse"
        let options = devices.available.filter { item in
            item.keyboard == keyboard && devices.available.filter({ $0.id == item.id }).count == 1
        }
        return HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 15)).frame(width: 22)
            Menu {
                ForEach(options) { item in
                    Button(item.name + " · " + item.id.prefix(5)) { devices.choose(item) }
                }
                Button("Refresh devices") { devices.sample() }
            } label: {
                Text(selected?.name ?? (keyboard ? "Choose keyboard" : "Choose mouse"))
                    .lineLimit(1)
            }
            .accessibilityLabel(keyboard ? "Keyboard" : "Mouse")
            .controlSize(.small).frame(maxWidth: 188)
            Spacer()
            Circle().fill(connected == true ? Color.green : .secondary).frame(width: 7, height: 7)
            Text(connected.map { $0 ? "On Mac" : "Away" } ?? "Unknown").foregroundStyle(detail)
        }.frame(height: 22)
    }

    private var network: some View {
        VStack(alignment: .leading, spacing: 8) {
            if devices.listening, let local = devices.identity {
                HStack {
                    Text(devices.status == .connected ? "Receiver connected" : "Waiting for Linux")
                        .fontWeight(.semibold)
                    Spacer()
                    Button("Stop") { devices.stopListening() }
                }
                Text("\(devices.host)  ·  TCP 24800").lineLimit(1).truncationMode(.middle)
                Text("Verify this Mac’s SHA-256 on Linux").foregroundStyle(detail)
                Text(String(local.fingerprint.prefix(32)) + "\n" + String(local.fingerprint.suffix(32)))
                    .font(.system(size: 14, weight: .medium, design: .monospaced)).textSelection(.enabled)
                if devices.status == .connected {
                    HStack {
                        Button("Send to Linux") { devices.begin() }
                            .disabled(busy || mode == nil)
                        Spacer()
                        Text("Return with ⌃ Esc").foregroundStyle(detail)
                    }
                } else {
                    Text("Use Deskflow in client mode with TLS and fingerprint checks enabled.")
                        .foregroundStyle(detail)
                }
            } else {
                HStack {
                    Text("Linux SHA-256 fingerprint").font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Button("Paste") {
                        if let text = NSPasteboard.general.string(forType: .string),
                            let pin = SharingIdentity.normalize(text)
                        {
                            devices.pin = pin
                            devices.message = nil
                        } else {
                            devices.message = "Copy 64 hexadecimal digits from Deskflow on Linux."
                        }
                    }
                }
                fingerprintField
                HStack {
                    Button("Start listening") { devices.startListening() }
                        .buttonStyle(PanelButton(selected: true, padded: true))
                        .disabled(SharingIdentity.normalize(devices.pin) == nil)
                        .opacity(SharingIdentity.normalize(devices.pin) == nil ? 0.62 : 1)
                    Spacer()
                    Button("Forget") {
                        devices.pin = ""
                        devices.message = nil
                        UserDefaults.standard.removeObject(forKey: "receiverPin")
                    }.disabled(devices.pin.isEmpty)
                }
                if devices.message == nil {
                    Text(pinHint).foregroundStyle(detail).lineLimit(2)
                }
            }
            if let problem = devices.message {
                Text(problem).foregroundStyle(.orange).lineLimit(2)
            }
        }.font(.system(size: 13))
    }

    private var pinHint: String {
        if devices.pin.isEmpty {
            return "Copy the certificate fingerprint from Deskflow on Linux. Keep TLS enabled."
        }
        if SharingIdentity.normalize(devices.pin) != nil {
            return "64 digits entered. Check both lines before starting. Control + Escape returns to the Mac."
        }
        let digits = devices.pin.filter { !$0.isWhitespace && $0 != ":" }
        if !digits.allSatisfy({ $0.isASCII && $0.isHexDigit }) {
            return "Use only digits 0–9 and letters A–F. Colons are optional."
        }
        return "\(digits.count) of 64 digits entered."
    }

    private var fingerprintField: some View {
        let field = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let binding = Binding<String>(
            get: {
                if let pin = SharingIdentity.normalize(devices.pin) {
                    return String(pin.prefix(32)) + "\n" + String(pin.suffix(32))
                }
                return devices.pin
            },
            set: { text in
                devices.message = nil
                devices.pin = SharingIdentity.normalize(text) ?? text
            })
        return TextEditor(text: binding)
            .focused($editingPin)
            .font(.system(size: 14, weight: .medium, design: .monospaced))
            .foregroundStyle(scheme == .dark ? Color.white : Color.black)
            .scrollContentBackground(.hidden)
            .padding(.horizontal, 6).padding(.vertical, 7)
            .frame(maxWidth: .infinity, minHeight: 54, maxHeight: 54)
            .background(scheme == .dark ? Color(white: 0.075) : .white, in: field)
            .overlay(
                field.strokeBorder(
                    editingPin ? Color.accentColor : detail.opacity(0.65),
                    lineWidth: editingPin ? 2 : 1
                ).allowsHitTesting(false)
            )
            .accessibilityLabel("Linux SHA-256 certificate fingerprint")
            .accessibilityHint("Enter the 64 hexadecimal digits shown by Deskflow.")
    }
}
