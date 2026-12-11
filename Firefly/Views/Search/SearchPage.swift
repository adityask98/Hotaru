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

    var body: some View {
        ScrollView {
            // Same day-grouped cards as the Transactions tab; search returns a single page.
            TransactionsList(transactions: transactions, hasMorePages: false, onLoadMore: {})
                .padding(.top, 8)
        }
        .groupedPageBackground()
    }
}

// #Preview {
//  SearchPage()
// }
