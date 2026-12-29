import SwiftUI

struct SearchPage: View {
    @State private var searchVM = SearchViewModel()

    var body: some View {
        NavigationStack {
            Group {
                if let results = searchVM.searchResults, results.data?.isEmpty == false,
                   !searchVM.searchText.isEmpty, searchVM.errorMessage == nil {
                    // Earlier results stay up, dimmed, while a refined search is on its way
                    SearchTransactionsView(transactions: results)
                        .opacity(searchVM.isSearching ? 0.5 : 1)
                        .animation(.easeInOut(duration: 0.2), value: searchVM.isSearching)
                } else if searchVM.isSearching {
                    ProgressView("Searching…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let errorMessage = searchVM.errorMessage {
                    ErrorStateView(message: errorMessage) {
                        searchVM.search()
                    }
                } else if searchVM.searchResults != nil, !searchVM.searchText.isEmpty {
                    ContentUnavailableView.search(text: searchVM.searchDebouncedText)
                } else {
                    ContentUnavailableView(
                        "Search for transactions",
                        systemImage: "magnifyingglass",
                        description: Text("Enter keywords in the search bar.")
                    )
                }
            }
            .scrollDismissesKeyboard(.immediately)
            .searchable(text: $searchVM.searchText, placement: .toolbar, prompt: "Search transactions")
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
