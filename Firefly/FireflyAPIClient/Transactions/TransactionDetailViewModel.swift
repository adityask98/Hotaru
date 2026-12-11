import Foundation

struct TransactionDetailDatum: Codable {
    var data: TransactionsDatum?
}

@MainActor
@Observable
final class TransactionDetailViewModel {
    var transaction: TransactionDetailDatum?
    var isLoading = true
    var errorMessage: String?
    var showDeleteAlert = false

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
            transaction = try await getTransaction(transactionID: transactionId)
            errorMessage = nil
        } catch {
            AppLog.networkError("Failed to fetch transaction", error)
            errorMessage = error.localizedDescription
        }
    }

    func getTransaction(transactionID: String) async throws -> TransactionDetailDatum {
        let request = try RequestBuilder(apiURL: ApiPaths.transaction(transactionID))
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
}
