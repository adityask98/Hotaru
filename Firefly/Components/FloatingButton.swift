import SwiftUI

/// The floating action button in the bottom-trailing corner.
///
/// A prominent Liquid Glass button, so it sits in the same floating control layer as the tab
/// bar rather than on the content. Tinted with the app accent colour unless a tint is given.
public struct FloatingButton: View {
    public var action: () -> Void
    public var imageSystemName = "plus"
    public var tint: Color?
    public var accessibilityLabel = "Add"

    @State private var feedbackTrigger = 0

    public init(
        action: @escaping () -> Void,
        imageSystemName: String = "plus",
        tint: Color? = nil,
        accessibilityLabel: String = "Add"
    ) {
        self.action = action
        self.imageSystemName = imageSystemName
        self.tint = tint
        self.accessibilityLabel = accessibilityLabel
    }

    public var body: some View {
        Button {
            feedbackTrigger += 1
            action()
        } label: {
            Image(systemName: imageSystemName)
                // Morphs between symbols (e.g. the Accounts eye toggle) when the
                // caller changes `imageSystemName` inside `withAnimation`
                    .contentTransition(.symbolEffect(.replace))
                    .font(.title2.weight(.semibold))
                    .frame(minWidth: 32, minHeight: 32)
                    .padding(8)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.circle)
        .tint(tint ?? .accentColor)
        .padding()
        .accessibilityLabel(accessibilityLabel)
        .sensoryFeedback(.impact, trigger: feedbackTrigger)
    }
}

#Preview {
    ZStack(alignment: .bottomTrailing) {
        Color(.systemGroupedBackground).ignoresSafeArea()
        FloatingButton(action: {})
    }
}
