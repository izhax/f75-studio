import SwiftUI

/// Lays out a main column and a side column side by side when there is room,
/// and stacks them when the window is narrow.
///
/// Uses ViewThatFits rather than GeometryReader: these views sit inside vertical
/// ScrollViews, where a GeometryReader gets no real height and its content overlaps
/// whatever follows.
struct AdaptiveSide<Content: View, Side: View>: View {
    var sideWidth: CGFloat = 300
    /// Narrowest width that still shows both columns side by side.
    var threshold: CGFloat = 1180
    var sideAlignment: VerticalAlignment = .top

    @ViewBuilder let content: () -> Content
    @ViewBuilder let side: () -> Side

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: sideAlignment, spacing: 16) {
                content()
                    .frame(minWidth: max(0, threshold - sideWidth - 16 - 280), maxWidth: .infinity, alignment: .leading)
                side()
                    .frame(width: sideWidth)
            }
            VStack(alignment: .leading, spacing: 16) {
                content()
                side()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
