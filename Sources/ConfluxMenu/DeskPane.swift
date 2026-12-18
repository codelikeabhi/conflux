import ConfluxKit
import SwiftUI

struct DeskPane: View {
    @ObservedObject var model: MenuModel
    private enum Section: String, CaseIterable {
        case checks = "Checks"
        case models = "Models"
        case recovery = "Recovery"
    }
    @State private var section = Section.checks
    @State private var report: DeskDiagnostics?
    @State private var checked: Date?
    @State private var checking = false
    @State private var query = ""
    @State private var pending: StandardProfile?
    private static let catalog = Result { try CompatibilityCatalog.load() }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 5) {
                ForEach(Section.allCases, id: \.self) { tab in
                    Button {
                        section = tab
                    } label: {
                        Text(tab.rawValue).fontWeight(.medium).frame(maxWidth: .infinity, minHeight: 32)
                    }
                    .buttonStyle(PanelButton(selected: tab == section, tile: true))
                    .accessibilityAddTraits(section == tab ? .isSelected : [])
                }
            }
            switch section {
            case .checks: checks
            case .models: models
            case .recovery: recovery
            }
        }
        .font(.system(size: 13))
        .onChange(of: section) { _ in pending = nil }
        .onChange(of: model.lastRefresh) { _ in
            pending = nil
            report = nil
            checked = nil
        }
        .onChange(of: model.standard) { _ in
            pending = nil
            report = nil
            checked = nil
        }
    }

    private func row(
        _ title: String, _ detail: String, icon: String = "display", warning: Bool = false
    )
        -> some View
    {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: warning ? "exclamationmark.triangle" : icon)
                .foregroundStyle(warning ? Color.orange : Color.accentColor)
                .frame(width: 18).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).fontWeight(.semibold)
                Text(detail).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    private var checks: some View {
        VStack(spacing: 9) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let report {
                        ForEach(report.findings.indices, id: \.self) { index in
                            let finding = report.findings[index]
                            row(finding.title, finding.detail, icon: "info.circle", warning: finding.warning)
                        }
                    } else {
                        row(
                            model.standard ? "Standard DDC/CI" : "LG 34U640B",
                            model.standard
                                ? "Check each display and its saved inputs."
                                : "Check the DDC link, layout and picture settings.")
                        row(
                            "Keyboard & Mouse",
                            "Check which devices are here and what could prevent a switch.",
                            icon: "keyboard")
                        if let issue = model.error ?? model.workspace.issue {
                            row("Last Display Issue", issue, warning: true)
                        }
                    }
                }.padding(.vertical, 3).frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                if checking {
                    ProgressView().controlSize(.small)
                    Text("Checking…")
                } else if let checked {
                    Text("Checked \(checked, style: .time)").font(.system(size: 12))
                } else {
                    Text("Read Only · No Uploads").font(.system(size: 12))
                }
                Spacer()
                Button(checked == nil ? "Check Desk" : "Check Again", action: check)
                    .buttonStyle(PanelButton(selected: true, padded: true))
                    .disabled(model.busy || checking || model.sleeping)
            }
        }
    }

    // Keep findings out of the live controller. A partial diagnostic pass
    // cannot mark a workspace ready, resume Follow or authorize a switch.
    private func check() {
        guard !model.busy, !checking, !model.sleeping else { return }
        let standard = model.standard
        let workspace = model.workspace.desk
        let generation = model.workspace.generation
        let last = model.lastRefresh
        checking = true
        model.queue.async {
            let result = DeskDiagnostics.check(
                standard: standard, workspace: workspace, defaults: .standard)
            DispatchQueue.main.async {
                checking = false
                guard !model.sleeping, generation == model.workspace.generation,
                    standard == model.standard, workspace == model.workspace.desk,
                    last == model.lastRefresh
                else { return }
                report = result
                checked = Date()
            }
        }
    }

    private var models: some View {
        VStack(spacing: 9) {
            HStack {
                Image(systemName: "magnifyingglass").accessibilityHidden(true)
                TextField("Brand, Model, Port or EDID", text: $query).textFieldStyle(.plain)
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain).accessibilityLabel("Clear Search")
                }
            }.padding(.horizontal, 10).frame(height: 32)
                .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: PanelButton.radius))
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    switch Self.catalog {
                    case .failure(let error):
                        row("Catalog Unavailable", error.localizedDescription, warning: true)
                    case .success(let db):
                        let records = db.search(query)
                        if records.isEmpty {
                            row(
                                "No Published Match",
                                "Check DDC/CI and test both pictures with your cable and dock.",
                                icon: "magnifyingglass")
                        } else {
                            ForEach(records.indices, id: \.self) { index in
                                let item = records[index]
                                row(item.title + " · " + item.edid, item.path)
                                    .help("Source · " + item.evidence)
                                Text(item.results).fontWeight(.medium)
                                Text(item.notes)
                                Divider()
                            }
                            Text("Test both directions with your own cable.")
                        }
                    }
                }.font(.system(size: 12)).frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
        }
    }

    private var recovery: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if let message = model.operation ?? model.error ?? model.workspace.lastRecovery ?? model
                    .workspace.issue ?? model.feedback
                {
                    Text(message).fontWeight(.medium)
                }
                if model.standard {
                    let routes = model.workspace.profiles
                    let steps = report?.steps ?? model.workspace.desk.recoverySteps(model.workspace.inputs)
                    if steps.isEmpty {
                        row(
                            "No Saved Inputs",
                            "Use the monitor’s Input menu to return. Test both pictures before saving a route."
                        )
                    } else {
                        Text("Each request rechecks one saved pair. Pause Follow before returning.").font(
                            .system(size: 12))
                        ForEach(steps, id: \.number) { step in
                            HStack(spacing: 6) {
                                row("Display \(step.number) · Mac on \(step.home)", step.detail)
                                if step.state == .home, routes.indices.contains(step.number - 1),
                                    !routes[step.number - 1].arrivalOnly
                                {
                                    let route = routes[step.number - 1]
                                    Button("Hand Back…") { pending = route }
                                } else if step.canRequest {
                                    Button("Return") {
                                        guard model.standard, routes == model.workspace.profiles,
                                            routes.indices.contains(step.number - 1)
                                        else { return }
                                        model.returnScreen(routes[step.number - 1])
                                    }.accessibilityLabel("Return display \(step.number) to \(step.home)")
                                }
                            }
                        }
                        if let route = pending, let index = routes.firstIndex(of: route) {
                            Text(
                                "Give display \(index + 1) to the other computer on \(StandardInput.label(route.other))? This Mac may lose its picture."
                            )
                            HStack {
                                Button("Cancel") { pending = nil }
                                Spacer()
                                Button("Hand Back") {
                                    pending = nil
                                    guard routes == model.workspace.profiles else { return }
                                    model.returnScreen(route, handBack: true)
                                }.buttonStyle(PanelButton(selected: true, padded: true))
                            }
                        } else {
                            Text(
                                "Hand Back uses this Mac’s working connection to return the picture to the other computer."
                            )
                            .font(.system(size: 12))
                        }
                    }
                } else {
                    row(
                        "LG 34U640B · USB-C",
                        "The LG reports stale inputs. Check the picture after switching.", warning: true)
                    if model.snapshot?.mode == .single && report?.lgCanReturn != false {
                        Button("Request USB-C") {
                            guard !model.standard, model.snapshot?.mode == .single,
                                !model.busy, !model.sleeping
                            else { return }
                            model.invoke(.input(.usbC))
                        }
                    } else {
                        Text("Check the cable and select Single before requesting USB-C.")
                    }
                    Text("If the picture stays away, use the joystick to choose Input → USB-C.").font(
                        .system(size: 12))
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }.disabled(model.busy || checking || model.sleeping || model.devices.window != nil)
    }
}
