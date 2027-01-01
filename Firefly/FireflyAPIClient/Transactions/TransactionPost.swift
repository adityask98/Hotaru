import Foundation

enum TransactionPostError: LocalizedError {
    /// The server answered but didn't accept the request; `reason` is its explanation, if any.
    case rejected(reason: String?, statusCode: Int?)

    /// Throws with the server's explanation unless it answered with `expected`.
    static func check(_ response: URLResponse, data: Data, expected: Int = 200) throws {
        let statusCode = (response as? HTTPURLResponse)?.statusCode
        guard statusCode == expected else {
            let body = try? JSONDecoder().decode(ServerErrorResponse.self, from: data)
            throw TransactionPostError.rejected(reason: body?.reason, statusCode: statusCode)
        }
    }

    var errorDescription: String? {
        switch self {
        case .rejected(let reason?, _):
            return reason
        case .rejected(nil, let statusCode?):
            return String(localized: "The server didn't accept the transaction (error \(statusCode)).")
        case .rejected(nil, nil):
            return String(localized: "The server didn't accept the transaction.")
        }
    }
}

/// Firefly's error body: a summary and, for validation errors, messages per field.
private nonisolated struct ServerErrorResponse: Decodable {
    let message: String?
    let errors: [String: [String]]?

    /// The field messages without repeats (a bad account is reported for both its ID and its
    /// name), else the summary.
    var reason: String? {
        let details = Set((errors ?? [:]).values.joined()).sorted()
        return details.isEmpty ? message : details.joined(separator: "\n")
    }
}

/// Creates a transaction and returns its ID, or nil if it was saved but the reply couldn't be read.
///
/// `location` goes into Firefly's native `latitude`/`longitude`/`zoom_level`. The spec leaves them
/// off `TransactionSplitStore`, but the server stores them — see `TransactionLocation.nativeZoomLevel`.
@discardableResult
func postTransaction(
    description: String, amount: String, date: Date, category: String, type: String,
    sourceAccount: (id: String, name: String), destinationAccount: (id: String, name: String),
    notes: String, budgetID: String? = nil, location: TransactionLocation? = nil
) async throws -> String? {
    var element = PostTransactionElement(
        type: convertTransactionType(type: type),
        date: CachedFormatters.iso8601.string(from: date),
        amount: amount,
        description: description,
        // Left out rather than sent as null when there isn't one
        budgetID: budgetID.map(Optional.some),
        categoryName: category,
        sourceID: sourceAccount.id,
        sourceName: sourceAccount.name,
        destinationID: destinationAccount.id,
        destinationName: destinationAccount.name,
        notes: notes
    )
    location?.apply(to: &element)

    let transaction = PostTransaction(
        errorIfDuplicateHash: true, applyRules: true, fireWebhooks: true,
        transactions: [element]
    )

    var request = try RequestBuilder(apiURL: PostApiPaths.addTransactions, httpMethod: "POST")

    let encoder = JSONEncoder()
    let data = try encoder.encode(transaction)
    request.httpBody = data
    let (body, response) = try await AppNetworking.session.data(for: request)
    try TransactionPostError.check(response, data: body)
    return try? JSONDecoder().decode(TransactionDetailDatum.self, from: body).data?.id
}

func editTransaction(transactionData: PostTransaction, transactionID: String) async throws {
    var request = try RequestBuilder(
        apiURL: PutApiPaths.editTransaction(transactionID), httpMethod: "PUT"
    )
    let encoder = JSONEncoder()
    let data = try encoder.encode(transactionData)
    request.httpBody = data
    let (body, response) = try await AppNetworking.session.data(for: request)
    try TransactionPostError.check(response, data: body)
}

func deleteTransaction(transactionID: String) async throws {
    let request = try RequestBuilder(
        apiURL: ApiPaths.transaction(transactionID), httpMethod: "DELETE"
    )
    let (body, response) = try await AppNetworking.session.data(for: request)
    try TransactionPostError.check(response, data: body, expected: 204)
}

func convertTransactionType(type: String) -> String {
    switch type {
    case "Expenses":
        return "withdrawal"

    case "Income":
        return "deposit"

    case "Transfer":
        return "transfer"

    default:
        return "withdrawal"
    }
}
