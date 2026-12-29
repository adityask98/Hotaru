import SwiftUI

struct TransactionDisplaySettings: View {
    @AppStorage(UserDefaultKeys.showSourceBalanceAfter) private var showSourceBalanceAfter = false
    @AppStorage(UserDefaultKeys.showDestinationBalanceAfter) private var showDestinationBalanceAfter = false
    @AppStorage(UserDefaultKeys.transactionRowSwipeActions) private var transactionRowSwipeActions = true
    /// The icon's circle grows with its glyph
    @ScaledMetric(relativeTo: .headline) private var iconSize: CGFloat = 40

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                toggleRow(
                    icon: "arrow.up.right.circle.fill",
                    tint: .green,
                    title: "Source Balance After",
                    caption: "Show the source account's balance right after this transaction",
                    isOn: $showSourceBalanceAfter
                )
                toggleRow(
                    icon: "arrow.down.right.circle.fill",
                    tint: .blue,
                    title: "Destination Balance After",
                    caption: "Show the destination account's balance right after this transaction",
                    isOn: $showDestinationBalanceAfter
                )
                toggleRow(
                    icon: "hand.draw.fill",
                    tint: .orange,
                    title: "Swipe Actions",
                    caption: "Swipe a transaction right to edit it, or left to delete it",
                    isOn: $transactionRowSwipeActions
                )
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Transaction Display")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func toggleRow(
        icon: String, tint: Color, title: String, caption: String, isOn: Binding<Bool>
    ) -> some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(tint.opacity(0.12))
                    .frame(width: iconSize, height: iconSize)
                Image(systemName: icon)
                    .font(.headline)
                    .foregroundStyle(tint)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(caption)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Toggle("", isOn: isOn)
                .labelsHidden()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(.secondarySystemBackground))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06))
        )
    }
}

#Preview {
    NavigationStack {
        TransactionDisplaySettings()
    }
}
