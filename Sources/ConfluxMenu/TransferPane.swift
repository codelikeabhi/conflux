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
    private enum Action: String {
        case receive = "Receive"
        case file = "Send a File"
        case text = "Send Clipboard Once"
        var symbol: String {
            switch self {
            case .receive: return "arrow.down.circle"
            case .file: return "square.and.arrow.up"
            case .text: return "doc.on.clipboard"
            }
        }
    }

    private let savedHost: String?
    @State private var joining: Bool
    @State private var address: String
    @State private var action: Action?

    init(savedHost: String?) {
        self.savedHost = savedHost
        _joining = State(initialValue: savedHost != nil)
        _address = State(initialValue: savedHost ?? "")
    }

    private var host: String { address.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch session.stage {
            case .idle:
                if let action {
                    Label(action.rawValue, systemImage: action.symbol).font(.headline)
                    Text(action == .receive ? "Start sending on the host." : "Choose Receive on the host.")
                    NearbyHosts(kind: action == .receive ? .offer : .transfer,
                        address: $address, hint: savedHost)
                    TextField("Hostname or IP Address", text: $address)
                        .textFieldStyle(.plain).padding(9)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: PanelButton.radius))
                    HStack {
                        Button("Back") { self.action = nil }
                            .buttonStyle(PanelButton(tile: true, padded: true))
                        Spacer()
                        Button(action == .file ? "Choose File…" : "Connect") {
                            start(action, host: host)
                        }
                        .buttonStyle(
                            PanelButton(selected: ClipboardSync.validHost(host), tile: true, padded: true)
                        )
                        .disabled(!ClipboardSync.validHost(host))
                    }
                } else {
                    HStack(spacing: 3) {
                        ForEach([false, true], id: \.self) { join in
                            Button { joining = join } label: {
                                Text(join ? "Join a Host" : "Host Here")
                                    .font(.system(size: 13, weight: .semibold))
                                    .frame(maxWidth: .infinity, minHeight: 30)
                            }
                            .buttonStyle(PanelButton(selected: joining == join))
                            .accessibilityAddTraits(joining == join ? .isSelected : [])
                        }
                    }.padding(3).background(Color.primary.opacity(0.075),
                        in: RoundedRectangle(cornerRadius: PanelButton.radius + 3, style: .continuous))
                    Text(joining ? "Start Host Here on the other computer." : "Choose Join a Host on the other computer.")
                        .font(.callout)
                    row(.receive)
                    row(.file)
                    row(.text)
                }
            case .connecting:
                Label("Connecting…", systemImage: "network")
                cancel
            case .listening:
                Label(session.receiving ? "Ready to Receive" : "Ready to Send",
                    systemImage: session.receiving ? "arrow.down.circle" : "arrow.up.circle").font(.headline)
                Text("Choose Join a Host on the other computer within 3 minutes.")
                Text(localAddress).font(.system(size: 18, weight: .medium, design: .monospaced))
                    .textSelection(.enabled)
                    .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity).padding(.vertical, 10)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: PanelButton.radius))
                Text(session.receiving ? "Choose what to send there." : "Choose Receive there.")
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
        action = nil
        address = savedHost ?? ""
        session.cancel()
    }
    private var cancel: some View {
        Button("Cancel") { reset() }.buttonStyle(PanelButton(tile: true, padded: true))
    }

    private func start(_ selected: Action, host: String?) {
        switch selected {
        case .receive: session.receive(from: host)
        case .file: selectFile(host)
        case .text: session.sendClipboard(to: host)
        }
    }

    private func row(_ selected: Action) -> some View {
        Button {
            if joining { action = selected } else { start(selected, host: nil) }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: selected.symbol).font(.system(size: 17)).foregroundStyle(Color.accentColor).frame(
                    width: 21)
                Text(selected.rawValue).fontWeight(.medium)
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

    private func selectFile(_ host: String?) {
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
