import ConfluxKit
import SwiftUI
import SystemConfiguration

// A file chooser can dismiss MenuBarExtra. Keep one session alive across
// menu reopenings and end it on lock, logout or sleep even while hidden.
private final class MenuTransfer {
    static let shared = MenuTransfer()
    let session = TransferSession()

    private init() {
        session.allowClipboard = {
            guard let clipboard = MenuModel.active?.clipboard else { return false }
            return clipboard.state == .off && (!clipboard.paired || clipboard.paused)
        }
        let center = NSWorkspace.shared.notificationCenter
        for name in [
            NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification,
            NSWorkspace.screensDidSleepNotification,
        ] {
            _ = center.addObserver(forName: name, object: nil, queue: .main) { [weak session] _ in
                session?.cancel()
            }
        }
        _ = DistributedNotificationCenter.default().addObserver(
            forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main
        ) { [weak session] _ in session?.cancel() }
        _ = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak session] _ in session?.cancel() }
    }
}

struct TransferPane: View {
    @ObservedObject private var session = MenuTransfer.shared.session
    @State private var address = ""
    @State private var sendingFile: Bool?
    private var host: String { address.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch session.stage {
            case .idle:
                if let file = sendingFile {
                    Label(
                        file ? "Send a File" : "Send Clipboard Once",
                        systemImage: file ? "doc" : "doc.on.clipboard"
                    ).font(.headline)
                    Text("Choose Receive on the other computer first.").font(.callout)
                    NearbyHosts(kind: .transfer, address: $address)
                    TextField("Hostname or IP Address", text: $address)
                        .textFieldStyle(.plain).padding(9)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: PanelButton.radius))
                    HStack {
                        Button("Back") { sendingFile = nil }
                        Spacer()
                        Button(file ? "Choose File…" : "Review Text Size") {
                            if file { selectFile(host) } else { session.sendClipboard(to: host) }
                        }
                        .buttonStyle(
                            PanelButton(selected: ClipboardSync.validHost(host), tile: true, padded: true)
                        )
                        .disabled(!ClipboardSync.validHost(host))
                    }
                } else {
                    Text("Start on the receiving computer.").font(.headline)
                    row("Receive", "arrow.down.circle") { session.receive() }
                    row("Send a File", "square.and.arrow.up") { sendingFile = true }
                    row("Send Clipboard Once", "doc.on.clipboard") { sendingFile = false }
                    Text("Each transfer needs approval on both screens.").font(.callout)
                }
            case .connecting:
                Label("Connecting…", systemImage: "network")
                cancel
            case .listening:
                Label("Ready to Receive", systemImage: "arrow.down.circle").font(.headline)
                Text("Select this address on the sender within 3 minutes.")
                Text(localAddress).font(.system(size: 18, weight: .medium, design: .monospaced))
                    .textSelection(.enabled)
                    .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity).padding(.vertical, 10)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: PanelButton.radius))
                Text("Review the name and size before accepting.")
                cancel
            case .compare, .approve:
                Text("Compare All Six Groups").font(.headline)
                let groups = stride(from: 0, to: session.code.count, by: 4).map {
                    String(session.code.dropFirst($0).prefix(4))
                }
                Text(
                    groups.prefix(3).joined(separator: "  ") + "\n" + groups.suffix(3).joined(separator: "  ")
                )
                .font(.system(size: 17, weight: .semibold, design: .monospaced)).lineSpacing(4)
                .frame(maxWidth: .infinity).padding(.vertical, 7)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: PanelButton.radius))
                if session.receiving && session.stage == .compare {
                    Text(
                        "If every group matches, choose Send Once on the sender. You’ll review the item next."
                    )
                    cancel
                } else {
                    let text = session.name.isEmpty
                    Text(text ? "Plain Text" : session.name).fontWeight(.medium)
                        .lineLimit(2).truncationMode(.middle).textSelection(.enabled).help(session.name)
                    Text(
                        "\(session.size) bytes · "
                            + (session.receiving
                                ? (text ? "Replace your clipboard" : "Save in " + session.folderName)
                                : (text ? "May contain passwords" : "Send one file"))
                    ).font(.callout)
                    HStack {
                        cancel
                        Spacer()
                        Button(
                            session.receiving ? (text ? "Match & Copy" : "Match & Save") : "Match & Send Once"
                        ) { session.confirm() }
                        .buttonStyle(PanelButton(selected: true, padded: true))
                    }
                }
            case .moving:
                Text(session.message).font(.headline)
                ProgressView(value: session.progress)
                cancel
            case .finished, .failed:
                let ok = session.stage == .finished
                Label(
                    ok ? "Transfer Complete" : "Transfer Stopped",
                    systemImage: ok ? "checkmark.circle" : "exclamationmark.triangle"
                ).font(.headline)
                Text(session.message)
                Button("Done") { reset() }.buttonStyle(PanelButton(tile: true, padded: true))
            }
        }.frame(maxWidth: .infinity, alignment: .leading).font(.system(size: 13))
    }

    private func reset() {
        sendingFile = nil
        address = ""
        session.cancel()
    }
    private var cancel: some View {
        Button("Cancel") { reset() }.buttonStyle(PanelButton(tile: true, padded: true))
    }

    private func row(_ name: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 17)).foregroundStyle(Color.accentColor).frame(
                    width: 21)
                Text(name).fontWeight(.medium)
                Spacer()
                Image(systemName: "chevron.right").font(.caption)
            }.padding(.horizontal, 12).frame(height: 41)
        }.buttonStyle(PanelButton(tile: true))
    }

    @MainActor static func filePanel() -> NSOpenPanel {
        let panel = NSOpenPanel()
        panel.title = "Conflux"
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.resolvesAliases = false
        panel.prompt = "Review"
        // Some macOS layouts hide an open panel’s title bar.
        panel.message = "Choose one file up to 256 MiB. Reopen Conflux to compare both screens."
        return panel
    }

    private func selectFile(_ host: String) {
        let panel = Self.filePanel()
        panel.begin { [session] result in
            if result == .OK, let file = panel.url { session.sendFile(file, to: host) }
        }
    }

    private var localAddress: String {
        if let store = SCDynamicStoreCreate(nil, "Conflux" as CFString, nil, nil),
            let state = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString)
                as? [String: Any],
            let name = state["PrimaryInterface"] as? String,
            let net = SCDynamicStoreCopyValue(
                store, ("State:/Network/Interface/" + name + "/IPv4") as CFString) as? [String: Any],
            let addresses = net["Addresses"] as? [String], let ip = addresses.first
        {
            return ip
        }
        if let name = SCDynamicStoreCopyLocalHostName(nil) { return (name as String) + ".local" }
        return "Use this Mac’s local IP"
    }
}
