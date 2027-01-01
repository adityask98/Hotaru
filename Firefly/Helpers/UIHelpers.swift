import Foundation
import SwiftUI

nonisolated func formatAmount(_ amount: String, symbol: String?) -> String {
    guard let doubleAmount = Double(amount) else {
        return "Unknown Amount"
    }
    return formatAmount(Decimal(doubleAmount), symbol: symbol)
}

/// Formats an amount in its own currency. When the server didn't say which currency that is,
/// Firefly's primary currency is used; with neither known, the number is shown without a symbol.
///
/// `decimalPlaces` is the currency's own (JPY has 0, most others 2). Without it the formatter
/// falls back to the *device locale's* currency, which shows e.g. "¥1,234.00" for yen.
nonisolated func formatAmount(_ amount: Decimal, symbol: String?, decimalPlaces: Int? = nil) -> String {
    let primary = PrimaryCurrency.saved
    let resolvedSymbol = symbol ?? primary?.symbol
    // The primary currency's decimal places only apply to amounts in that currency.
    let places = decimalPlaces ?? (resolvedSymbol == primary?.symbol ? primary?.decimalPlaces : nil)

    let formatter = NumberFormatter()
    if let resolvedSymbol {
        formatter.numberStyle = .currency
        formatter.currencySymbol = resolvedSymbol
    } else {
        formatter.numberStyle = .decimal
    }
    if let places {
        formatter.minimumFractionDigits = places
        formatter.maximumFractionDigits = places
    }
    return formatter.string(from: amount as NSNumber) ?? "Unknown Amount"
}

/// Check if a transaction is a split transaction by counting the number of attributes.transactions
func isSplitTransaction(_ transaction: TransactionsDatum) -> Bool {
    transaction.attributes?.transactions?.count ?? 1 > 1
}

func isSplitTransaction(_ postTransaction: PostTransaction) -> Bool {
    postTransaction.transactions?.count ?? 1 > 1
}

/// Title for the transaction.
func transactionMainTitle(_ transaction: TransactionsDatum) -> String {
    if transaction.isSplitTransaction {
        if let groupTitle = transaction.attributes?.groupTitle, !groupTitle.isEmpty {
            return groupTitle
        }
    }

    return transaction.attributes?.transactions?.first?.description ?? "Unknown Description"
}

func calculateTransactionTotalAmount(_ transaction: TransactionsDatum) -> Decimal {
    guard let transactions = transaction.attributes?.transactions else {
        return 0
    }

    return transactions.reduce(Decimal.zero) { sum, transaction in
        sum + (Decimal(string: transaction.amount ?? "0") ?? 0)
    }
}

func transactionTypeIcon(_ type: String) -> String {
    switch type {
    case "withdrawal":
        return "arrowshape.down.circle.fill"
    case "transfer":
        return "arrow.left.arrow.right.circle.fill"
    case "deposit":
        return "arrowshape.up.circle.fill"
    default:
        return "circle.badge.questionmark.fill"
    }
}

/// The glyph for a transaction type, drawn inside a tinted circle (`TransactionTypeBadge`),
/// so these are the plain variants rather than `transactionTypeIcon`'s `.circle.fill` ones.
func transactionTypeSymbol(_ type: String) -> String {
    switch type {
    case "withdrawal":
        return "arrowshape.down.fill"
    case "transfer":
        return "arrow.left.arrow.right"
    case "deposit":
        return "arrowshape.up.fill"
    default:
        return "questionmark"
    }
}

func transactionTypeStyle(_ type: String) -> LinearGradient {
    switch type {
    case "withdrawal":
        return LinearGradient(
            gradient: Gradient(colors: [Color.red.opacity(0.6), .red]),
            startPoint: .leading, endPoint: .trailing
        )
    case "deposit":
        return LinearGradient(
            gradient: Gradient(colors: [Color.green.opacity(0.6), .green]),
            startPoint: .leading, endPoint: .trailing
        )
    case "transfer":
        return LinearGradient(
            gradient: Gradient(colors: [Color.blue.opacity(0.6), .blue]),
            startPoint: .leading, endPoint: .trailing
        )
    default:
        return LinearGradient(
            gradient: Gradient(colors: [Color.gray.opacity(0.6), .gray]),
            startPoint: .leading, endPoint: .trailing
        )
    }
}

func transactionTypeColor(type: String) -> Color {
    switch type {
    case "withdrawal":
        return .red
    case "deposit":
        return .green
    case "transfer":
        return .blue
    default:
        return .gray
    }
}

/// Converts API transaction type to display type
func convertTypeToDisplay(_ apiType: String) -> String {
    switch apiType.lowercased() {
    case "withdrawal":
        return "Withdrawal"
    case "deposit":
        return "Income"
    case "transfer":
        return "Transfer"
    default:
        return "Withdrawal"
    }
}

/// Runs `callback` on the main actor after a delay (in seconds).
@MainActor
func doThisAfter(_ seconds: Double, callback: @escaping @MainActor () -> Void) {
    Task {
        try? await Task.sleep(for: .seconds(seconds))
        callback()
    }
}

/// Async overload: suspends for the delay, then awaits `callback`.
func doThisAfter(_ seconds: Double, callback: @escaping () async -> Void) async {
    try? await Task.sleep(for: .seconds(seconds))
    await callback()
}

// Amounts are held and sent to the API as plain strings with a "." decimal separator
// ("1234.5"). Only what's on screen follows the region's separators.

/// Formats a plain amount string for an amount field, preserving in-progress decimal input
/// (e.g. a trailing separator or partial fraction digits).
nonisolated func formatAmountForDisplay(_ raw: String, locale: Locale = .current) -> String {
    let parts = raw.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
    var integerPart = parts.first.map(String.init) ?? ""

    if let value = Decimal(string: integerPart, locale: Locale(identifier: "en_US_POSIX")) {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        integerPart = formatter.string(from: value as NSDecimalNumber) ?? integerPart
    }

    guard parts.count > 1 else { return integerPart }
    return integerPart + (locale.decimalSeparator ?? ".") + parts[1]
}

/// Turns what's in an amount field back into a plain amount string, dropping grouping separators.
nonisolated func parseAmountInput(_ input: String, locale: Locale = .current) -> String {
    let separator = locale.decimalSeparator ?? "."
    var result = ""
    for character in input {
        if let digit = character.wholeNumberValue, digit < 10 {
            result += String(digit)
        } else if String(character) == separator, !result.contains(".") {
            result += "."
        }
    }
    return result
}

/// How many decimals a plain amount string has, not counting trailing zeros.
nonisolated func amountDecimalPlaces(_ raw: String) -> Int {
    let parts = raw.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
    guard parts.count > 1 else { return 0 }
    return parts[1].reversed().drop { $0 == "0" }.count
}

/// Cuts a plain amount string to `places` decimals, dropping the separator when there are none.
nonisolated func limitAmountDecimals(_ raw: String, to places: Int?) -> String {
    let parts = raw.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
    guard let places, parts.count > 1 else { return raw }
    return places == 0 ? String(parts[0]) : "\(parts[0]).\(parts[1].prefix(places))"
}

/// Rounds an amount from the API to the currency's decimal places, as a plain amount string.
nonisolated func formatAmountForTextField(_ amountString: String, decimalPlace: Int) -> String {
    guard let amount = Double(amountString) else {
        return ""
    }
    let formatter = NumberFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.numberStyle = .decimal
    formatter.minimumFractionDigits = 0
    formatter.maximumFractionDigits = decimalPlace
    formatter.usesGroupingSeparator = false
    return formatter.string(from: NSNumber(value: amount)) ?? ""
}
