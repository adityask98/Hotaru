import Foundation

@MainActor
@Observable
final class AccountDetailViewModel {
    private let paginationManager: TransactionsPaginationManager

    let accountID: String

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

    init(accountID: String) {
        self.accountID = accountID
        paginationManager = TransactionsPaginationManager(
            apiProvider: AccountTransactionsAPIProvider(accountId: accountID)
        )
    }

    func fetchTransactions(loadMore: Bool = false) async {
        await paginationManager.fetchTransactions(loadMore: loadMore)
    }
}
