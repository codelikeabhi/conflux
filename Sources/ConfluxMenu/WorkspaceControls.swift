import ConfluxKit
import SwiftUI

struct WorkspaceControls: View {
    @ObservedObject var model: MenuModel
    let arrivalOnly: Bool

    private func preset(_ name: String, _ value: WorkspacePreset) -> some View {
        let selected = model.workspace.desk.selected(value, inputs: model.workspace.inputs)
        return Button {
            model.applyWorkspace(value)
        } label: {
            Text(name).fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 36)
        }.buttonStyle(PanelButton(selected: selected, tile: true))
            .accessibilityAddTraits(selected ? .isSelected : [])
    }

    var body: some View {
        if arrivalOnly {
            preset("Return All to This Mac", .local)
        } else {
            HStack {
                Text("This Mac").fontWeight(.semibold)
                Spacer()
                let work = model.workspace.desk.workIsLocal
                PanelSelector(label: "This Mac", value: work ? "Work" : "Personal", items: [
                    PanelOption(title: "Work", selected: work) { model.changeWorkComputer(true) },
                    PanelOption(title: "Personal", selected: !work) { model.changeWorkComputer(false) }
                ]).frame(width: 121)
            }
            GlassGroup {
                HStack(spacing: 6) {
                    preset("Work", .work)
                    preset("Personal", .personal)
                    preset("Mixed", .mixed)
                }
            }
            Text("Mixed · Display 1 uses Work. Others use Personal.")
                .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
        }
        WorkspaceScreens(model: model)
    }
}

struct WorkspaceRecovery: View {
    @ObservedObject var model: MenuModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(model.workspace.issue ?? "Check Displays")
                .fontWeight(.medium).lineLimit(3)
            WorkspaceScreens(model: model)
            Text("If Return fails, select the Mac input on the display, then refresh.")
                .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
            Button("Refresh Displays") { model.run() }
        }.font(.system(size: 13)).disabled(model.busy)
    }
}

private struct WorkspaceScreens: View {
    @ObservedObject var model: MenuModel

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                ForEach(model.workspace.profiles.indices, id: \.self) { index in
                    let route = model.workspace.profiles[index]
                    let screen = model.workspace.inputs.first { $0.id == route.id }
                    let local = screen?.current == route.home
                    HStack(spacing: 8) {
                        Text("\(index + 1)").monospacedDigit().foregroundStyle(.secondary)
                        Text(screen?.modelName ?? "Display \(index + 1)").fontWeight(.medium)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        Text(screen.map { StandardInput.label($0.current) } ?? "Unknown")
                            .lineLimit(1).font(.system(size: 12))
                        if !local {
                            Button("Return") { model.returnScreen(route) }
                                .accessibilityLabel("Return display \(index + 1) to this Mac")
                        } else {
                            Image(systemName: "laptopcomputer").frame(width: 54)
                                .accessibilityLabel("On This Mac")
                        }
                    }.frame(minHeight: 34)
                }
            }
        }.frame(height: 78)
    }
}
