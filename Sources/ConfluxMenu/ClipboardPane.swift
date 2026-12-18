import ConfluxKit
import SwiftUI
import SystemConfiguration

struct ClipboardPane: View {
    @ObservedObject var sync: ClipboardSync
    @ObservedObject var pairing: ClipboardPairing
    let host: String
    let transfer: () -> Void
    @State private var temporary = false
    @State private var joining = false
    @State private var address = ""
    @State private var editingAddress = false
    private var target: String { address.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var validAddress: Bool { ClipboardSync.validHost(target) }
    @State private var forget = false

    @State private var details = false
    @Environment(\.colorScheme) private var scheme
    private var muted: Color { Color(white: scheme == .dark ? 0.8 : 0.34) }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            if sync.paired {
                paired
            } else if pairing.active {
                pairingView
            } else if sync.state == .off {
                if joining {
                    addressForm
                } else {
                    HStack(spacing: 3) {
                        ForEach([false, true], id: \.self) { once in
                            Button {
                                temporary = once
                                pairing.cancel()
                            } label: {
                                Text(once ? "30 Minutes" : "Automatic")
                                    .font(.system(size: 13, weight: .semibold))
                                    .frame(maxWidth: .infinity, minHeight: 30)
                            }
                            .buttonStyle(PanelButton(selected: temporary == once))
                            .accessibilityAddTraits(temporary == once ? .isSelected : [])
                        }
                    }.padding(3).background(Color.primary.opacity(0.075),
                        in: RoundedRectangle(cornerRadius: PanelButton.radius + 3, style: .continuous))
                    choice("Host on This Mac", "Show this Mac’s address", "laptopcomputer") {
                        pairing.start(temporary: temporary)
                    }
                    choice("Join a Host", "Use the other computer’s address", "arrow.right.circle") {
                        pairing.cancel()
                        joining = true
                    }
                    PanelLink(name: "Send & Receive Once", icon: "arrow.left.arrow.right", action: transfer)
                    if !pairing.error.isEmpty {
                        Text(pairing.error).foregroundStyle(muted).lineLimit(2)
                    } else if !sync.message.isEmpty {
                        Text(sync.message).foregroundStyle(muted).lineLimit(2)
                    } else {
                        Text(
                            temporary
                                ? "Stops after 30 minutes. No pairing saved."
                                : "Pair once to reconnect automatically."
                        )
                        .foregroundStyle(muted).font(.system(size: 12))
                    }
                }
            } else {
                devices
                Label(sync.state == .waiting ? "Connecting…" : "30-Minute Sync", systemImage: "timer")
                    .font(.headline)
                Text("Plain text can include passwords. Stop sync before copying secrets.")
                    .foregroundStyle(muted)
                if !sync.message.isEmpty { Text(sync.message) }
                Button("Stop Syncing") { sync.stop() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .font(.system(size: 13))
        .onChange(of: sync.state) { state in
            if state != .off { joining = false }
        }
        .onChange(of: sync.paired) { _ in
            details = false
            editingAddress = false
            joining = false
        }
    }

    private var addressField: some View {
        TextField("Hostname or IP Address", text: $address)
            .textFieldStyle(.plain)
            .padding(10)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: PanelButton.radius))
            .accessibilityLabel("Host Address")
    }

    @ViewBuilder private var addressForm: some View {
        Text(editingAddress ? "Update Host Address" : "Join a Host").font(.headline)
        Text(
            editingAddress
                ? "The paired certificate stays the same."
                : "Choose a nearby host or enter its address."
        )
        .fixedSize(horizontal: false, vertical: true)
        if !editingAddress { NearbyHosts(kind: temporary ? .temporary : .pair, address: $address) }
        addressField
        if !target.isEmpty && !validAddress {
            Text("Use a hostname or IP without a port.").foregroundStyle(muted)
        } else if !pairing.error.isEmpty {
            Text(pairing.error).foregroundStyle(muted).lineLimit(2)
        }
        HStack {
            Button("Back") {
                editingAddress = false
                joining = false
                pairing.cancel()
            }
            Spacer()
            Button(editingAddress ? "Save Address" : "Join") {
                if editingAddress {
                    sync.updateAddress(target)
                    editingAddress = false
                } else {
                    pairing.start(joining: target, temporary: temporary)
                }
            }
            .buttonStyle(PanelButton(selected: validAddress, tile: true, padded: true))
            .disabled(!validAddress)
        }
    }

    private var devices: some View {
        HStack(spacing: 13) {
            Image(systemName: "laptopcomputer").frame(width: 42)
            Image(systemName: sync.paused ? "pause.fill" : "arrow.left.arrow.right")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(sync.paused ? muted : Color.accentColor)
            Image(systemName: "desktopcomputer").frame(width: 42)
        }
        .font(.system(size: 31, weight: .light))
        .frame(maxWidth: .infinity, minHeight: 49)
        .accessibilityHidden(true)
    }

    private func choice(
        _ title: String, _ caption: String, _ symbol: String,
        _ action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 19, weight: .medium))
                    .foregroundStyle(Color.accentColor).frame(width: 27)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 14, weight: .semibold))
                    Text(caption).foregroundStyle(muted)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(muted)
            }.padding(.horizontal, 14).frame(height: 52)
        }.buttonStyle(PanelButton(tile: true))
    }

    private var privacy: some View {
        Label("Plain text can include passwords. Pause before copying secrets.", systemImage: "lock.shield")
            .foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var pairingView: some View {
        if pairing.code.isEmpty {
            if let address = pairing.joining {
                Label("Connecting to Host", systemImage: "link").font(.headline)
                Text(address).lineLimit(2).truncationMode(.middle)
                Button("Cancel") { pairing.cancel() }
            } else {
                Label("Host on This Mac", systemImage: "link").font(.headline)
                Text(
                    "On the other computer, choose \(pairing.temporary ? "30 Minutes" : "Automatic") and Join. Enter this address."
                )
                .fixedSize(horizontal: false, vertical: true)
                Text(localAddress ?? host).font(.system(size: 21, weight: .medium, design: .monospaced))
                    .lineLimit(1).minimumScaleFactor(0.65)
                    .frame(maxWidth: .infinity).textSelection(.enabled).padding(.vertical, 10)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: PanelButton.radius))
                HStack {
                    Button("Cancel") { pairing.cancel() }
                    Spacer()
                    Button(details ? "Hide Command" : "Use Terminal") { details.toggle() }
                }
                if details {
                    Text(
                        "conflux-switch clipboard " + (pairing.temporary ? "temporary " : "pair ")
                            + (localAddress ?? host)
                    )
                    .font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                }
            }
        } else {
            Text("Compare All Six Groups").font(.headline)
            let groups = stride(from: 0, to: pairing.code.count, by: 4).map {
                String(pairing.code.dropFirst($0).prefix(4))
            }
            Text(groups.prefix(3).joined(separator: "  ") + "\n" + groups.suffix(3).joined(separator: "  "))
                .font(.system(size: 18, weight: .semibold, design: .monospaced)).lineSpacing(5)
                .frame(maxWidth: .infinity).padding(.vertical, 10)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: PanelButton.radius))
            Text(
                pairing.temporary
                    ? "30 minutes • No pairing saved. Plain text can include passwords."
                    : "Automatic sync reconnects after launch. Plain text can include passwords."
            )
            .foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Cancel") { pairing.cancel() }
                Spacer()
                if pairing.confirmed {
                    Text("Waiting for confirmation…").foregroundStyle(muted)
                } else {
                    Button(pairing.temporary ? "Codes Match · Start 30 min" : "Codes Match · Enable Sync") {
                        pairing.confirm()
                    }
                    .buttonStyle(PanelButton(selected: true, padded: true))
                }
            }
        }
    }

    @ViewBuilder private var paired: some View {
        if forget {
            Text("Forget Other Computer?").font(.headline)
            Text("Sync will stop. To pair again, forget this Mac on the other computer too.")
            HStack {
                Button("Cancel") { forget = false }
                Spacer()
                Button("Forget", role: .destructive) {
                    sync.forget()
                    forget = false
                    details = false
                }
            }
        } else if editingAddress {
            addressForm
        } else if details {
            HStack {
                Text("Sync Settings").font(.headline)
                Spacer()
                Button("Back") { details = false }
            }
            if let remote = sync.hostAddress {
                Button {
                    address = remote
                    editingAddress = true
                } label: {
                    HStack {
                        Text(remote).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Image(systemName: "pencil")
                    }
                }.accessibilityLabel("Update Host Address")
            } else {
                Text("Hosting at " + (localAddress ?? host)).textSelection(.enabled).lineLimit(1)
            }
            LaunchAtLoginToggle()
            Divider()
            privacy
            Button("Forget Other Computer…") { forget = true }
        } else {
            devices
            VStack(spacing: 5) {
                HStack(spacing: 7) {
                    Circle().fill(sync.state == .syncing ? Color.green : muted).frame(width: 8, height: 8)
                    Text(sync.summary).font(.system(size: 16, weight: .semibold))
                }
                Text(activity).foregroundStyle(muted).multilineTextAlignment(.center).lineLimit(2)
            }.frame(maxWidth: .infinity)
            HStack(spacing: 10) {
                Button {
                    if sync.paused { sync.resume() } else { sync.pause() }
                } label: {
                    Label(
                        sync.paused ? "Resume Sync" : "Pause Sync",
                        systemImage: sync.paused ? "play.fill" : "pause.fill"
                    )
                    .fontWeight(.medium).frame(maxWidth: .infinity).frame(height: 38)
                }.buttonStyle(PanelButton(selected: sync.paused, tile: true))
                Button {
                    details = true
                } label: {
                    Image(systemName: "gearshape").font(.system(size: 16)).frame(width: 40, height: 38)
                }.buttonStyle(PanelButton(tile: true)).accessibilityLabel("Sync Settings").help(
                    "Sync Settings")
            }.padding(.top, 8)
            if sync.paused {
                PanelLink(name: "Send & Receive Once", icon: "arrow.left.arrow.right", action: transfer)
            }
        }
    }

    private var activity: String {
        if sync.paused { return "Copies made while paused won’t sync." }
        if !sync.message.isEmpty { return sync.message }
        return sync.state == .syncing ? "Ready for a new copy" : "Reconnects automatically"
    }

    private var localAddress: String? {
        guard let store = SCDynamicStoreCreate(nil, "Conflux" as CFString, nil, nil),
            let info = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString)
                as? [String: Any],
            let name = info["PrimaryInterface"] as? String,
            let network = SCDynamicStoreCopyValue(
                store, ("State:/Network/Interface/" + name + "/IPv4") as CFString) as? [String: Any],
            let addresses = network["Addresses"] as? [String]
        else { return nil }
        return addresses.first
    }
}
