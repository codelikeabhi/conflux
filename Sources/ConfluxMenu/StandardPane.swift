import ConfluxKit
import SwiftUI

struct StandardPane: View {
    @ObservedObject var model: MenuModel
    let input: StandardInput
    @State private var target = 0
    @State private var arrival = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let profile = model.profile {
                if model.workspace.inputs.count > 1 {
                    WorkspaceControls(model: model, arrivalOnly: profile.arrivalOnly)
                } else {
                    Text("Input").font(.headline)
                    GlassGroup {
                        HStack(spacing: 10) {
                            port("This Mac", profile.home, .usbC)
                            if !profile.arrivalOnly { port("Computer 2", profile.other, .hdmi1) }
                        }
                    }
                }
                Divider()
                Button {
                    model.pane = .devices
                } label: {
                    HStack {
                        Label(
                            model.devices.mode == .off ? "Set Up Devices" : model.devices.mode.rawValue,
                            systemImage: "keyboard")
                        Spacer()
                        if model.devices.mode != .off {
                            Text(profile.arrivalOnly ? "On Arrival" : "Two Computers")
                                .foregroundStyle(.secondary)
                        }
                        Image(systemName: "chevron.right")
                    }.padding(.horizontal, 4)
                }
            } else if model.tested != nil {
                Text("Did both inputs appear on \(input.modelName)?").font(.headline)
                Text(
                    "Save only if you saw the other computer and then this Mac."
                )
                HStack {
                    Button("Cancel") {
                        model.workspace.tested = nil
                        model.compatibilityOutcome = .inconclusive
                    }
                    Spacer()
                    Button("Save Inputs") { model.confirmTest() }.buttonStyle(
                        PanelButton(selected: true, padded: true))
                }
            } else {
                setup
            }
        }.font(.system(size: 13)).disabled(model.busy)
    }

    private var setup: some View {
        let canTest = input.ports.contains(target) && target != input.current
        let detail = Color(white: scheme == .dark ? 0.84 : 0.29)
        let prior = model.workspace.profiles
        return VStack(spacing: 10) {
            if model.workspace.inputs.count > 1 {
                HStack {
                    Text(input.modelName).fontWeight(.semibold).lineLimit(1)
                    Spacer()
                    Text("Display \(prior.count + 1) of \(model.workspace.inputs.count)").foregroundStyle(
                        detail)
                }
            }
            PanelRows {
                HStack {
                    rowTitle("This Mac", "laptopcomputer")
                    Spacer()
                    Text(StandardInput.label(input.current))
                        .foregroundStyle(detail)
                        .help("USB-C can appear as DisplayPort.")
                }.frame(height: 43)
                Divider()
                HStack {
                    rowTitle("Other Input", "display")
                    Spacer()
                    PanelSelector(label: "Other Input",
                        value: target == 0 ? "Choose…" : StandardInput.label(target),
                        items: input.ports.filter { $0 != input.current }.map { port in
                            PanelOption(title: StandardInput.label(port), selected: port == target) {
                                target = port
                            }
                        }).frame(width: 141)
                }.frame(height: 43)
            }
            Toggle(isOn: prior.first.map { .constant($0.arrivalOnly) } ?? $arrival) {
                HStack {
                    Text("Arrival Mode").fontWeight(.medium)
                    Spacer()
                    Text("3+ Computers").foregroundStyle(detail).font(.system(size: 12))
                }
            }
            .toggleStyle(.switch)
            .disabled(!prior.isEmpty)
            .help("Each computer selects its own input when both devices arrive.")
            .padding(.horizontal, 4)
            VStack(spacing: 10) {
                Text(
                    canTest
                        ? "The picture switches twice. Use the monitor’s Input menu if it stays away."
                        : "Show this Mac full screen, then choose the other computer’s input."
                )
                .foregroundStyle(detail).multilineTextAlignment(.center)
                .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 34)
                Button {
                    if let route = try? input.profile(
                        other: target, arrivalOnly: prior.first?.arrivalOnly ?? arrival)
                    {
                        model.runStandard(trial: route)
                    }
                } label: {
                    Text("Test Both Inputs").fontWeight(.semibold)
                        .frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(PanelButton(selected: canTest, tile: true))
                .disabled(!canTest)
                .opacity(canTest ? 1 : 0.6)
            }
        }
    }

    private func rowTitle(_ title: String, _ symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).frame(width: 20).foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            Text(title).fontWeight(.medium)
        }
    }

    private func port(_ title: String, _ value: Int, _ source: InputSourceManager) -> some View {
        Button {
            model.invoke(.input(source))
        } label: {
            HStack(spacing: 8) {
                Image(systemName: source == .usbC ? "laptopcomputer" : "desktopcomputer")
                    .font(.system(size: 18)).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.82)
                    Text(StandardInput.label(value)).font(.system(size: 12)).lineLimit(1)
                }
                Spacer(minLength: 0)
            }.padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 56)
        }.buttonStyle(PanelButton(selected: input.current == value, tile: true))
    }
}
