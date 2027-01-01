import Foundation

enum TransactionsModelError: LocalizedError {
    case invalidURL
    case invalidResponse(statusCode: Int?)
    case invalidData

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return String(localized: "The server address isn't valid.")
        case .invalidResponse(let statusCode?):
            return String(localized: "The server responded with error \(statusCode).")
        case .invalidResponse(nil):
            return String(localized: "The server didn't respond as expected.")
        case .invalidData:
            return String(localized: "The server's response couldn't be read.")
        }
    }
}

enum TransactionTypes: String, CaseIterable, Identifiable {
    case all
    case withdrawal
    case withdrawals
    case expense
    case deposit
    case deposits
    case income
    case transfer
    case transfers
    case opening_balance
    case reconciliation
    case special
    case specials
    /// case default = "default"
    var id: String {
        rawValue
    }

    /// Human-readable name for pickers
    var displayName: String {
        switch self {
        case .opening_balance:
            return "Opening Balance"
        case .deposit:
            // What the Add sheet and transaction page call it
            return TransactionType.income.displayName
        default:
            return rawValue.capitalized
        }
    }

    /// The curated set shown in the filter UI; the API also accepts plurals and
    /// aliases (withdrawals/expense/income/…) but they duplicate these.
    static var filterCases: [TransactionTypes] {
        [.all, .withdrawal, .deposit, .transfer, .opening_balance, .reconciliation]
    }
}

@MainActor
@Observable
final class TransactionsViewModel {
    var startDate: Date = TransactionsViewModel.defaultStartDate
    var endDate = Date.now
    var type: TransactionTypes = .all

    private let paginationManager = TransactionsPaginationManager(
        apiProvider: MainTransactionsAPIProvider(startDate: "", endDate: "")
    )

    var transactions: Transactions? {
        get { paginationManager.transactions }
        set { paginationManager.transactions = newValue }
    }

    var isLoading: Bool {
        paginationManager.isLoading
    }

    var hasMorePages: Bool {
        paginationManager.hasMorePages
    }

    var errorMessage: String? {
        paginationManager.errorMessage
    }

    func fetchTransactions(loadMore: Bool = false) async {
        if !loadMore {
            // Rebuild the provider so fresh fetches pick up the current filter
            paginationManager.updateProvider(
                MainTransactionsAPIProvider(
                    startDate: formatDateToYYYYMMDD(startDate),
                    endDate: formatDateToYYYYMMDD(endDate),
                    type: type.rawValue
                )
            )
        }
        await paginationManager.fetchTransactions(loadMore: loadMore)
    }

    /// Default window: the last month up to today.
    nonisolated static var defaultStartDate: Date {
        Calendar.current.date(byAdding: .month, value: -1, to: Date.now)!
    }

    /// True when the date range differs from the default last-month window.
    var isDateRangeCustom: Bool {
        let calendar = Calendar.current
        return !calendar.isDate(startDate, inSameDayAs: Self.defaultStartDate)
            || !calendar.isDate(endDate, inSameDayAs: Date.now)
    }

    var hasActiveFilters: Bool {
        type != .all || isDateRangeCustom
    }

    func resetDateRange() {
        startDate = Self.defaultStartDate
        endDate = Date.now
    }

    func resetDates() {
        resetDateRange()
        type = .all
    }
}

extension TransactionsViewModel {
    static func mock() -> TransactionsViewModel {
        let viewModel = TransactionsViewModel()

        let mockTransactions = Transactions(
            data: [
                createMockTransaction(
                    id: "95", amount: "500", description: "Transit", category: "Transit",
                    date: "2024-07-02T22:01:00+02:00"
                ),
                createMockTransaction(
                    id: "94", amount: "888", description: "Conbini", category: "Eating out",
                    date: "2024-07-02T13:08:00+02:00"
                ),
                createMockTransaction(
                    id: "93", amount: "2185", description: "Groceries", category: "Groceries",
                    date: "2024-07-01T13:18:55+02:00"
                ),
                createMockTransaction(
                    id: "91", amount: "523", description: "Conbini", category: "Eating out",
                    date: "2024-06-30T21:58:00+02:00"
                ),
                createMockTransaction(
                    id: "90", amount: "1270", description: "McDonald's", category: "Eating out",
                    date: "2024-06-29T23:10:00+02:00"
                ),
            ],
            meta: TransactionsMeta(
                pagination: TransactionsPagination(
                    total: 92,
                    count: 15,
                    perPage: 15,
                    currentPage: 1,
                    totalPages: 7
                )
            ),
            links: TransactionsLinks(
                linksSelf:
                "https://demo.firefly-iii.org/api/v1/transactions?limit=15&type=default&page=1",
                first: "https://demo.firefly-iii.org/api/v1/transactions?limit=15&type=default&page=1",
                next: "https://demo.firefly-iii.org/api/v1/transactions?limit=15&type=default&page=2",
                last: "https://demo.firefly-iii.org/api/v1/transactions?limit=15&type=default&page=7"
            )
        )

        viewModel.transactions = mockTransactions

        return viewModel
    }

    private static func createMockTransaction(
        id: String, amount: String, description: String, category: String, date: String
    ) -> TransactionsDatum {
        let transaction = TransactionsTransaction(
            user: "1",
            transactionJournalID: id,
            type: "withdrawal",
            date: date,
            order: 0,
            currencyID: "18",
            currencyCode: "JPY",
            currencyName: "Japanese yen",
            currencySymbol: "¥",
            currencyDecimalPlaces: 0,
            foreignCurrencyID: nil,
            foreignCurrencyCode: nil,
            foreignCurrencySymbol: nil,
            foreignCurrencyDecimalPlaces: 0,
            amount: amount,
            foreignAmount: nil,
            description: description,
            sourceID: "5",
            sourceName: "SMBC",
            sourceIban: nil,
            sourceType: "Asset account",
            destinationID: "7",
            destinationName: "Cash account",
            destinationIban: nil,
            destinationType: "Cash account",
            budgetID: nil,
            budgetName: nil,
            categoryID: "1",
            categoryName: category,
            billID: nil,
            billName: nil,
            sourceBalanceAfter: nil,
            destinationBalanceAfter: nil,
            reconciled: false,
            notes: nil,
            tags: [],
            internalReference: nil,
            externalID: nil,
            originalSource: "ff3-v6.1.15|api-v2.0.14",
            recurrenceID: nil,
            recurrenceTotal: nil,
            recurrenceCount: nil,
            bunqPaymentID: nil,
            externalURL: nil,
            importHashV2: "hash",
            sepaCc: nil,
            sepaCTOp: nil,
            sepaCTID: nil,
            sepaDB: nil,
            sepaCountry: nil,
            sepaEp: nil,
            sepaCi: nil,
            sepaBatchID: nil,
            interestDate: nil,
            bookDate: nil,
            processDate: nil,
            dueDate: nil,
            paymentDate: nil,
            invoiceDate: nil,
            longitude: nil,
            latitude: nil,
            zoomLevel: nil,
            hasAttachments: false
        )

        return TransactionsDatum(
            type: "transactions",
            id: id,
            attributes: TransactionsAttributes(
                createdAt: "2024-07-02T15:01:51+02:00",
                updatedAt: "2024-07-02T15:01:51+02:00",
                user: "1",
                groupTitle: nil,
                transactions: [transaction]
            ),
            links: TransactionsDatumLinks(
                the0: TransactionsThe0(rel: "self", uri: "/transactions/\(id)"),
                linksSelf: "https://demo.firefly-iii.org/api/v1/transactions/\(id)"
            )
        )
    }
}
