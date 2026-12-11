import Foundation

@MainActor
@Observable
final class CategoryDetailViewModel {
    var category: CategoriesDatum?
    var isLoading = false

    private let paginationManager: TransactionsPaginationManager

    let categoryId: String

    var transactions: Transactions? {
        paginationManager.transactions
    }

    var transactionsIsLoading: Bool {
        paginationManager.isLoading
    }

    var hasMorePages: Bool {
        paginationManager.hasMorePages
    }

    var transactionsErrorMessage: String? {
        paginationManager.errorMessage
    }

    init(categoryId: String) {
        self.categoryId = categoryId
        paginationManager = TransactionsPaginationManager(
            apiProvider: CategoryTransactionsAPIProvider(categoryId: categoryId)
        )
    }

    func fetchTransactions(loadMore: Bool = false) async {
        await paginationManager.fetchTransactions(loadMore: loadMore)
    }
}
