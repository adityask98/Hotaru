import Foundation

struct TransactionDetailDatum: Codable {
    var data: TransactionsDatum?
}

/// Fetches one transaction group.
func fetchTransactionGroup(id: String) async throws -> TransactionDetailDatum {
    let request = try RequestBuilder(apiURL: ApiPaths.transaction(id))
    let (data, response) = try await AppNetworking.session.data(for: request)

    guard let response = response as? HTTPURLResponse, response.statusCode == 200 else {
        throw TransactionsModelError.invalidResponse(statusCode: (response as? HTTPURLResponse)?.statusCode)
    }

    do {
        return try JSONDecoder().decode(TransactionDetailDatum.self, from: data)
    } catch {
        AppLog.networkError("Failed to decode transaction", error)
        throw TransactionsModelError.invalidData
    }
}

@MainActor
@Observable
final class TransactionDetailViewModel {
    var transaction: TransactionDetailDatum?
    var isLoading = true
    var errorMessage: String?
    /// The server no longer has this transaction, so a list showing it was out of date.
    private(set) var isDeleted = false

    let transactionId: String

    init(transactionId: String) {
        self.transactionId = transactionId
    }

    /// Initial load: shows the full-screen spinner until the transaction arrives.
    func fetchTransaction() async {
        isLoading = true
        await refreshTransaction()
        isLoading = false
    }

    /// Reloads in place (pull-to-refresh, after an edit), keeping the current
    /// content on screen instead of flashing the spinner.
    func refreshTransaction() async {
        do {
            transaction = try await fetchTransactionGroup(id: transactionId)
            errorMessage = nil
            isDeleted = false
        } catch TransactionsModelError.invalidResponse(statusCode: 404) {
            transaction = nil
            guard !isDeleted else { return }
            isDeleted = true
            // Refreshes the lists, so the row this was opened from goes away
            NotificationCenter.default.post(name: AppNotifications.transactionDeleted, object: nil)
        } catch {
            AppLog.networkError("Failed to fetch transaction", error)
            errorMessage = error.localizedDescription
        }
    }
}
