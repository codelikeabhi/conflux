import ConfluxKit
import SwiftUI
import SystemConfiguration

struct ClipboardPane: View {
    @ObservedObject var sync: ClipboardSync
    @ObservedObject var pairing: ClipboardPairing
    let host: String
    @State private var temporary = false
    @State private var forget = false
    @State private var pin = ""

    private var valid: Bool { SharingIdentity.normalize(pin) != nil }

    @State private var details = false
    @Environment(\.colorScheme) private var scheme
    private var muted: Color { Color(white: scheme == .dark ? 0.8 : 0.34) }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            if sync.paired {
                paired
            } else if pairing.active {
                pairingView
            } else if sync.state == .off && !temporary {
                devices
                choice("Automatic Sync", "Pair once for plain text", "arrow.triangle.2.circlepath") {
                    pairing.start()
                }
                choice("Temporary Sync", "Share text for 30 minutes", "timer") { temporary = true }
                if !pairing.error.isEmpty { Text(pairing.error).foregroundStyle(muted).lineLimit(2) }
            } else {
                VStack(alignment: .leading, spacing: 9) { temporaryView }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .font(.system(size: 13))
        .onChange(of: sync.paired) { _ in details = false }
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

    private func choice(_ title: String, _ caption: String, _ symbol: String,
                        _ action: @escaping () -> Void) -> some View {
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
            }.padding(.horizontal, 14).frame(height: 62)
        }.buttonStyle(PanelButton(tile: true))
    }

    private var privacy: some View {
        Label("Plain text can include passwords. Pause before copying secrets.", systemImage: "lock.shield")
            .foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var pairingView: some View {
        if pairing.code.isEmpty {
            Label("Pair Linux", systemImage: "link").font(.headline)
            Text("Open Conflux Switch → Clipboard Sync on Linux and enter this Mac’s address.")
                .fixedSize(horizontal: false, vertical: true)
            Text(localAddress ?? host).font(.system(size: 21, weight: .medium, design: .monospaced))
                .frame(maxWidth: .infinity).textSelection(.enabled).padding(.vertical, 10)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: PanelButton.radius))
            HStack {
                Button("Cancel") { pairing.cancel() }
                Spacer()
                Button(details ? "Hide Command" : "Use Terminal") { details.toggle() }
            }
            if details {
                Text("conflux-switch clipboard pair " + (localAddress ?? host))
                    .font(.system(.caption, design: .monospaced)).textSelection(.enabled)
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
            privacy
            HStack {
                Button("Cancel") { pairing.cancel() }
                Spacer()
                if pairing.confirmed {
                    Text("Confirm on Linux to finish.").foregroundStyle(muted)
                } else {
                    Button("Codes Match · Enable Sync") { pairing.confirm() }
                        .buttonStyle(PanelButton(selected: true, padded: true))
                }
            }
        }
    }

    @ViewBuilder private var paired: some View {
        if forget {
            Text("Forget Linux?").font(.headline)
            Text("Sync will stop. To pair again, also forget this Mac on Linux.")
            HStack {
                Button("Cancel") { forget = false }
                Spacer()
                Button("Forget Linux", role: .destructive) { sync.forget(); forget = false; details = false }
            }
        } else if details {
            HStack {
                Text("Sync Settings").font(.headline)
                Spacer()
                Button("Back") { details = false }
            }
            LaunchAtLoginToggle()
            Divider()
            privacy
            Button("Forget Linux…") { forget = true }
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
                    Label(sync.paused ? "Resume Sync" : "Pause Sync",
                          systemImage: sync.paused ? "play.fill" : "pause.fill")
                        .fontWeight(.medium).frame(maxWidth: .infinity).frame(height: 38)
                }.buttonStyle(PanelButton(selected: sync.paused, tile: true))
                Button { details = true } label: {
                    Image(systemName: "gearshape").font(.system(size: 16)).frame(width: 40, height: 38)
                }.buttonStyle(PanelButton(tile: true)).accessibilityLabel("Sync Settings").help("Sync Settings")
            }.padding(.top, 8)
        }
    }

    private var activity: String {
        if sync.paused { return "Copies made while paused won’t sync." }
        if !sync.message.isEmpty { return sync.message }
        return sync.state == .syncing ? "Ready for a new copy" : "Reconnects automatically"
    }

    private var localAddress: String? {
        guard let store = SCDynamicStoreCreate(nil, "Conflux" as CFString, nil, nil),
            let info = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any],
            let name = info["PrimaryInterface"] as? String,
            let network = SCDynamicStoreCopyValue(store, ("State:/Network/Interface/" + name + "/IPv4") as CFString) as? [String: Any],
            let addresses = network["Addresses"] as? [String] else { return nil }
        return addresses.first
    }

    @ViewBuilder private var temporaryView: some View {
        switch sync.state {
        case .off:
            HStack {
                Text("Temporary Sync")
                Spacer()
                Button("Back") { temporary = false }
            }
            Text("conflux-switch clipboard").font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
            FingerprintField(pin: $pin)
                .overlay(alignment: .topLeading) {
                    if pin.isEmpty {
                        Text("Linux SHA-256 fingerprint").foregroundStyle(.secondary)
                            .padding(.horizontal, 12).padding(.vertical, 9)
                            .allowsHitTesting(false)
                    }
                }
            Text("New copies replace the other clipboard. Unmarked passwords can sync.")
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Pair for 30 Minutes") {
                    sync.start(pin: pin)
                    pin = ""
                }
                .buttonStyle(PanelButton(selected: valid, tile: true, padded: true))
                .disabled(!valid).opacity(valid ? 1 : 0.6)
                Spacer()
                if !sync.message.isEmpty && pin.isEmpty {
                    Text(sync.message).font(.caption).lineLimit(2)
                } else {
                    Text("\(pin.filter { $0.isHexDigit }.count) / 64").foregroundStyle(.secondary)
                }
            }
        case .waiting:
            Label("Waiting for Linux", systemImage: "lock")
            Text(host).fontWeight(.semibold).textSelection(.enabled)
            Text("Enter the Mac host and SHA-256 fingerprint on Linux. Verify all 64 digits.")
            Text(String(sync.fingerprint.prefix(32)) + "\n" + String(sync.fingerprint.suffix(32)))
                .font(.system(size: 14, weight: .medium, design: .monospaced))
                .textSelection(.enabled)
            Button("Cancel Pairing") { sync.stop() }
        case .syncing:
            Label("Mac ↔ Linux", systemImage: "lock.fill").font(.headline)
            privacy
            Text(sync.message.isEmpty ? "Ready for a new copy" : sync.message).foregroundStyle(.secondary)
            Button("Stop Syncing") { sync.stop() }
        }
    }
}
