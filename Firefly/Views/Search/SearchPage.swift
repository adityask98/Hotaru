import SwiftUI

struct SearchPage: View {
    @State private var searchVM = SearchViewModel()

    var body: some View {
        NavigationStack {
            Group {
                if searchVM.isLoading {
                    LoadingSpinner()
                } else if let errorMessage = searchVM.errorMessage {
                    ErrorStateView(message: errorMessage) {
                        searchVM.search()
                    }
                } else if let searchResults = searchVM.searchResults {
                    if searchResults.data?.isEmpty == false {
                        Text("Results for \"\(searchVM.searchDebouncedText)\"")
                            .font(.headline)
                        SearchTransactionsView(transactions: searchResults)
                    } else {
                        ContentUnavailableView.search(text: searchVM.searchDebouncedText)
                    }
                } else {
                    // No search has run yet (empty field, or debounce still pending)
                    ContentUnavailableView(
                        "Search for transactions",
                        systemImage: "magnifyingglass",
                        description: Text("Enter keywords in the search bar.")
                    )
                }
            }
            .scrollDismissesKeyboard(.immediately)
            .searchable(text: $searchVM.searchText, placement: .toolbar, prompt: "Search transactions")
            .onChange(of: searchVM.searchDebouncedText) { _, _ in
                searchVM.search()
            }
            .navigationTitle("Search")
            .transactionNavigationDestination()
            .navigationBarTitleDisplayMode(.inline)
        }
        .transactionNavigationScope()
    }
}

struct SearchTransactionsView: View {
    var transactions: Transactions
    @State private var transactionsLoaded = false
    @Environment(PendingDeleteManager.self) private var pendingDeleteManager

    /// Hides rows pending delete (swipe/context-menu delete), matching `TransactionsList`.
    private var visibleTransactions: [TransactionsDatum] {
        (transactions.data ?? []).filter { datum in
            guard let id = datum.id else { return true }
            return !pendingDeleteManager.hiddenIDs.contains(id)
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack {
                ForEach(visibleTransactions, id: \.id) { transactionData in
                    TransactionsRow(transaction: transactionData)
                        .animation(
                            .easeIn(duration: 0.3).delay(0.05), value: transactionsLoaded
                        )
                        .onAppear {
                            transactionsLoaded = true
                        }
                }
            }
            .transactionSwipeActionsContainer()
        }
    }
}

// #Preview {
//  SearchPage()
// }
