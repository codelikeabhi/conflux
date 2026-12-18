import SwiftUI

struct PanelHeader: View {
    let title: String
    let subtitle: String
    let nested: Bool
    let close: () -> Void

    var body: some View {
        HStack(spacing: 11) {
            if let mark = Brand.mark {
                Image(nsImage: mark).resizable().scaledToFit().frame(width: 39, height: 39)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 16, weight: .semibold))
                Text(subtitle).font(.system(size: 13)).foregroundStyle(.secondary)
            }.lineLimit(1).minimumScaleFactor(0.9)
            Spacer(minLength: 4)
            Button(action: close) {
                Text(nested ? "Back" : "Done").font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 12).frame(height: 30)
            }.buttonStyle(PanelButton(tile: true)).keyboardShortcut(.cancelAction)
        }
    }
}

struct PanelRows<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0, content: content)
            .padding(.horizontal, 12)
            .background(Color.primary.opacity(0.055),
                        in: RoundedRectangle(cornerRadius: PanelButton.radius, style: .continuous))
    }
}

struct PanelLink: View {
    let name: String
    let icon: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: icon).foregroundStyle(Color.accentColor).frame(width: 20)
                Text(name).fontWeight(.medium)
                Spacer()
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
            }.padding(.horizontal, 12).frame(height: 35)
        }.buttonStyle(PanelButton(tile: true))
    }
}

struct ToolButton: View {
    private let name: String
    private let icon: String
    private let action: () -> Void

    init(_ name: String, _ icon: String, action: @escaping () -> Void) {
        self.name = name
        self.icon = icon
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon).foregroundStyle(Color.accentColor).frame(width: 19)
                Text(name).fontWeight(.medium).lineLimit(1).minimumScaleFactor(0.9)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }.buttonStyle(PanelButton(tile: true))
    }
}
