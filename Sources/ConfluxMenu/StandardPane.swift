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
                Text("Input").font(.headline)
                GlassGroup {
                    HStack(spacing: 10) {
                        port("This Mac", profile.home, .usbC)
                        if !profile.arrivalOnly { port("Other computer", profile.other, .hdmi1) }
                    }
                }
                Divider()
                Button {
                    model.pane = .devices
                } label: {
                    HStack {
                        Label(
                            model.devices.mode == .bluetooth ? "Bluetooth" : "Set up Bluetooth",
                            systemImage: "keyboard")
                        Spacer()
                        if model.devices.mode == .bluetooth {
                            Text(profile.arrivalOnly ? "On arrival" : "Two computers")
                                .foregroundStyle(.secondary)
                        }
                        Image(systemName: "chevron.right")
                    }.padding(.horizontal, 4)
                }
            } else if model.tested != nil {
                Text("Did you see both screens?").font(.headline)
                Text(
                    "Save only if the other computer appeared, then this Mac returned."
                )
                HStack {
                    Button("Cancel") { model.tested = nil }
                    Spacer()
                    Button("Save inputs") { model.confirmTest() }.buttonStyle(
                        PanelButton(selected: true, padded: true))
                }
            } else {
                Text("This Mac  ·  " + StandardInput.label(input.current)).font(.headline)
                Text(
                    "Use full screen. USB-C may appear as DP."
                )
                Picker("Other input", selection: $target) {
                    Text("Choose…").tag(0)
                    ForEach(input.ports.filter { $0 != input.current }, id: \.self) { value in
                        Text(StandardInput.label(value)).tag(value)
                    }
                }
                Toggle("Arrival mode (3+ computers)", isOn: $arrival)
                    .help(
                        "Run Conflux on each computer. Each one selects its input when both devices arrive.")
                Text(
                    "The test switches away and back. If needed, return via the monitor’s Input menu."
                )
                .foregroundStyle(.secondary)
                Button("Test both inputs") {
                    if let route = try? input.profile(other: target, arrivalOnly: arrival) {
                        model.runStandard(trial: route)
                    }
                }.buttonStyle(PanelButton(selected: true, padded: true)).disabled(
                    target == 0 || target == input.current)
            }
        }.font(.system(size: 13)).disabled(model.busy)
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
