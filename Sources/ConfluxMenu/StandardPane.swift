import ConfluxKit
import SwiftUI

struct StandardPane: View {
    @ObservedObject var model: MenuModel
    let input: StandardInput
    @State private var target = 0
    @State private var arrival = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let profile = model.profile {
                Text("Input source").font(.headline)
                GlassGroup {
                    HStack(spacing: 10) {
                        port("This Mac", profile.home, .usbC)
                        if !profile.arrivalOnly { port("Other computer", profile.other, .hdmi1) }
                    }
                }
                Divider()
                Label(
                    model.devices.mode == .bluetooth
                        ? (model.devices.following.ready ? "Bluetooth follow ready" : "Watching both devices")
                        : "Bluetooth follow off", systemImage: "keyboard")
                Text(
                    profile.arrivalOnly
                        ? "This Mac selects its input only when both devices arrive."
                        : "Choose Bluetooth in Devices. Switch the keyboard and mouse about three seconds apart."
                )
                .foregroundStyle(.secondary)
            } else if model.tested != nil {
                Text("Did both pictures appear?").font(.headline)
                Text(
                    "Only save if you saw the other computer and then this Mac. Otherwise use the monitor to return and check your cables."
                )
                HStack {
                    Button("Cancel") { model.tested = nil }
                    Spacer()
                    Button("Save verified inputs") { model.confirmTest() }.buttonStyle(
                        PanelButton(selected: true, padded: true))
                }
            } else {
                Text("This Mac  ·  " + StandardInput.label(input.current)).font(.headline)
                Text(
                    "Show this Mac full screen. Select the other connected input below. USB-C may appear as DP."
                )
                Picker("Other input", selection: $target) {
                    Text("Select an input").tag(0)
                    ForEach(input.ports.filter { $0 != input.current }, id: \.self) { value in
                        Text(StandardInput.label(value)).tag(value)
                    }
                }
                Toggle("Only switch on arrival (3+ computers)", isOn: $arrival)
                Text(
                    "The test switches away and back. If the link drops, return using the monitor’s Input menu."
                )
                .foregroundStyle(.secondary)
                Button("Test both inputs") {
                    if let route = try? input.profile(other: target, arrivalOnly: arrival) {
                        model.runStandard(trial: route)
                    }
                }.buttonStyle(PanelButton(selected: true, padded: true)).disabled(
                    target == 0 || target == input.current)
            }
        }.font(.system(size: 12)).disabled(model.busy)
    }

    private func port(_ title: String, _ value: Int, _ source: InputSourceManager) -> some View {
        Button {
            model.invoke(.input(source))
        } label: {
            VStack(spacing: 4) {
                Text(title).fontWeight(.semibold)
                Text(StandardInput.label(value))
            }.frame(maxWidth: .infinity, minHeight: 58)
        }.buttonStyle(PanelButton(selected: input.current == value, tile: true))
    }
}
