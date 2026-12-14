import SwiftUI

struct CategoriesView: View {
    @State private var viewMModel = CategoriesViewModel()
    @State private var insightStore = CategoriesInsightStore()
    @State private var didLoadOnce = false
    @State private var donutRefresh = UUID()

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if viewMModel.isLoading, viewMModel.categories == nil {
                    LoadingSpinner()
                } else if viewMModel.categories == nil, let message = viewMModel.errorMessage {
                    ErrorStateView(message: message) {
                        Task { await viewMModel.fetchCategories() }
                    }
                    .padding(.top, 80)
                } else if viewMModel.categories?.data?.isEmpty == true {
                    EmptyStateView(message: "No categories yet")
                } else if let categories = viewMModel.categories {
                    // The overview first, then the per-category breakdown
                    CategoriesDonut(refreshTrigger: donutRefresh, insightStore: insightStore)
                    CategoriesBodyView(categories: categories)
                }
            }
            .padding(.horizontal)
            .padding(.top, 8)
        }
        .contentMargins(.bottom, 24, for: .scrollContent)
        .groupedPageBackground()
        .task {
            guard !didLoadOnce else { return }
            didLoadOnce = true
            await viewMModel.fetchCategories()
        }
        .refreshable {
            insightStore.invalidate()
            donutRefresh = UUID()
            await viewMModel.fetchCategories()
        }
        .navigationTitle("Categories")
        .navigationSubtitle(formatDateRange(currentMonthFirstDate(), currentMonthLastDate()))
        .navigationBarTitleDisplayMode(.large)
    }
}

struct CategoriesBodyView: View {
    let categories: Categories

    /// Biggest movers first; categories with nothing this period go last, alphabetically.
    private var sortedCategories: [CategoriesDatum] {
        (categories.data ?? []).sorted { lhs, rhs in
            let left = abs(lhs.attributes?.periodTotal.amount ?? 0)
            let right = abs(rhs.attributes?.periodTotal.amount ?? 0)
            if left != right {
                return left > right
            }
            return (lhs.attributes?.name ?? "")
                .localizedStandardCompare(rhs.attributes?.name ?? "") == .orderedAscending
        }
    }

    var body: some View {
        // Adaptive, so wider screens (iPad, iPhone Duo open) get more columns.
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 160), spacing: 12)],
            spacing: 12
        ) {
            ForEach(sortedCategories, id: \.id) { category in
                CategoryItem(category: category)
            }
        }
    }
}

struct CategoryItem: View {
    var category: CategoriesDatum

    private var total: CategoryPeriodTotal {
        category.attributes?.periodTotal ?? CategoryPeriodTotal(amount: 0, symbol: nil, decimalPlaces: nil)
    }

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
                // Same convention as transaction rows: a sign for direction, green only
                // for money in; nothing this period is dimmed
                Text(total.text)
                    .font(.title2)
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .foregroundStyle(total.color)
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
}

/// A category's net movement over the period the categories were fetched for.
struct CategoryPeriodTotal {
    let amount: Decimal
    let symbol: String?
    let decimalPlaces: Int?

    var text: String {
        signedAmountText(amount, symbol: symbol, decimalPlaces: decimalPlaces)
    }

    var color: Color {
        if amount > 0 {
            return .green
        }
        return amount < 0 ? .primary : .secondary
    }
}

extension CategoriesAttributes {
    /// Spent in the fetched period, as a negative number.
    var spentTotal: CategoryPeriodTotal {
        total(converted: pcSpent, raw: spent)
    }

    /// Earned in the fetched period, as a positive number.
    var earnedTotal: CategoryPeriodTotal {
        total(converted: pcEarned, raw: earned)
    }

    /// What the category card shows: spending when there is any, otherwise earnings.
    var periodTotal: CategoryPeriodTotal {
        let spent = spentTotal
        return spent.amount != 0 ? spent : earnedTotal
    }

    /// `spent`/`earned` report one entry per currency actually used, so summing them
    /// directly mixes currencies together for categories with multi-currency transactions.
    /// `pc_spent`/`pc_earned` are pre-converted to the administration's primary currency,
    /// so they're always safe to sum and label with the primary currency. Falls back to
    /// the raw arrays for Firefly instances that don't return the `pc_*` fields.
    private func total(converted: [CategoriesEarned]?, raw: [CategoriesEarned]?) -> CategoryPeriodTotal {
        func sum(_ entries: [CategoriesEarned]?) -> Decimal {
            entries?.compactMap { Decimal(string: $0.sum ?? "0") }.reduce(0, +) ?? 0
        }

        if pcSpent != nil || pcEarned != nil {
            return CategoryPeriodTotal(
                amount: sum(converted),
                symbol: primaryCurrencySymbol,
                decimalPlaces: primaryCurrencyDecimalPlaces
            )
        }
        return CategoryPeriodTotal(
            amount: sum(raw),
            symbol: raw?.first?.currencySymbol ?? primaryCurrencySymbol,
            decimalPlaces: raw?.first?.currencyDecimalPlaces ?? primaryCurrencyDecimalPlaces
        )
    }
}
