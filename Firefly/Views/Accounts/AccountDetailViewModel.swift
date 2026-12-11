import Foundation

@MainActor
@Observable
final class AccountDetailViewModel {
    var account: AccountsDatum?
    var isLoading = false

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

    func fetchAccount(accountID: String) async {
        isLoading = true
        do {
            account = try await getAccount(id: accountID)
        } catch {
            AppLog.networkError("Failed to fetch account", error)
        }
        isLoading = false
    }

    func getAccount(id: String) async throws -> AccountsDatum {
        let url = ApiPaths.accounts + "/\(id)"
        let request = try RequestBuilder(apiURL: url)
        let (data, response) = try await AppNetworking.session.data(for: request)

        guard let response = response as? HTTPURLResponse, response.statusCode == 200 else {
            throw AccountsModelError.invalidResponse
        }

        do {
            let decoder = JSONDecoder()
            return try decoder.decode(AccountsDatum.self, from: data)
        } catch {
            AppLog.networkError("Failed to decode account", error)
            throw AccountsModelError.invalidData
        }
    }
}
