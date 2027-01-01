import SwiftUI

// Pieces shared by the Add and Edit transaction sheets.

// MARK: - Accounts

/// An account picked in a transaction form. Empty until one is chosen.
struct AccountChoice: Equatable {
    var id = ""
    var name = ""

    var isEmpty: Bool {
        id.isEmpty
    }
}

extension AutoAccount {
    private static let liabilityTypes: Set = ["Loan", "Debt", "Mortgage", "Credit card"]
    private static let assetTypes: Set = ["Asset account", "Default account"]

    var isLiability: Bool {
        type.map(Self.liabilityTypes.contains) ?? false
    }

    /// One of the user's own accounts, rather than an expense, revenue or special account
    /// such as "Cash account".
    var isOwnAccount: Bool {
        guard let type else { return true }
        return Self.assetTypes.contains(type) || Self.liabilityTypes.contains(type)
    }

    var choice: AccountChoice? {
        id.map { AccountChoice(id: $0, name: name ?? "") }
    }

    /// The account's own currency, which a transaction on it is recorded in. Servers without
    /// the `account_currency_*` fields only send `currency_*`.
    nonisolated var amountCurrency: AmountCurrency {
        AmountCurrency(
            symbol: accountCurrencySymbol ?? currencySymbol,
            decimalPlaces: accountCurrencyDecimalPlaces ?? currencyDecimalPlaces
        )
    }
}

extension [AutoAccount] {
    var ownAccounts: AutoAccounts {
        filter(\.isOwnAccount)
    }

    /// Where a transfer from `sourceID` can go: another of the user's accounts of the same
    /// kind. Firefly records money between an asset account and a liability as a withdrawal
    /// or deposit instead.
    func transferDestinations(from sourceID: String) -> AutoAccounts {
        guard let source = first(where: { $0.id == sourceID }) else {
            return ownAccounts.filter { $0.id != sourceID }
        }
        return ownAccounts.filter { $0.id != sourceID && $0.isLiability == source.isLiability }
    }
}

/// Remembers which accounts each kind of transaction was last saved with, so the Add sheet
/// can start with them.
enum LastUsedAccounts {
    static func sourceID(for type: TransactionType) -> String? {
        saved["\(type.apiType).source"]
    }

    static func destinationID(for type: TransactionType) -> String? {
        saved["\(type.apiType).destination"]
    }

    static func remember(sourceID: String?, destinationID: String?, for type: TransactionType) {
        var accounts = saved
        accounts["\(type.apiType).source"] = sourceID
        accounts["\(type.apiType).destination"] = destinationID
        UserDefaults.standard.set(accounts, forKey: UserDefaultKeys.lastUsedAccounts)
    }

    /// Call when the server or user changes, since the same ID is then a different account.
    static func forget() {
        UserDefaults.standard.removeObject(forKey: UserDefaultKeys.lastUsedAccounts)
    }

    private static var saved: [String: String] {
        UserDefaults.standard.dictionary(forKey: UserDefaultKeys.lastUsedAccounts) as? [String: String] ?? [:]
    }
}

// MARK: - Validation

/// What still has to be filled in or fixed before Firefly would accept the transaction, or
/// `nil` when it's ready to save.
func transactionFormProblem(
    type: TransactionType?, amount: String, decimalPlaces: Int?, description: String,
    sourceID: String, destinationID: String
) -> String? {
    guard let value = Decimal(string: amount, locale: Locale(identifier: "en_US_POSIX")), value > 0 else {
        return String(localized: "Enter an amount.")
    }
    if let decimalPlaces, amountDecimalPlaces(amount) > decimalPlaces {
        return decimalPlaces == 0
            ? String(localized: "This account's currency doesn't use decimals.")
            : String(localized: "The amount has too many decimals for this account's currency.")
    }
    if type == .withdrawal || type == .transfer, sourceID.isEmpty {
        return String(localized: "Choose a source account.")
    }
    if type == .income || type == .transfer, destinationID.isEmpty {
        return String(localized: "Choose a destination account.")
    }
    if type == .transfer, sourceID == destinationID {
        return String(localized: "Choose two different accounts.")
    }
    if description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        return String(localized: "Enter a description.")
    }
    return nil
}

// MARK: - Amount

/// The currency an amount is being entered in.
nonisolated struct AmountCurrency: Equatable {
    var symbol: String?
    var decimalPlaces: Int?

    static var primary: AmountCurrency {
        let primary = PrimaryCurrency.saved
        return AmountCurrency(symbol: primary?.symbol, decimalPlaces: primary?.decimalPlaces)
    }
}

/// An amount with its currency symbol. Shows the region's separators while `amount` stays a
/// plain "1234.5" string, and takes no more decimals than the currency has.
struct AmountField: View {
    @Binding var amount: String
    let currency: AmountCurrency
    /// Signs and tints the amount like the transaction rows do.
    var type: TransactionType?
    /// Lets the form raise the keyboard; without it the field keeps its own focus.
    private let focus: FocusState<Bool>.Binding?

    @State private var text: String
    @FocusState private var isFocused: Bool

    init(
        amount: Binding<String>, currency: AmountCurrency, type: TransactionType? = nil,
        focus: FocusState<Bool>.Binding? = nil
    ) {
        _amount = amount
        self.currency = currency
        self.type = type
        self.focus = focus
        _text = State(initialValue: formatAmountForDisplay(amount.wrappedValue))
    }

    private var sign: String {
        switch type {
        case .withdrawal: "−"
        case .income: "+"
        case nil, .transfer: ""
        }
    }

    /// Some regions write the symbol after the number ("12 €").
    private static var symbolComesFirst: Bool {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        return formatter.positiveFormat.hasPrefix("¤")
    }

    private var accessibilityLabel: String {
        currency.symbol.map { String(localized: "Amount in \($0)") } ?? String(localized: "Amount")
    }

    var body: some View {
        let symbol = currency.symbol ?? ""
        let symbolComesFirst = Self.symbolComesFirst

        HStack(spacing: 2) {
            Text(symbolComesFirst ? sign + symbol : sign)
                .accessibilityHidden(true)
            // Sizes the field to its text, so the symbol stays next to the number
            Text(text.isEmpty ? "0" : text)
                .lineLimit(1)
                .padding(.trailing, 4)
                .hidden()
                .overlay {
                    TextField("0", text: $text)
                        .keyboardType(currency.decimalPlaces == 0 ? .numberPad : .decimalPad)
                        .focused(focus ?? $isFocused)
                        .accessibilityLabel(accessibilityLabel)
                }
            if !symbolComesFirst {
                Text(symbol)
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(type == .income ? Color.green : Color.primary)
        .contentShape(.rect)
        .onTapGesture { (focus ?? $isFocused).wrappedValue = true }
        .onChange(of: text) { _, newValue in
            let raw = limitAmountDecimals(parseAmountInput(newValue), to: currency.decimalPlaces)
            amount = raw
            let formatted = formatAmountForDisplay(raw)
            if formatted != newValue {
                text = formatted
            }
        }
    }
}

// MARK: - Category

/// Category menu with a "New Category…" item. Firefly creates a category it doesn't know
/// yet when the transaction is saved, so a new one only needs a name.
struct CategoryPicker: View {
    @Binding var selection: String
    let categories: [String]

    private enum Choice: Hashable {
        case uncategorized
        case named(String)
        case new
    }

    @State private var asksForName = false
    @State private var newName = ""

    /// Includes the current category even when it's new or the list hasn't loaded.
    private var options: [String] {
        let known = categories.filter { $0 != "Uncategorized" }
        guard !selection.isEmpty, !known.contains(selection) else { return known }
        return [selection] + known
    }

    private var choice: Binding<Choice> {
        Binding(
            get: { selection.isEmpty ? .uncategorized : .named(selection) },
            set: { newValue in
                switch newValue {
                case .uncategorized:
                    selection = ""
                case .named(let name):
                    selection = name
                case .new:
                    newName = ""
                    asksForName = true
                }
            }
        )
    }

    var body: some View {
        Picker("Category", selection: choice) {
            Label("New Category…", systemImage: "plus").tag(Choice.new)
            Divider()
            Text("Uncategorized").tag(Choice.uncategorized)
            ForEach(options, id: \.self) { name in
                Text(name).tag(Choice.named(name))
            }
        }
        .alert("New Category", isPresented: $asksForName) {
            TextField("Name", text: $newName)
            Button("Add") {
                let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty {
                    selection = name
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }
}

struct BudgetPicker: View {
    @Binding var selection: String?
    let budgets: AutoBudget
    /// The name of the budget the transaction already has, shown until the list has loaded.
    var currentName: String?

    var body: some View {
        Picker("Budget", selection: $selection) {
            Text("No Budget").tag(nil as String?)
            if let selection, !budgets.contains(where: { $0.id == selection }) {
                Text(currentName ?? String(localized: "Unnamed Budget")).tag(selection as String?)
            }
            ForEach(budgets, id: \.id) { budget in
                Text(budget.name ?? String(localized: "Unnamed Budget"))
                    .tag(budget.id as String?)
            }
        }
    }
}

// MARK: - Sheet behaviour

/// Cancel and Save in the toolbar, a prompt before throwing away changes, and an alert with
/// the server's reason when saving fails.
private struct TransactionFormSheet: ViewModifier {
    let canSave: Bool
    let isSaving: Bool
    let hasChanges: Bool
    @Binding var saveError: String?
    let onSave: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var confirmsDiscard = false

    func body(content: Content) -> some View {
        content
            .disabled(isSaving)
            .scrollDismissesKeyboard(.interactively)
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(hasChanges || isSaving)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if hasChanges {
                            confirmsDiscard = true
                        } else {
                            dismiss()
                        }
                    }
                    .disabled(isSaving)
                    .confirmationDialog("Discard your changes?", isPresented: $confirmsDiscard) {
                        Button("Discard Changes", role: .destructive) { dismiss() }
                        Button("Keep Editing", role: .cancel) {}
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                            .accessibilityLabel("Saving")
                    } else {
                        Button("Save", action: onSave)
                            .disabled(!canSave)
                    }
                }
            }
            .alert("Couldn't Save", item: $saveError) { _ in
                Button("OK", role: .cancel) {}
            } message: { message in
                Text(message)
            }
    }
}

extension View {
    func transactionFormSheet(
        canSave: Bool, isSaving: Bool, hasChanges: Bool, saveError: Binding<String?>,
        onSave: @escaping () -> Void
    ) -> some View {
        modifier(
            TransactionFormSheet(
                canSave: canSave, isSaving: isSaving, hasChanges: hasChanges,
                saveError: saveError, onSave: onSave
            )
        )
    }
}
