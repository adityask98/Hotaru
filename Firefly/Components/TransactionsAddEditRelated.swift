import SwiftUI

enum TransactionType: String, CaseIterable, Identifiable {
    case withdrawal = "Withdrawal"
    case income = "Income"
    case transfer = "Transfer"

    var id: Self {
        self
    }

    var displayName: String {
        switch self {
        case .withdrawal: return String(localized: "Withdrawal")
        case .income: return String(localized: "Income")
        case .transfer: return String(localized: "Transfer")
        }
    }

    /// Firefly's own name for the type.
    var apiType: String {
        switch self {
        case .withdrawal: return "withdrawal"
        case .income: return "deposit"
        case .transfer: return "transfer"
        }
    }

    init?(apiType: String?) {
        guard let match = Self.allCases.first(where: { $0.apiType == apiType?.lowercased() }) else {
            return nil
        }
        self = match
    }

    var iconName: String {
        switch self {
        case .withdrawal: return "arrow.up.circle"
        case .income: return "arrow.down.circle"
        case .transfer: return "arrow.left.and.right.circle"
        }
    }
}
