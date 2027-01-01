import Foundation

enum AutocompleteError: Error {
    case decodeError
    case categories
    case accounts
    case budgets
    case common
}

/// These endpoints cap results at a small server default unless `limit` is given, which
/// would silently hide items in the pickers.
let autocompleteListLimit = 1_000

func fetchAutocomplete<T: Codable>(for path: String) async throws -> T {
    let request = try RequestBuilder(apiURL: path)

    let (data, response) = try await AppNetworking.session.data(for: request)
    guard let response = response as? HTTPURLResponse, response.statusCode == 200 else {
        throw AutocompleteError.common
    }

    let decoder = JSONDecoder()
    return try decoder.decode(T.self, from: data)
}
