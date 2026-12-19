import ConfluxKit
import SwiftUI

struct NearbyHosts: View {
    let kind: NearbyKind
    @Binding var address: String
    var hint: String? = nil
    @State private var scanning = false
    @State private var found = [String]()
    @State private var searched = false
    var body: some View {
        HStack(spacing: 6) {
            if scanning {
                ProgressView().controlSize(.small)
                Text("Looking nearby…")
            } else if found.isEmpty {
                Text(hint != nil && hint == address ? "Saved Address · Unverified" : (searched ? "No hosts found" : "Nearby Computers")).foregroundStyle(.secondary)
            } else {
                PanelSelector(
                    label: "Nearby Computers",
                    value: found.contains(address) ? address : "Choose Nearby Host",
                    items: found.map { ip in PanelOption(title: ip, selected: ip == address) { address = ip }
                    })
            }
            Spacer(minLength: 0)
            Button {
                Task { await find() }
            } label: {
                Image(systemName: "arrow.clockwise").frame(width: 30, height: 30)
            }.buttonStyle(PanelButton(tile: true)).disabled(scanning).accessibilityLabel(
                "Refresh nearby computers")
        }
        .font(.system(size: 13)).frame(height: 30)
        .task(id: kind) { await find() }
    }
    @MainActor private func find() async {
        scanning = true
        let hosts = await NearbyBeacon.find(kind, hint: hint)
        scanning = false
        if !Task.isCancelled {
            found = hosts
            searched = true
        }
    }
}
