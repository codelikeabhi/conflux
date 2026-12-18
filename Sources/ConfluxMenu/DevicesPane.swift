import ConfluxKit
import SwiftUI

struct DevicesPane: View {
    @ObservedObject var devices: DeviceManager
    let busy: Bool
    let mode: DisplayModeManager?
    var standard = false
    @Environment(\.colorScheme) private var scheme
    private var detail: Color { Color(white: scheme == .dark ? 0.84 : 0.29) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 3) {
                ForEach(DeviceManager.Mode.allCases.filter { !devices.arrivalOnly || $0 != .network }, id: \.self) {
                    choice in
                    Button {
                        devices.select(choice)
                        if choice == .off { devices.sample() }
                    } label: {
                        Text(choice.rawValue).font(.system(size: 13, weight: .semibold))
                            .lineLimit(1).minimumScaleFactor(0.92)
                            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 30)
                    }.buttonStyle(PanelButton(selected: devices.mode == choice))
                    .accessibilityAddTraits(devices.mode == choice ? .isSelected : [])
                }
            }
            .padding(3).background(
                Color.primary.opacity(0.075),
                in: RoundedRectangle(cornerRadius: PanelButton.radius + 3, style: .continuous))
            // Keep the selector fixed as instructions and device counts change.
            ViewThatFits(in: .vertical) {
                detailPane
                ScrollView { detailPane }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.vertical, 14)
        .font(.system(size: 13))
        .onAppear { if devices.mode != .usb { devices.sample() } }
    }

    @ViewBuilder private var detailPane: some View {
        switch devices.mode {
        case .network:
            network
        case .usb:
            usb
        case .off, .bluetooth:
            VStack(alignment: .leading, spacing: 14) {
                PanelRows {
                    peripheral(true, devices.keyboard, devices.pair?.keyboard).frame(height: 49)
                    Divider()
                    peripheral(false, devices.mouse, devices.pair?.mouse).frame(height: 49)
                }
                Text(devices.mode == .off ? "Switch inputs manually." : bluetoothHint)
                    .foregroundStyle(detail).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity).multilineTextAlignment(.center)
            }
        }
    }

    private func usbStep(_ title: String, hint: String, learning: Bool) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            HStack(spacing: 12) {
                Image(systemName: "laptopcomputer")
                Image(systemName: learning ? "arrow.left.arrow.right" : "cable.connector.horizontal")
                    .font(.system(size: 21, weight: .medium)).foregroundStyle(Color.accentColor)
                Image(systemName: "desktopcomputer")
            }
            .font(.system(size: 28, weight: .light))
            .accessibilityHidden(true)
            .frame(height: 34)
            Text(title).font(.system(size: 15, weight: .semibold)).padding(.top, 8)
            Text(hint).foregroundStyle(detail)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 10).padding(.top, 5)
            Spacer(minLength: 12)
            Button {
                if learning { devices.stopUSB() } else { devices.learnUSB() }
            } label: {
                Text(learning ? "Cancel" : "Learn Switch")
                    .fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 38)
            }.buttonStyle(PanelButton(selected: !learning, tile: true))
        }
        .frame(maxWidth: .infinity)
    }

    private var usb: some View {
        let learned = !devices.usbChoices.isEmpty
        let group = learned ? devices.usbChoices : devices.usbGroup
        let ready = standard ? devices.standardReady?() == true : mode == .single
        let hint =
            standard ? "Finish monitor setup to enable USB Follow." : "Choose Single to use USB Follow."
        return VStack(alignment: .leading, spacing: 10) {
            if let learning = devices.usbLearning {
                usbStep(
                    learning.waitingForReturn ? "Return to This Mac" : "Switch to the Other Computer",
                    hint: learning.waitingForReturn
                        ? "Switch back and wait for the group to reconnect."
                        : "Press the USB switch and wait 8 seconds. The display stays here.",
                    learning: true)
            } else if group.isEmpty {
                usbStep("USB Switch Follow",
                    hint: devices.message ?? "Connect the switch to this Mac. Eject any storage on the switch before you start.",
                    learning: false)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(group) { item in
                            HStack {
                                Label(item.name, systemImage: "cable.connector.horizontal").lineLimit(1)
                                Spacer()
                                if group.filter({ $0.name == item.name }).count > 1 {
                                    Text(item.port).font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(detail)
                                }
                            }.frame(height: 25)
                        }
                    }
                }
                .frame(height: CGFloat(min(3, group.count)) * 28)
                if devices.usbEnabled {
                    Text(ready ? devices.usbStatus : hint).foregroundStyle(detail)
                    Spacer(minLength: 0)
                    HStack {
                        Button("Pause") { devices.stopUSB() }
                        Spacer()
                        Button("Forget Group") { devices.stopUSB(forget: true) }
                    }
                } else {
                    Text(
                        devices.message
                            ?? (!ready
                                ? hint
                                : devices.arrivalOnly
                                    ? "The display follows this group back to this Mac."
                                    : "Check the group. Unplugging all these devices can also switch the display.")
                    )
                    .foregroundStyle(detail)
                    Spacer(minLength: 0)
                    HStack {
                        Button(learned ? "Cancel" : "Forget Group") { devices.stopUSB(forget: !learned) }
                        Spacer()
                        Button("Enable USB Follow") { devices.enableUSB() }
                            .buttonStyle(PanelButton(selected: ready, padded: true))
                            .disabled(!ready || busy)
                    }
                }
            }
        }.font(.system(size: 13))
    }

    private var bluetoothHint: String {
        if let error = devices.message { return error }
        if devices.pair == nil { return "Choose a keyboard and mouse." }
        if standard && devices.arrivalOnly {
            return "Both devices must return to switch to this Mac."
        }
        if !standard && mode != .single { return "Choose Single to resume switching." }
        if devices.following.expectingReturn {
            return "Switch both devices back to return."
        }
        if devices.following.awaitingConfirmation {
            return "Checking the connection…"
        }
        if devices.following.waitingForSecond {
            return "Switch the second device now."
        }
        if !devices.following.ready {
            return "Reconnect both devices to this Mac."
        }
        return
            "Switch the devices about 3 seconds apart."
    }

    private func peripheral(_ keyboard: Bool, _ selected: Peripheral?, _ connected: Bool?) -> some View {
        let icon = keyboard ? "keyboard" : "computermouse"
        let options = devices.available.filter { item in
            item.keyboard == keyboard && devices.available.filter({ $0.id == item.id }).count == 1
        }
        return HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 15)).frame(width: 20).foregroundStyle(Color.accentColor)
            Menu {
                ForEach(options) { item in
                    Button(item.name + " · " + item.id.prefix(5)) { devices.choose(item) }
                }
                Button("Refresh Devices") { devices.sample() }
            } label: {
                Text(selected?.name ?? (keyboard ? "Choose Keyboard" : "Choose Mouse"))
                    .lineLimit(1)
            }
            .accessibilityLabel(keyboard ? "Keyboard" : "Mouse")
            .controlSize(.regular).frame(maxWidth: 176, alignment: .leading)
            Spacer()
            Circle().fill(connected == true ? Color.green : .secondary).frame(width: 7, height: 7)
            Text(connected.map { $0 ? "On Mac" : "Away" } ?? "—").foregroundStyle(detail).lineLimit(1)
        }.frame(height: 22)
    }

    private var network: some View {
        VStack(alignment: .leading, spacing: 8) {
            if devices.listening, let local = devices.identity {
                HStack {
                    Text(devices.pointerReceiver ? "Linked Mouse" : "This Mac")
                        .fontWeight(.semibold)
                    Spacer()
                    Button("Stop") { devices.stopListening() }
                }
                if devices.status != .connected {
                    Text("\(devices.host)  ·  TCP 24800").lineLimit(1).truncationMode(.middle)
                    Text("Match this fingerprint on Linux").foregroundStyle(detail)
                    Text(String(local.fingerprint.prefix(32)) + "\n" + String(local.fingerprint.suffix(32)))
                        .font(.system(size: 14, weight: .medium, design: .monospaced)).textSelection(.enabled)
                }
                if devices.pointerReceiver {
                    if devices.link.armed {
                        Label("Switch your keyboard to Linux", systemImage: "keyboard")
                        Button("Cancel Link") { devices.stopSending() }
                    } else {
                        peripheral(true, devices.keyboard, devices.pair?.keyboard)
                        peripheral(false, devices.mouse, devices.pair?.mouse)
                        Text("Start with both devices here. Only the pointer moves to Linux.")
                            .foregroundStyle(detail).fixedSize(horizontal: false, vertical: true)
                        Button("Link Mouse") { devices.linkMouse() }.disabled(!devices.canLink)
                    }
                } else if devices.status == .connected {
                    HStack {
                        Button("Send to Linux") { devices.begin() }
                            .disabled(busy || (mode == nil && devices.standardReady?() != true))
                        Spacer()
                        Text("⌃ Esc to return").foregroundStyle(detail)
                    }
                } else {
                    Text("Connect from Conflux or Deskflow on Linux.")
                        .foregroundStyle(detail)
                }
            } else {
                HStack {
                    Text("Linux SHA-256 Fingerprint").font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Button("Paste") {
                        if let text = NSPasteboard.general.string(forType: .string),
                            let pin = SharingIdentity.normalize(text)
                        {
                            devices.pin = pin
                            devices.message = nil
                        } else {
                            devices.message = "Copy all 64 digits from Linux."
                        }
                    }
                }
                FingerprintField(pin: $devices.pin) { devices.message = nil }
                Text(devices.message ?? pinHint).foregroundStyle(devices.message == nil ? detail : .orange)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                HStack {
                    Button("Start Listening") { devices.startListening() }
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
            }
            if devices.listening, let problem = devices.message {
                Text(problem).foregroundStyle(.orange).lineLimit(2)
            }
        }.font(.system(size: 13))
    }

    private var pinHint: String {
        if devices.pin.isEmpty {
            return "Paste the fingerprint from the Linux receiver."
        }
        if SharingIdentity.normalize(devices.pin) != nil {
            return "Check both lines before starting."
        }
        let digits = devices.pin.filter { !$0.isWhitespace && $0 != ":" }
        if !digits.allSatisfy({ $0.isASCII && $0.isHexDigit }) {
            return "Use 0–9 and A–F. Colons are optional."
        }
        return "\(digits.count) of 64 digits"
    }
}

struct FingerprintField: View {
    @Binding var pin: String
    var onEdit: () -> Void = {}
    @Environment(\.colorScheme) private var scheme
    @FocusState private var editingPin: Bool
    private var detail: Color { Color(white: scheme == .dark ? 0.84 : 0.29) }

    var body: some View {
        let field = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let binding = Binding<String>(
            get: {
                if let pin = SharingIdentity.normalize(pin) {
                    return String(pin.prefix(32)) + "\n" + String(pin.suffix(32))
                }
                return pin
            },
            set: { text in
                onEdit()
                pin = SharingIdentity.normalize(text) ?? text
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
            .accessibilityLabel("Linux SHA-256 Certificate Fingerprint")
            .accessibilityHint("Enter the 64 hexadecimal digits shown on Linux.")
    }
}
