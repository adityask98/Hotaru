import Foundation
import Synchronization

enum CurrenciesError: Error {
    case invalidResponse
    case decodeError
}

// MARK: - CurrencySingle

struct CurrencySingle: Codable {
    let data: CurrencyDatum?
}

// MARK: - CurrencyDatum

struct CurrencyDatum: Codable {
    let type, id: String?
    let attributes: CurrencyAttributes?
}

// MARK: - CurrencyAttributes

struct CurrencyAttributes: Codable {
    let enabled, primary: Bool?
    let code, name, symbol: String?
    let decimalPlaces: Int?

    enum CodingKeys: String, CodingKey {
        case enabled, primary, code, name, symbol
        case decimalPlaces = "decimal_places"
    }
}

// MARK: - PrimaryCurrency

/// The primary currency as last reported by the server, kept on the device so amounts
/// without a currency of their own can be formatted at launch, offline and from Shortcuts.
nonisolated struct PrimaryCurrency: Codable {
    let symbol: String
    let decimalPlaces: Int?

    /// Read from storage once and then kept in memory, since every formatted amount asks for it.
    private static let current = Mutex<PrimaryCurrency?>(
        UserDefaults.standard.data(forKey: UserDefaultKeys.primaryCurrency)
            .flatMap { try? JSONDecoder().decode(PrimaryCurrency.self, from: $0) }
    )

    static var saved: PrimaryCurrency? {
        current.withLock { $0 }
    }

    static func save(_ currency: PrimaryCurrency) {
        guard let data = try? JSONEncoder().encode(currency) else { return }
        UserDefaults.standard.set(data, forKey: UserDefaultKeys.primaryCurrency)
        current.withLock { $0 = currency }
    }

    /// Call when the server or account changes, so the old one's currency isn't shown.
    static func forget() {
        UserDefaults.standard.removeObject(forKey: UserDefaultKeys.primaryCurrency)
        current.withLock { $0 = nil }
    }
}

/// Fetches the administration's primary currency and remembers it. Used as the fallback
/// currency for amounts, and to decide which of the summary's figures leads the dashboard.
///
/// Firefly III renamed this endpoint from `/currencies/default` to
/// `/currencies/primary` in 6.3 (6.7 lists `/default` again as an alias). The
/// older path is tried when the newer one fails, in case the server predates the
/// rename. Callers should
/// treat a failure here as non-fatal — the dashboard falls back to the busiest
/// currency in the summary.
@discardableResult
func fetchPrimaryCurrency() async throws -> CurrencyAttributes? {
    let currency: CurrencyAttributes?
    do {
        currency = try await fetchCurrency(at: CurrenciesApiPaths.primary)
    } catch CurrenciesError.invalidResponse {
        currency = try await fetchCurrency(at: CurrenciesApiPaths.legacyDefault)
    }
    if let symbol = currency?.symbol {
        PrimaryCurrency.save(PrimaryCurrency(symbol: symbol, decimalPlaces: currency?.decimalPlaces))
    }
    return currency
}

private func fetchCurrency(at path: String) async throws -> CurrencyAttributes? {
    let request = try RequestBuilder(apiURL: path)

    let (data, response) = try await AppNetworking.session.data(for: request)
    guard let response = response as? HTTPURLResponse, response.statusCode == 200 else {
        throw CurrenciesError.invalidResponse
    }

    do {
        let decoder = JSONDecoder()
        return try decoder.decode(CurrencySingle.self, from: data).data?.attributes
    } catch {
        AppLog.networkError("Failed to decode primary currency", error)
        throw CurrenciesError.decodeError
    }
}
