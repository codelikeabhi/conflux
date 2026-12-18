import ConfluxKit
import SwiftUI

struct PanelOption {
    let title: String
    var selected = false
    var icon: String?
    let choose: () -> Void
}

final class PanelOptions: ObservableObject {
    struct List {
        let label: String
        let anchor: CGRect
        let items: [PanelOption]
    }

    @Published var list: List?

    func select(_ item: PanelOption) {
        list = nil
        item.choose()
    }
}

/// Present inside the fixed MenuBarExtra. No second window can take focus,
/// and changing the selection never changes the panel's intrinsic size.
struct PanelSelector: View {
    @EnvironmentObject private var options: PanelOptions
    let label: String
    let value: String
    let items: [PanelOption]

    var body: some View {
        GeometryReader { geometry in
            Button {
                options.list = .init(label: label, anchor: geometry.frame(in: .named("panel")), items: items)
            } label: {
                HStack(spacing: 5) {
                    Text(value).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                }.padding(.horizontal, 10).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .buttonStyle(PanelButton(tile: true))
            .accessibilityLabel(label).accessibilityValue(value)
            .accessibilityHint("Show choices").help(value)
            .disabled(items.isEmpty)
        }.frame(height: 30)
    }
}

struct DeviceSelector: View {
    @ObservedObject var devices: DeviceManager
    let keyboard: Bool
    private var label: String { keyboard ? "Keyboard" : "Mouse" }

    var body: some View {
        let selected = keyboard ? devices.keyboard : devices.mouse
        let available = devices.available.filter { item in
            item.keyboard == keyboard && devices.available.filter { $0.id == item.id }.count == 1
        }
        var items = available.map { item in
            let duplicate = available.filter { $0.name == item.name }.count > 1
            return PanelOption(title: duplicate ? item.name + " · " + item.id.prefix(5) : item.name,
                               selected: item.id == selected?.id) {
                devices.choose(item)
            }
        }
        if let selected, !available.contains(where: { $0.id == selected.id }) {
            items.insert(PanelOption(title: selected.name + " · Away", selected: true) {}, at: 0)
        }
        return PanelSelector(label: label, value: selected?.name ?? "Choose " + label,
                      items: items + [PanelOption(title: "Refresh Devices", icon: "arrow.clockwise") {
                          devices.sample()
                      }])
    }
}

struct PanelOptionsOverlay: View {
    @ObservedObject var options: PanelOptions
    let list: PanelOptions.List
    @State private var highlighted = 0
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { geometry in
            let frame = SelectorPlacement.frame(anchor: list.anchor, panel: geometry.size, count: list.items.count)
            ZStack(alignment: .topLeading) {
                Button { options.list = nil } label: {
                    Color.black.opacity(0.10).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("Dismiss choices")
                .background {
                    // Handle arrows even when Full Keyboard Access is off.
                    Group {
                        Button("Previous") { highlighted = max(highlighted - 1, 0) }
                            .keyboardShortcut(.upArrow, modifiers: [])
                        Button("Next") { highlighted = min(highlighted + 1, list.items.count - 1) }
                            .keyboardShortcut(.downArrow, modifiers: [])
                    }
                    .frame(width: 0, height: 0).clipped().accessibilityHidden(true)
                }
                ScrollViewReader { reader in
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(list.items.indices, id: \.self) { index in
                                row(index).id(index)
                            }
                        }
                    }
                    .onChange(of: highlighted) { reader.scrollTo($0) }
                    .onAppear {
                        highlighted = list.items.firstIndex(where: { $0.selected }) ?? 0
                        reader.scrollTo(highlighted, anchor: .center)
                    }
                }
                .padding(SelectorPlacement.padding).frame(width: frame.width, height: frame.height)
                .background(
                    scheme == .dark ? Color(white: 0.18) : Color(white: 0.99),
                    in: RoundedRectangle(cornerRadius: PanelButton.radius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: PanelButton.radius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.14)))
                .shadow(color: .black.opacity(0.22), radius: 10, y: 4)
                .offset(x: frame.minX, y: frame.minY)
                .accessibilityElement(children: .contain).accessibilityLabel(list.label)
            }
        }
    }

    private func row(_ index: Int) -> some View {
        let entry = list.items[index]
        return Button { options.select(entry) } label: {
            HStack(spacing: 8) {
                Image(systemName: entry.icon ?? "checkmark")
                    .opacity(entry.selected || entry.icon != nil ? 1 : 0)
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.accentColor)
                    .frame(width: 17)
                Text(entry.title).font(.system(size: 13, weight: entry.selected ? .semibold : .regular))
                    .lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }.padding(.horizontal, 8).frame(height: SelectorPlacement.rowHeight)
                .background(Color.accentColor.opacity(highlighted == index ? 0.16 : 0),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(entry.title)
        .onHover { if $0 { highlighted = index } }
        .keyboardShortcut(highlighted == index ? .defaultAction : nil)
        .accessibilityAddTraits(entry.selected ? .isSelected : [])
    }
}
