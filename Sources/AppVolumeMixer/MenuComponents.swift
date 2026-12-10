import SwiftUI

/// Corner radius of a Control Center module.
let moduleCornerRadius: CGFloat = 22

/// A Control Center–style Liquid Glass module: rounded glass card with an optional bold title.
struct GlassModule<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
            }
            content
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .moduleGlass()
    }
}

extension View {
    /// Control Center module glass: clear Liquid Glass (the wallpaper shows through) with a light smoke
    /// tint so white content stays legible.
    func moduleGlass() -> some View {
        glassEffect(.clear.tint(Color.black.opacity(0.22)), in: .rect(cornerRadius: moduleCornerRadius))
    }
}

/// Full-width row with the rounded hover highlight macOS menus use.
struct MenuRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        MenuRowBody(configuration: configuration)
    }

    private struct MenuRowBody: View {
        let configuration: Configuration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(hovering ? (configuration.isPressed ? 0.14 : 0.08) : 0))
                )
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .onHover { hovering = $0 }
        }
    }
}

/// Round icon used by Control Center for selectable items; filled with the accent color when selected.
struct IconCircle: View {
    let systemName: String
    let isSelected: Bool

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .frame(width: 26, height: 26)
            .background(Circle().fill(isSelected ? Color.accentColor : Color.primary.opacity(0.1)))
    }
}
