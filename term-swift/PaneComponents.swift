import SwiftUI

/// The pane's title bar: a centered serif title with a squiggle, like the
/// terminal's, and a row of actions beneath it.
struct PaneHeader<Leading: View, Trailing: View>: View {
    let title: LocalizedStringKey
    let subtitle: String?
    let palette: ThemePalette
    /// Width of the content column below, so the action row lines up with it.
    let columnWidth: CGFloat
    /// False when both action slots are empty, so no empty row is laid out.
    private let hasActions: Bool
    @ViewBuilder let leading: Leading
    @ViewBuilder let trailing: Trailing

    init(title: LocalizedStringKey, subtitle: String? = nil, palette: ThemePalette, columnWidth: CGFloat = 600,
         @ViewBuilder leading: () -> Leading, @ViewBuilder trailing: () -> Trailing) {
        self.init(title: title, subtitle: subtitle, palette: palette, columnWidth: columnWidth,
                  hasActions: true, leading: leading, trailing: trailing)
    }

    private init(title: LocalizedStringKey, subtitle: String?, palette: ThemePalette, columnWidth: CGFloat,
                 hasActions: Bool, @ViewBuilder leading: () -> Leading, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.subtitle = subtitle
        self.palette = palette
        self.columnWidth = columnWidth
        self.hasActions = hasActions
        self.leading = leading()
        self.trailing = trailing()
    }

    var body: some View {
        VStack(spacing: 0) {
            // Leave room for the traffic lights and sidebar toggle.
            VStack(spacing: 12) {
                Text(title)
                    .font(palette.title(22))
                    .foregroundStyle(palette.primary)
                    .lineLimit(1)
                    .squiggleUnderline()
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(verbatim: subtitle)
                        .font(palette.mono(12))
                        .foregroundStyle(palette.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .padding(.top, 10)
            .padding(.horizontal, 84)
            // Tall enough for the title bar buttons; tighter without a subtitle.
            .frame(height: subtitle == nil ? 58 : 78, alignment: .top)
            .frame(maxWidth: .infinity)

            if hasActions {
                HStack {
                    leading
                    Spacer()
                    trailing
                }
                .padding(.horizontal, 28)
                .frame(maxWidth: columnWidth)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 30)
            }
            Color.clear.frame(height: 14)
        }
    }
}

extension PaneHeader where Leading == EmptyView, Trailing == EmptyView {
    /// A header with a title (and optional subtitle) but no action row.
    init(title: LocalizedStringKey, subtitle: String? = nil, palette: ThemePalette, columnWidth: CGFloat = 600) {
        self.init(title: title, subtitle: subtitle, palette: palette, columnWidth: columnWidth,
                  hasActions: false, leading: { EmptyView() }, trailing: { EmptyView() })
    }
}

/// A titled, dashed-outline card that groups related controls in a pane.
struct PaneCard<Content: View>: View {
    let title: LocalizedStringKey
    let symbol: String
    let palette: ThemePalette
    @ViewBuilder let content: Content

    init(_ title: LocalizedStringKey, symbol: String, palette: ThemePalette,
         @ViewBuilder content: () -> Content) {
        self.title = title
        self.symbol = symbol
        self.palette = palette
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(title, systemImage: symbol)
                .font(palette.mono(11).weight(.semibold))
                .textCase(.uppercase)
                .tracking(1)
                .foregroundStyle(palette.secondary)
            content
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(palette.rule, style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
        }
    }
}
