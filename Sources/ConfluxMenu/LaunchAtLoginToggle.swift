import ServiceManagement
import SwiftUI

struct LaunchAtLoginToggle: View {
    @State private var status = SMAppService.Status.notRegistered
    @State private var failed = false

    var body: some View {
        HStack {
            Text("Launch at Login")
            Spacer()
            if Bundle.main.bundleURL.pathExtension != "app" {
                Text("Requires Conflux.app").foregroundStyle(.secondary)
            } else if failed || status == .requiresApproval || status == .notFound {
                Button(failed ? "Check Login Items" : "Open Login Items") {
                    SMAppService.openSystemSettingsLoginItems()
                }
            } else {
                Toggle(
                    "Launch at Login",
                    isOn: Binding(
                        get: { status == .enabled },
                        set: update
                    )
                ).labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
        }
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) {
            _ in
            refresh()
        }
    }

    private func refresh() {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        status = SMAppService.mainApp.status
        failed = false
    }

    private func update(_ enable: Bool) {
        do {
            if enable { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            refresh()
        } catch {
            status = SMAppService.mainApp.status
            failed = true
        }
    }
}
