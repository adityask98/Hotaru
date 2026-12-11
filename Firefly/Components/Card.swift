import SwiftUI

/// The app's shared surface treatment for content.
///
/// Content sits on solid grouped surfaces — a `systemGroupedBackground` page with
/// `secondarySystemGroupedBackground` cards — so it stays crisp and legible, and the
/// Liquid Glass tab bar, toolbars and floating button read as a separate layer above it.
/// Glass and translucent materials are reserved for that control layer (HIG: Materials).
enum CardStyle {
    /// The one corner radius for cards across the app.
    static let cornerRadius: CGFloat = 20
    /// Inner padding for card content.
    static let padding: CGFloat = 16
}

extension View {
    /// Fills the view with the card surface, clipped to the shared continuous corner radius.
    func cardBackground(cornerRadius: CGFloat = CardStyle.cornerRadius) -> some View {
        background(
            Color(.secondarySystemGroupedBackground),
            in: .rect(cornerRadius: cornerRadius, style: .continuous)
        )
    }

    /// The page background cards sit on. Apply to a screen's scroll view.
    func groupedPageBackground() -> some View {
        background(Color(.systemGroupedBackground))
    }
}

/// A padded, full-width card with the shared surface treatment.
struct Card<Content: View>: View {
    var padding: CGFloat = CardStyle.padding
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardBackground()
    }
}
