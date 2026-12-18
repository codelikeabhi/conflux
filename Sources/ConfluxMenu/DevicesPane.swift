import ConfluxKit
import SwiftUI

struct DevicesPane: View {
    @ObservedObject var devices: DeviceManager
    let busy: Bool
    let mode: DisplayModeManager?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 3) {
                ForEach(DeviceManager.Mode.allCases, id: \.self) { choice in
                    Button {
                        devices.select(choice)
                    } label: {
                        Text(choice.rawValue).fontWeight(.medium)
                            .frame(maxWidth: .infinity, minHeight: 28)
                    }.buttonStyle(PanelButton(selected: devices.mode == choice))
                }
            }
            .padding(3).background(Color.primary.opacity(0.075), in: RoundedRectangle(cornerRadius: 10))
            if devices.mode == .network {
                network
            } else {
                peripheral("Kreo Swarm", "keyboard", devices.pair?.keyboard)
                peripheral("Amkette XS Flow", "computermouse", devices.pair?.mouse)
                Divider()
                if devices.mode == .off {
                    Text(
                        "Automatic switching is off. Select Bluetooth to follow both devices or Network to send input to a Linux receiver."
                    )
                    .foregroundStyle(.secondary)
                } else {
                    Text(bluetoothHint).foregroundStyle(.secondary)
                }
            }
        }
        .font(.system(size: 12))
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { devices.sample() }
    }

    private var bluetoothHint: String {
        if let error = devices.message { return error }
        if mode != .single { return "Display switching pauses outside Single mode." }
        if devices.following.expectingReturn {
            return "Switch both devices back to the Mac for USB-C. Linux connection can’t be verified."
        }
        if devices.following.awaitingConfirmation {
            return "Checking both devices before switching to HDMI 1…"
        }
        if devices.following.waitingForSecond {
            return "Switch the other device to Linux within 20 seconds of the first."
        }
        if !devices.following.ready {
            return "Return both devices to the Mac. When ready, switch them to Linux about three seconds apart."
        }
        return
            "Switch one device to Linux, wait three seconds, then switch the other. Sleeping devices can also disconnect."
    }

    private func peripheral(_ name: String, _ icon: String, _ connected: Bool?) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 15)).frame(width: 22)
            Text(name).fontWeight(.medium)
            Spacer()
            Circle().fill(connected == true ? Color.green : .secondary).frame(width: 7, height: 7)
            Text(connected.map { $0 ? "On Mac" : "Away" } ?? "Unknown").foregroundStyle(.secondary)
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
                Text("Verify this Mac’s SHA-256 on Linux").foregroundStyle(.secondary)
                Text(String(local.fingerprint.prefix(32)) + "\n" + String(local.fingerprint.suffix(32)))
                    .font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                if devices.status == .connected {
                    HStack {
                        Button("Send to Linux") { devices.begin() }
                            .disabled(busy || mode == nil)
                        Spacer()
                        Text("Return with ⌃ Esc").foregroundStyle(.secondary)
                    }
                } else {
                    Text("Use Deskflow in client mode with TLS and fingerprint checks enabled.")
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("Linux receiver").fontWeight(.semibold)
                Text(
                    "Use Deskflow on Linux with TLS enabled. Enter its SHA-256 certificate fingerprint below."
                ).foregroundStyle(.secondary)
                HStack {
                    TextField("Linux SHA-256 fingerprint", text: $devices.pin)
                    Button("Paste") {
                        if let text = NSPasteboard.general.string(forType: .string),
                            let pin = SharingIdentity.normalize(text)
                        {
                            devices.pin = pin
                            devices.message = nil
                        } else {
                            devices.message = "Copy only the 64 hex digits, with or without colons."
                        }
                    }
                }
                HStack {
                    Button("Start listening") { devices.startListening() }
                        .disabled(SharingIdentity.normalize(devices.pin) == nil)
                    Spacer()
                    Button("Forget") {
                        devices.pin = ""
                        devices.message = nil
                        UserDefaults.standard.removeObject(forKey: "receiverPin")
                    }.disabled(devices.pin.isEmpty)
                }
                if devices.message == nil {
                    Text("Once paired, selecting Linux sends input. Control + Escape returns to the Mac.")
                        .foregroundStyle(.secondary)
                }
            }
            if let problem = devices.message {
                Text(problem).foregroundStyle(.orange).lineLimit(2)
            }
        }.controlSize(.small)
    }
}
