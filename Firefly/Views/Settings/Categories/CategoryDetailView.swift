import SwiftUI

struct CategoryDetailView: View {
    let category: CategoriesDatum?
    @Environment(\.openURL) private var openURL
    @State private var viewModel: CategoryDetailViewModel

    init(category: CategoriesDatum? = nil) {
        self.category = category
        _viewModel = State(initialValue: CategoryDetailViewModel(categoryId: category?.id ?? "1"))
    }

    var body: some View {
        ScrollView {
            VStack {
                HStack {
                    Text("Recent Transactions").fontWeight(.bold).font(.title2)
                    Spacer()
                }.padding()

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
                }
            }
        }
        .groupedPageBackground()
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
        .navigationTitle(category?.attributes?.name ?? "Unknown Category")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Open Webview", systemImage: "safari") {
                        if let categoryID = category?.id {
                            SafariBuilder(apiURL: WebviewPaths.category(categoryID), openURL: openURL)
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("More options")
            }
        }
    }
}

#Preview {
    CategoryDetailView()
}
