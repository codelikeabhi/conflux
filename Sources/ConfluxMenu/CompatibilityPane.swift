import ConfluxKit
import SwiftUI

struct CompatibilityPane: View {
    @ObservedObject var model: MenuModel
    @State private var copied: String?

    private var report: String {
        var screens = model.workspace.inputs
        if screens.isEmpty, let last = model.workspace.reportInput,
           [.inconclusive, .returnFailed].contains(model.compatibilityOutcome) {
            screens = [last]
        }
        return CompatibilityReport(
            standard: model.standard, screens: screens, profiles: model.workspace.profiles,
            lg: model.snapshot, outcome: model.compatibilityOutcome
        ).text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ScrollView {
                Text(report).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .font(.system(size: 12, design: .monospaced))
            }
            .padding(10).background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: PanelButton.radius))
            if !model.standard, model.snapshot != nil {
                HStack {
                    Text("What You Saw")
                    Spacer()
                    let labels: [(CompatibilityOutcome, String)] = [(.notTested, "Not Tested"),
                        (.confirmed, "Both Pictures"), (.returnFailed, "Couldn’t Return"), (.inconclusive, "Unsure")]
                    PanelSelector(label: "What You Saw",
                        value: labels.first { $0.0 == model.compatibilityOutcome }?.1 ?? "Unsure",
                        items: labels.map { value, title in
                            PanelOption(title: title, selected: model.compatibilityOutcome == value) {
                                model.compatibilityOutcome = value
                            }
                        }).frame(width: 168)
                }
            }
            Text(model.clipboard.state == .syncing ? "Clipboard Sync will share this report." : "Review the model before sharing.")
                .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Refresh") { model.run() }
                Spacer()
                Button {
                    let board = NSPasteboard.general
                    board.clearContents()
                    if board.setString(report, forType: .string) { copied = report }
                } label: {
                    Label(copied == report ? "Copied" : "Copy Report", systemImage: "doc.on.doc")
                }.buttonStyle(PanelButton(selected: true, padded: true))
            }
        }.font(.system(size: 13)).disabled(model.busy)
    }
}
