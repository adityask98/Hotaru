import Foundation

enum UserDefaultKeys {
    static let apiTokenKey = "APIToken"
    static let baseURLKey = "DefaultURL"
    static let fireWebhooks = "FireWebhooks"
    static let webviewsInline = "WebviewsInline"
    static let undoTimeoutSeconds = "UndoTimeoutSeconds"
    static let paginationEnabled = "PaginationEnabled"
    static let selectedTheme = "selectedTheme"
    static let showSourceBalanceAfter = "ShowSourceBalanceAfter"
    static let showDestinationBalanceAfter = "ShowDestinationBalanceAfter"
    static let attachLocationToTransactions = "AttachLocationToTransactions"
    static let writeLocationToNotes = "WriteLocationToNotes"
    /// The eye button on Home and Accounts; read by every view that shows a balance.
    static let amountHidden = "amountHidden"
    /// Turns `amountHidden` on whenever the app is opened. Defaults to off.
    static let hideBalancesOnOpen = "HideBalancesOnOpen"
    /// Tab bar shrinks while scrolling down (iOS 26). Defaults to on.
    static let minimizeTabBarOnScroll = "MinimizeTabBarOnScroll"
    /// Tab bar shows icons only. Defaults to off.
    static let hideTabTitles = "HideTabTitles"
    /// The server's primary currency, saved for formatting; see `PrimaryCurrency`.
    nonisolated static let primaryCurrency = "PrimaryCurrency"
    /// The accounts the last saved transactions used; see `LastUsedAccounts`.
    static let lastUsedAccounts = "LastUsedAccounts"
    /// Swipe-to-edit/delete on transaction rows. Defaults to on.
    static let transactionRowSwipeActions = "TransactionRowSwipeActions"
}

enum ApiPaths {
    static let systemAbout = "api/v1/about"
    static let userAbout = "api/v1/about/user"
    static let transactions = "api/v1/transactions"
    static let accounts = "api/v1/accounts"
    static let categories = "api/v1/categories"
    static func account(_ id: String) -> String {
        "api/v1/accounts/\(id)"
    }

    static func accountTransactions(_ id: String) -> String {
        "api/v1/accounts/\(id)/transactions"
    }

    static func transaction(_ id: String) -> String {
        "api/v1/transactions/\(id)"
    }

    static func category(_ id: String) -> String {
        "api/v1/categories/\(id)"
    }

    static func categoryTransactions(_ id: String) -> String {
        "api/v1/categories/\(id)/transactions"
    }

    static let searchTransactions = "api/v1/search/transactions"
}

enum PostApiPaths {
    static let addCategory = "api/v1/categories"
    static let addTransactions = "api/v1/transactions"
}

enum PutApiPaths {
    static func editTransaction(_ id: String) -> String {
        "api/v1/transactions/\(id)"
    }
}

enum AutocompleteApiPaths {
    static let categories = "api/v1/autocomplete/categories"
    static let accounts = "api/v1/autocomplete/accounts"
    static let budgets = "api/v1/autocomplete/budgets"
    static let currencies = "api/v1/autocomplete/currencies"
    static let transactions = "api/v1/autocomplete/transactions"
}

enum KeychainConsts {
    static let account = "swiftFirefly"
    static let accessToken = "accessToken"
}

enum InsightsApiPaths {
    static let expenseCategories = "api/v1/insight/expense/category"
}

enum ChartsApiPaths {
    static let overview = "api/v1/chart/account/overview"
}

enum SummaryApiPaths {
    static let basic = "api/v1/summary/basic"
}

enum BudgetsApiPaths {
    static let budgets = "api/v1/budgets"
    /// All budget limits in a date range, in one call (as opposed to
    /// `/budgets/{id}/limits`, which would need one call per budget)
    static let budgetLimits = "api/v1/budget-limits"
}

enum CurrenciesApiPaths {
    static let primary = "api/v1/currencies/primary"
    /// Older name for the same endpoint, used as a fallback when `primary` fails.
    /// Firefly 6.3 renamed it to `primary`, and 6.7 lists it again as an alias.
    static let legacyDefault = "api/v1/currencies/default"
}

enum DataExportApiPaths {
    static let transactions = "api/v1/data/export/transactions"
}

enum WebviewPaths {
    static func transaction(_ id: String) -> String {
        "transactions/show/\(id)"
    }

    static func account(_ id: String) -> String {
        "accounts/show/\(id)"
    }

    static func category(_ id: String) -> String {
        "categories/show/\(id)"
    }

    static func budgets() -> String {
        "budgets/"
    }
}
