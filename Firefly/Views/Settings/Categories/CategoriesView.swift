import SwiftUI

struct CategoriesView: View {
    @State private var viewMModel = CategoriesViewModel()
    @State private var insightStore = CategoriesInsightStore()
    @State private var didLoadOnce = false

    var body: some View {
        ScrollView {
            VStack {
                if viewMModel.isLoading {
                    LoadingSpinner()
                } else if viewMModel.categories == nil, let message = viewMModel.errorMessage {
                    ErrorStateView(message: message) {
                        Task { await viewMModel.fetchCategories() }
                    }
                    .padding(.top, 80)
                } else if viewMModel.categories?.data?.isEmpty == true {
                    EmptyStateView(message: "No categories yet")
                } else if let categories = viewMModel.categories {
                    Text(formatDateRange(currentMonthFirstDate(), currentMonthLastDate()))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal)
                    CategoriesBodyView(categories: categories)
                    // Lives here rather than on the dashboard, where it showed
                    // the same month's category spending as the bar chart
                    CategoriesDonut(insightStore: insightStore)
                }
            }
        }
        .groupedPageBackground()
        .task {
            guard !didLoadOnce else { return }
            didLoadOnce = true
            await viewMModel.fetchCategories()
        }
        .navigationTitle("Categories")
        .navigationBarTitleDisplayMode(.large)
    }
}

struct CategoriesBodyView: View {
    let categories: Categories

    @State private var opacity = 0.1

    var body: some View {
        // Adaptive, so wider screens (iPad, iPhone Duo open) get more columns.
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 160), spacing: 12)],
            spacing: 12
        ) {
            ForEach(categories.data ?? [], id: \.id) {
                category in CategoryItem(category: category)
            }
        }
        .padding()
        .opacity(opacity)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.2)) {
                opacity = 1.0
            }
        }
    }
}

struct CategoryItem: View {
    var category: CategoriesDatum

    var body: some View {
        // The card itself is the link's label, so VoiceOver reads the category and
        // the card gets the plain style's press highlight.
        NavigationLink {
            CategoryDetailView(category: category)
        } label: {
            // Same card layout as the Accounts grid: name and chevron, then the figure.
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    Text(category.attributes?.name ?? "Unknown")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(.tertiary)
                }
                let (amount, symbol) = totalAmountAndSymbol(for: category.attributes)
                Text(formatAmount(amount, symbol: symbol))
                    .font(.title2)
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .foregroundStyle(amountColor(for: amount))
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardBackground()
            .contentShape(.rect(cornerRadius: CardStyle.cornerRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .contextMenu {
            if let categoryID = category.id {
                WebviewButton(url: WebviewPaths.category(categoryID))
            }
        }
    }

    private func amountColor(for amount: Decimal) -> Color {
        if amount < 0 {
            return .red
        }
        if amount > 0 {
            return .green
        }
        return .secondary
    }

    /// `spent`/`earned` report one entry per currency actually used, so summing them
    /// directly mixes currencies together for categories with multi-currency transactions.
    /// `pc_spent`/`pc_earned` are pre-converted to the administration's primary currency,
    /// so they're always safe to sum and label with `primaryCurrencySymbol`. Falls back to
    /// the raw arrays for Firefly instances that don't return the `pc_*` fields.
    private func totalAmountAndSymbol(for attributes: CategoriesAttributes?) -> (Decimal, String?) {
        func sum(_ entries: [CategoriesEarned]?) -> Decimal {
            entries?.compactMap { Decimal(string: $0.sum ?? "0") }.reduce(0, +) ?? 0
        }

        let primarySymbol = attributes?.primaryCurrencySymbol

        if attributes?.pcSpent != nil || attributes?.pcEarned != nil {
            let spentTotal = sum(attributes?.pcSpent)
            if spentTotal != 0 {
                return (spentTotal, primarySymbol)
            }
            return (sum(attributes?.pcEarned), primarySymbol)
        }

        let spentTotal = sum(attributes?.spent)
        if spentTotal != 0 {
            return (spentTotal, attributes?.spent?.first?.currencySymbol ?? primarySymbol)
        }
        let earnedTotal = sum(attributes?.earned)
        if earnedTotal != 0 {
            return (earnedTotal, attributes?.earned?.first?.currencySymbol ?? primarySymbol)
        }
        return (0, primarySymbol)
    }
}

// #Preview {
//  CategoryItem()
// }

// #Preview {
//  CategoriesView()
// }
