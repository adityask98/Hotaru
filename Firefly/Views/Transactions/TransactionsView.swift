import SwiftUI

struct TransactionsView: View {
    @State private var transactions = TransactionsViewModel()
    @State var addSheetShown = false
    @State private var filterShown = false
    /// Dims the list while an explicitly applied filter loads, so the old results
    /// don't read as the new ones. Pull-to-refresh, background refreshes and
    /// load-more leave the list at full opacity.
    @State private var isApplyingFilter = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 0) {
                // Full-screen spinner only before the first load; refreshes and
                // filter changes keep the list on screen so it doesn't flash
                if transactions.isLoading, transactions.transactions == nil {
                    LoadingSpinner()
                } else if transactions.transactions == nil, let message = transactions.errorMessage {
                    ErrorStateView(message: message) {
                        applyFilter()
                    }
                    Spacer()
                } else {
                    ScrollView {
                        TransactionsFilterChips(
                            transactions: transactions,
                            onChange: { applyFilter() }
                        )
                        TransactionsList(
                            transactions: transactions.transactions,
                            hasMorePages: transactions.hasMorePages,
                            onLoadMore: {
                                Task {
                                    await transactions.fetchTransactions(loadMore: true)
                                }
                            }
                        )
                    }
                    // Keeps the last row clear of the floating add button
                    .contentMargins(.bottom, 96, for: .scrollContent)
                    .opacity(isApplyingFilter ? 0.5 : 1)
                    .animation(.easeInOut(duration: 0.2), value: isApplyingFilter)
                    .refreshable {
                        // Await directly so the system refresh indicator stays up
                        // until the new data has actually arrived
                        await transactions.fetchTransactions()
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .groupedPageBackground()
            // On the root screen rather than the stack, so it doesn't follow pushed screens
            .overlay(alignment: .bottomTrailing) {
                FloatingButton(action: {
                    addSheetShown = true
                })
            }
            .onAppear {
                if transactions.transactions == nil {
                    Task {
                        await transactions.fetchTransactions()
                    }
                }
            }
            .onReceive(
                NotificationCenter.default.publisher(for: AppNotifications.transactionDeleted)
            ) { _ in
                Task { await transactions.fetchTransactions() }
            }
            .onReceive(
                NotificationCenter.default.publisher(for: AppNotifications.transactionCreated)
            ) { _ in
                Task { await transactions.fetchTransactions() }
            }
            .onReceive(
                NotificationCenter.default.publisher(for: AppNotifications.transactionUpdated)
            ) { _ in
                Task { await transactions.fetchTransactions() }
            }
            .navigationTitle("Transactions")
            .transactionNavigationDestination()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Pinned so the filter never collapses into an overflow menu
                ToolbarItem(placement: .topBarPinnedTrailing) {
                    Button {
                        filterShown = true
                    } label: {
                        // Toolbar items already sit on a glass platter, so no `.circle`
                        // variant; active filters are also listed as chips above the list.
                        Image(systemName: "line.3.horizontal.decrease")
                            .foregroundStyle(transactions
                                .hasActiveFilters ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                    }
                    .accessibilityLabel("Filter")
                    .accessibilityValue(transactions.hasActiveFilters ? "Active" : "Off")
                }
            }
        }
        .transactionNavigationScope()
        .sheet(isPresented: $filterShown) {
            TransactionsFilterSheet(
                start: transactions.startDate,
                end: transactions.endDate,
                type: transactions.type
            ) { start, end, type in
                transactions.startDate = start
                transactions.endDate = end
                transactions.type = type
                applyFilter()
            }
        }
        .sheet(isPresented: $addSheetShown) {
            TransactionCreate()
        }
    }

    private func applyFilter() {
        Task {
            isApplyingFilter = true
            await transactions.fetchTransactions()
            isApplyingFilter = false
        }
    }
}

// struct TransactionsView_Previews: PreviewProvider {
//    static var previews: some View {
//        TransactionsView(transactions: TransactionsViewModel.mock())
//    }
// }
