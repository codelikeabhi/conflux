import ConfluxKit
import SwiftUI

struct ClipboardPane: View {
    @ObservedObject var sync: ClipboardSync
    let host: String
    @State private var pin = ""

    private var valid: Bool { SharingIdentity.normalize(pin) != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch sync.state {
            case .off:
                Text("On Linux, run this command and enter its fingerprint.")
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
                Text("New text replaces the other clipboard both ways. Unmarked passwords can sync.")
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
                Text("Copy plain text on either computer, then paste as usual. Stop before copying secrets.")
                    .fixedSize(horizontal: false, vertical: true)
                Text(sync.message.isEmpty ? "Ready for a new copy" : sync.message).foregroundStyle(.secondary)
                Button("Stop Syncing") { sync.stop() }
            }
        }
        .font(.system(size: 13))
    }
}
