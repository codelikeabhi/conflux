import ConfluxKit
import SwiftUI

final class UpdateController: ObservableObject {
    let version =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.8.0"
    @Published private(set) var candidate: SoftwareUpdate?
    @Published private(set) var staged: URL?
    @Published private(set) var busy = false
    @Published private(set) var status = ""
    @Published var previews = UserDefaults.standard.bool(forKey: "updates.previews") {
        didSet {
            UserDefaults.standard.set(previews, forKey: "updates.previews")
            reset()
            schedule()
        }
    }
    @Published var automatic = UserDefaults.standard.bool(forKey: "updates.automatic") {
        didSet {
            UserDefaults.standard.set(automatic, forKey: "updates.automatic")
            reset()
            schedule()
        }
    }
    @Published var downloads = UserDefaults.standard.bool(forKey: "updates.downloads") {
        didSet {
            UserDefaults.standard.set(downloads, forKey: "updates.downloads")
            reset()
            schedule()
        }
    }
    private var timer: Timer?
    private var job: Task<Void, Never>?

    private func reset() {
        job?.cancel()
        busy = false
        status = ""
        candidate = nil
        staged = nil
    }
    func schedule() {
        timer?.invalidate()
        guard automatic else { return }
        let elapsed =
            Date().timeIntervalSince1970 - UserDefaults.standard.double(forKey: "updates.checked")
        let delay = elapsed < 0 ? 10 : max(10, 86400 - elapsed)
        timer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            self?.check()
        }
    }
    func check(fetch: Bool = false) {
        guard !busy else { return }
        busy = true
        let download = fetch || (automatic && downloads)
        job = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if !Task.isCancelled {
                    self.busy = false
                    self.schedule()
                }
            }
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "updates.checked")
            do {
                self.status = "Checking GitHub…"
                let release = try await SoftwareUpdate.check(after: self.version, previews: self.previews)
                try Task.checkCancellation()
                if self.candidate != release { self.staged = nil }
                self.candidate = release
                guard let release else {
                    self.status = "No newer release on this channel."
                    return
                }
                self.status = "Conflux " + release.version + " available"
                if download {
                    self.status = "Downloading and checking SHA-256…"
                    let url = try await release.download()
                    try Task.checkCancellation()
                    self.staged = url
                    self.status = "Conflux " + release.version + " ready to install"
                }
            } catch {
                if !Task.isCancelled {
                    self.status =
                        (error as? MonitorError)?.description ?? "Update unavailable. Try again later."
                }
            }
        }
    }
}

struct UpdatesPane: View {
    @ObservedObject var updates: UpdateController
    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text("Conflux " + updates.version).font(.headline)
                Spacer()
                if updates.busy { ProgressView().controlSize(.small) }
            }
            Text(updates.status.isEmpty ? "Checks GitHub. You choose when to install." : updates.status)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Check Daily", isOn: $updates.automatic)
                Toggle("Download Automatically", isOn: $updates.downloads).disabled(!updates.automatic)
                Toggle("Include Previews", isOn: $updates.previews)
            }
            HStack {
                Button("Check Now") { updates.check() }
                if let release = updates.candidate {
                    Link("Notes", destination: release.notesURL)
                    Spacer()
                    if let url = updates.staged {
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    } else {
                        Button("Download") { updates.check(fetch: true) }
                    }
                }
            }.disabled(updates.busy)
        }
        .frame(maxWidth: .infinity, alignment: .leading).font(.system(size: 13))
    }
}

struct UpdateLink: View {
    let model: MenuModel
    @ObservedObject var updates: UpdateController
    var body: some View {
        ToolButton(
            updates.candidate == nil ? "Software Updates" : "Update Available", "arrow.down.circle"
        ) { model.pane = .updates }
    }
}
