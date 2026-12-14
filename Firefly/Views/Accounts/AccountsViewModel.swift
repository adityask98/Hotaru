import Foundation
import SwiftUI

enum AccountsModelError: Error {
    case invalidURL
    case invalidResponse
    case invalidData
}

/// One currency's net worth: everything counted towards it, assets minus what's owed.
struct NetWorthTotal: Identifiable {
    var id: String {
        currencyCode
    }

    let currencyCode: String
    let symbol: String?
    let decimalPlaces: Int?
    let amount: Decimal
}

extension AccountsDatum {
    /// The current balance as a number, or `nil` when the API didn't send a parseable one.
    var balance: Decimal? {
        attributes?.currentBalance.flatMap { Decimal(string: $0) }
    }

    /// Counted towards net worth: active, and not opted out in Firefly III.
    var countsTowardsNetWorth: Bool {
        attributes?.active != false && attributes?.includeNetWorth != false
    }
}

@MainActor
@Observable
final class AccountsViewModel {
    /// Asset accounts, paged.
    var accounts: Accounts?
    /// Loans, debts and mortgages. Loaded alongside the first page of assets; a failure
    /// here leaves the list empty rather than failing the whole tab.
    var liabilities: [AccountsDatum] = []
    var isLoading = false
    var currentPage = 1
    var hasMorePages = true
    var errorMessage: String?
    @ObservationIgnored private var fetchTask: Task<Void, Never>?

    func fetchAccounts(loadMore: Bool = false) async {
        // Pull-to-refresh can invoke this concurrently with the initial onAppear
        // load (or fire more than once for a single gesture); cancel any prior
        // in-flight fetch so only the latest one lands.
        fetchTask?.cancel()
        let task = Task { [weak self] in
            guard let self else { return }
            await self.performFetch(loadMore: loadMore)
        }
        fetchTask = task
        await task.value
    }

    private func performFetch(loadMore: Bool) async {
        errorMessage = nil
        if loadMore {
            currentPage += 1
        } else {
            currentPage = 1
        }
        if !loadMore {
            isLoading = true
        }

        do {
            var newAccounts: Accounts

            if loadMore {
                if (accounts?.links?.next) != nil {
                    newAccounts = try await getAccountsFromURL((accounts?.links?.next)!)
                    accounts?.data?.append(contentsOf: newAccounts.data ?? [])
                    accounts?.links = newAccounts.links
                    accounts?.meta = newAccounts.meta
                }
            } else {
                // The tab never pages, and net worth needs every account, so ask for plenty
                async let assets = getAccounts(limit: 100, page: 1)
                async let owed = try? getAccounts(limit: 100, page: 1, type: "liabilities")
                accounts = try await assets
                liabilities = await owed?.data ?? []
            }

            if accounts?.meta?.pagination?.currentPage
                == accounts?.meta?.pagination?.totalPages {
                hasMorePages = false
            }
        } catch {
            if Task.isCancelled {
                return
            }
            errorMessage = "Couldn't load accounts."
            AppLog.networkError("Failed to fetch accounts", error)
        }

        if !loadMore {
            isLoading = false
        }
    }

    /// Net worth per currency across loaded assets and liabilities. Liabilities carry a
    /// negative balance in Firefly III, so a plain sum subtracts what's owed.
    var netWorth: [NetWorthTotal] {
        let counted = (accounts?.data ?? []) + liabilities
        var totals: [String: NetWorthTotal] = [:]
        var order: [String] = []
        for account in counted where account.countsTowardsNetWorth {
            guard let balance = account.balance else { continue }
            let code = account.attributes?.currencyCode ?? ""
            if let existing = totals[code] {
                totals[code] = NetWorthTotal(
                    currencyCode: code, symbol: existing.symbol,
                    decimalPlaces: existing.decimalPlaces, amount: existing.amount + balance
                )
            } else {
                order.append(code)
                totals[code] = NetWorthTotal(
                    currencyCode: code, symbol: account.attributes?.currencySymbol,
                    decimalPlaces: account.attributes?.currencyDecimalPlaces, amount: balance
                )
            }
        }
        return order.compactMap { totals[$0] }
    }

    func getAccounts(
        limit: Int = 20,
        page: Int,
        type: String = "asset"
    ) async throws -> Accounts {
        try await fetchAccountsPage(limit: limit, page: page, type: type)
    }

    func getAccountsFromURL(_ urlString: String) async throws -> Accounts {
        let request = try RequestBuilder(apiURL: urlString, ignoreBaseURL: true)

        return try await performRequest(request)
    }

    private func performRequest(_ request: URLRequest) async throws -> Accounts {
        let (data, response) = try await AppNetworking.session.data(for: request)
        guard let response = response as? HTTPURLResponse, response.statusCode == 200 else {
            throw AccountsModelError.invalidResponse
        }

        do {
            let decoder = JSONDecoder()
            return try decoder.decode(Accounts.self, from: data)
        } catch {
            AppLog.networkError("Failed to decode accounts", error)
            throw AccountsModelError.invalidData
        }
    }
}

// extension AccountsViewModel {
//    static func mock() -> AccountsViewModel {
//        let viewModel = AccountsViewModel()
//
//        let mockAccounts = Accounts(data: [
//        createMockAccou
//        ], meta: <#T##AccountsMeta?#>, links: <#T##AccountsLinks?#>)
//    }
// }
