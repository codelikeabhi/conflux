import ConfluxKit
import SwiftUI

struct DevicesPane: View {
    @ObservedObject var devices: DeviceManager
    @State private var receiving = false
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
            if receiving || devices.receiver.running {
                ReceivePointerPane(devices: devices, receiver: devices.receiver) { receiving = false }
            } else {
                network
            }
        case .usb:
            usb
        case .off, .bluetooth:
            VStack(alignment: .leading, spacing: 14) {
                PanelRows {
                    deviceRow(true, devices.pair?.keyboard)
                    Divider()
                    deviceRow(false, devices.pair?.mouse)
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
                let guidance = devices.usbEnabled
                    ? (ready ? devices.usbStatus : hint)
                    : devices.message ?? (!ready ? hint : devices.arrivalOnly
                        ? "Return this group to switch back to this Mac."
                        : "Check these devices. Unplugging the whole group can also switch the display.")
                usbRows(group)
                Text(guidance)
                    .foregroundStyle(detail)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 30)
                HStack(spacing: 10) {
                    Button {
                        devices.stopUSB(forget: !learned)
                    } label: {
                        Text(learned ? "Cancel" : "Forget Group")
                            .fontWeight(.medium).frame(maxWidth: .infinity, minHeight: 37)
                    }.buttonStyle(PanelButton(tile: true))
                    let available = devices.usbEnabled || (ready && !busy)
                    Button {
                        if devices.usbEnabled { devices.stopUSB() } else { devices.enableUSB() }
                    } label: {
                        Text(devices.usbEnabled ? "Pause" : "Enable USB Follow")
                            .fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 37)
                    }
                    .buttonStyle(PanelButton(selected: available && !devices.usbEnabled, tile: true))
                    .disabled(!available).opacity(available ? 1 : 0.55)
                }
            }
        }.font(.system(size: 13))
    }

    private func usbRows(_ group: [USBDevice]) -> some View {
        let rowHeight: CGFloat = group.count < 3 ? 44 : 36
        let rows = VStack(spacing: 0) {
            ForEach(group) { item in
                HStack(spacing: 10) {
                    Image(systemName: usbIcon(item.name)).font(.system(size: 16))
                        .foregroundStyle(Color.accentColor).frame(width: 22)
                        .accessibilityHidden(true)
                    Text(item.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                    if group.filter({ $0.name == item.name }).count > 1 {
                        Text(item.port).font(.system(size: 11, design: .monospaced)).foregroundStyle(detail)
                    }
                }.frame(height: rowHeight).help(item.name + " · " + item.port)
                if item.id != group.last?.id { Divider().padding(.leading, 32) }
            }
        }
        return VStack(alignment: .leading, spacing: 0) {
            if group.count < 3 {
                Text(learnedTitle(group.count))
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(detail)
                    .padding(.bottom, 7)
            }
            PanelRows {
                if group.count > 3 {
                    ScrollView { rows }.frame(height: 110)
                } else { rows }
            }
        }.frame(maxHeight: .infinity)
    }

    private func learnedTitle(_ count: Int) -> String {
        let label = devices.usbChoices.isEmpty ? "Saved" : "Detected"
        return count == 1 ? "1 Device " + label : "\(count) Devices " + label
    }

    // Icons are presentation only. The switch still matches hardware IDs.
    private func usbIcon(_ name: String) -> String {
        let value = name.lowercased()
        if value.contains("keyboard") { return "keyboard" }
        if value.contains("mouse") { return "computermouse" }
        if value.contains("hub") { return "point.3.connected.trianglepath.dotted" }
        return "cable.connector.horizontal"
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

    private func deviceRow(_ keyboard: Bool, _ connected: Bool?) -> some View {
        VStack(spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: keyboard ? "keyboard" : "computermouse")
                    .frame(width: 18).foregroundStyle(Color.accentColor).accessibilityHidden(true)
                Text(keyboard ? "Keyboard" : "Mouse").fontWeight(.semibold)
                Spacer()
                if let connected {
                    Circle().fill(connected ? Color.green : .secondary).frame(width: 7, height: 7)
                    Text(connected ? "On Mac" : "Away").foregroundStyle(detail)
                }
            }
            DeviceSelector(devices: devices, keyboard: keyboard)
        }.padding(.vertical, 10)
    }

    private func peripheral(_ keyboard: Bool, _ connected: Bool?) -> some View {
        let icon = keyboard ? "keyboard" : "computermouse"
        return HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 15)).frame(width: 20).foregroundStyle(Color.accentColor)
            DeviceSelector(devices: devices, keyboard: keyboard).frame(maxWidth: 180)
            Spacer()
            Circle().fill(connected == true ? Color.green : .secondary).frame(width: 7, height: 7)
            Text(connected.map { $0 ? "On Mac" : "Away" } ?? "—").foregroundStyle(detail).lineLimit(1)
        }.frame(height: 30)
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
                    Text("Verify on the other computer").foregroundStyle(detail)
                    Text(String(local.fingerprint.prefix(32)) + "\n" + String(local.fingerprint.suffix(32)))
                        .font(.system(size: 14, weight: .medium, design: .monospaced)).textSelection(.enabled)
                }
                if devices.pointerReceiver {
                    if devices.link.armed {
                        Label("Switch your keyboard to the receiver", systemImage: "keyboard")
                        Button("Cancel Link") { devices.stopSending() }
                    } else {
                        peripheral(true, devices.pair?.keyboard)
                        peripheral(false, devices.pair?.mouse)
                        Text("Start with both devices here. Only the pointer moves.")
                            .foregroundStyle(detail).fixedSize(horizontal: false, vertical: true)
                        Button("Link Mouse") { devices.linkMouse() }.disabled(!devices.canLink)
                    }
                } else if devices.status == .connected {
                    HStack {
                        Button("Send Input") { devices.begin() }
                            .disabled(busy || (mode == nil && devices.standardReady?() != true))
                        Spacer()
                        Text("⌃ Esc to return").foregroundStyle(detail)
                    }
                } else {
                    Text("Connect from Conflux or Deskflow.")
                        .foregroundStyle(detail)
                }
            } else {
                HStack {
                    Text("Receiver SHA-256 Fingerprint").font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Button("Paste") {
                        if let text = NSPasteboard.general.string(forType: .string),
                            let pin = SharingIdentity.normalize(text)
                        {
                            devices.pin = pin
                            devices.message = nil
                        } else {
                            devices.message = "Copy all 64 digits from the receiver."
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
                    PanelSelector(label: "Network Options", value: "Options",
                        items: [PanelOption(title: "Receive Mouse…", icon: "computermouse") {
                            devices.receiver.prepare()
                            receiving = true
                        }] + (devices.pin.isEmpty ? [] : [PanelOption(title: "Forget Receiver", icon: "trash") {
                            devices.pin = ""
                            devices.message = nil
                            UserDefaults.standard.removeObject(forKey: "receiverPin")
                        }])).frame(width: 100)
                }
            }
            if devices.listening, let problem = devices.message {
                Text(problem).foregroundStyle(.orange).lineLimit(2)
            }
        }.font(.system(size: 13))
    }

    private var pinHint: String {
        if devices.pin.isEmpty {
            return "Paste the fingerprint from the receiver."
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
            .accessibilityLabel("Receiver SHA-256 Certificate Fingerprint")
            .accessibilityHint("Enter the 64 hexadecimal digits shown on the receiver.")
    }
}
