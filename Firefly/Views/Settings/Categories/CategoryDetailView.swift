import SwiftUI

struct CategoryDetailView: View {
    let category: CategoriesDatum?
    @State private var viewModel: CategoryDetailViewModel

    init(category: CategoriesDatum? = nil) {
        self.category = category
        _viewModel = State(initialValue: CategoryDetailViewModel(categoryId: category?.id ?? "1"))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if let attributes = category?.attributes {
                    CategoryPeriodSummary(attributes: attributes)
                        .padding(.horizontal)
                        .padding(.top, 8)
                }

                Text("Transactions")
                    .font(.title2.weight(.bold))
                    .padding(.horizontal)
                    .padding(.top, 16)

                if viewModel.transactionsIsLoading && viewModel.transactions?.data?.isEmpty != false {
                    LoadingSpinner()
                } else if viewModel.transactions == nil,
                          let message = viewModel.transactionsErrorMessage {
                    ErrorStateView(message: message) {
                        Task { await viewModel.fetchTransactions() }
                    }
                } else {
                    TransactionsList(
                        transactions: viewModel.transactions,
                        hasMorePages: viewModel.hasMorePages,
                        onLoadMore: {
                            Task {
                                await viewModel.fetchTransactions(loadMore: true)
                            }
                        }
                    )
                    .environment(\.transactionListHidesCategory, true)
                }
            }
        }
        .contentMargins(.bottom, 24, for: .scrollContent)
        .groupedPageBackground()
        .refreshable {
            await viewModel.fetchTransactions()
        }
        .onAppear {
            Task {
                if viewModel.transactions == nil {
                    await viewModel.fetchTransactions()
                }
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: AppNotifications.transactionDeleted)
        ) { _ in
            Task { await viewModel.fetchTransactions() }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: AppNotifications.transactionCreated)
        ) { _ in
            Task { await viewModel.fetchTransactions() }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: AppNotifications.transactionUpdated)
        ) { _ in
            Task { await viewModel.fetchTransactions() }
        }
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle(category?.attributes?.name ?? String(localized: "Category"))
        .toolbar {
            ToolbarOverflowMenu {
                if let categoryID = category?.id {
                    WebviewButton(url: WebviewPaths.category(categoryID))
                }
            }
        }
        .toolbarMinimizationBehavior(.onScrollDown, for: .navigationBar)
    }
}

/// This month's spending and earnings for one category, like the Accounts balance card.
private struct CategoryPeriodSummary: View {
    let attributes: CategoriesAttributes

    var body: some View {
        let spent = attributes.spentTotal
        let earned = attributes.earnedTotal

        VStack(alignment: .leading, spacing: 4) {
            Text(formatDateRange(currentMonthFirstDate(), currentMonthLastDate()))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)

            // The figure that matters most is the headline; a category with both
            // spending and earnings (refunds, say) lists the other beneath it
            let primary = spent.amount != 0 || earned.amount == 0 ? spent : earned
            Text(formatAmount(abs(primary.amount), symbol: primary.symbol, decimalPlaces: primary.decimalPlaces))
                .font(.largeTitle.weight(.bold))
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .foregroundStyle(primary.amount > 0 ? Color.green : Color.primary)
            Text(primary.amount > 0 ? "Earned" : "Spent")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            if spent.amount != 0, earned.amount != 0 {
                Divider()
                    .padding(.vertical, 8)
                LabeledContent("Earned") {
                    Text(earned.text)
                        .monospacedDigit()
                        .foregroundStyle(.green)
                }
                .font(.subheadline)
            }
        }
        .padding(CardStyle.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    CategoryDetailView()
}
