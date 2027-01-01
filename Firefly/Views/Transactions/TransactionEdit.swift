import SwiftUI
import UIKit

struct TransactionEdit: View {
    @Environment(\.dismiss) private var dismiss
    private let transactionData: TransactionsDatum
    @State private var postTransactionData: PostTransaction
    /// The form as it opened, to tell whether anything has been changed.
    @State private var originalPostData: PostTransaction

    // Autocomplete
    @State private var categories: [String] = []
    @State private var accounts = AutoAccounts()
    @State private var budgets = AutoBudget()

    @State private var isSaving = false
    @State private var saveError: String?

    @AppStorage(UserDefaultKeys.writeLocationToNotes) private var writeLocationToNotes = false

    /// Each split's location as it arrived (native coordinates, else the notes marker), keyed by
    /// split index. Shown in the editor, and written back as a notes marker on save when
    /// `writeLocationToNotes` is on. Splits can't be added or removed here, so the indices stay
    /// aligned with `postTransactionData.transactions`.
    @State private var locations: [TransactionLocation?]

    /// Split indices whose location the user has asked to delete.
    @State private var removedLocations: Set<Int> = []

    init(transactionData: TransactionsDatum) {
        self.transactionData = transactionData
        _locations = State(
            initialValue: (transactionData.attributes?.transactions ?? []).map {
                TransactionLocation.resolve(for: $0)
            }
        )
        let postData = PostTransaction(
            errorIfDuplicateHash: true, applyRules: true, fireWebhooks: true,
            groupTitle: transactionData.attributes?.groupTitle,
            transactions: transactionData.attributes?.transactions?.map(Self.element(for:))
        )
        _postTransactionData = State(initialValue: postData)
        _originalPostData = State(initialValue: postData)
    }

    private static func element(for transaction: TransactionsTransaction) -> PostTransactionElement {
        var element = PostTransactionElement(
            transactionJournalID: transaction.transactionJournalID,
            type: transaction.type?.lowercased(),
            date: transaction.date,
            amount: formatAmountForTextField(
                transaction.amount ?? "0",
                decimalPlace: transaction.currencyDecimalPlaces ?? 2
            ),
            description: transaction.description,
            // Left out rather than sent as null when there isn't one
            budgetID: transaction.budgetID.map(Optional.some),
            categoryID: transaction.categoryID,
            categoryName: transaction.categoryName,
            sourceID: transaction.sourceID,
            sourceName: transaction.sourceName,
            destinationID: transaction.destinationID,
            destinationName: transaction.destinationName,
            // Hide our own marker from the notes editor; it's restored on save if
            // `writeLocationToNotes` is on.
            notes: TransactionLocation.strip(from: transaction.notes)
        )

        // Echo back the native location with the server's own zoom. Failing that, send
        // the notes marker's location as native fields so an edit upgrades the
        // transaction — PUT stores these on Firefly 6.7.0+ and is ignored before that.
        if let native = TransactionLocation.fromNativeFields(transaction) {
            native.apply(to: &element, zoomLevel: transaction.zoomLevel)
        } else {
            TransactionLocation.parse(from: transaction.notes)?.apply(to: &element)
        }

        return element
    }

    private var splits: [PostTransactionElement] {
        postTransactionData.transactions ?? []
    }

    private var originals: [TransactionsTransaction] {
        transactionData.attributes?.transactions ?? []
    }

    private var hasChanges: Bool {
        postTransactionData != originalPostData || !removedLocations.isEmpty
    }

    private func problem(at index: Int) -> String? {
        let split = splits[index]
        return transactionFormProblem(
            type: TransactionType(apiType: split.type), amount: split.amount ?? "",
            decimalPlaces: currency(at: index).decimalPlaces, description: split.description ?? "",
            sourceID: split.sourceID ?? "", destinationID: split.destinationID ?? ""
        )
    }

    /// The transaction's own currency, or the newly picked account's once that's been changed.
    private func currency(at index: Int) -> AmountCurrency {
        let split = splits[index]
        let original = index < originals.count ? originals[index] : nil
        let isIncome = split.type == TransactionType.income.apiType
        let accountID = isIncome ? split.destinationID : split.sourceID

        if accountID != (isIncome ? original?.destinationID : original?.sourceID),
           let account = accounts.first(where: { $0.id == accountID }) {
            return account.amountCurrency
        }
        return AmountCurrency(
            symbol: original?.currencySymbol, decimalPlaces: original?.currencyDecimalPlaces
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                if isSplitTransaction(transactionData) {
                    Section("Group Title") {
                        TextField(
                            "Group Title",
                            text: Binding(
                                get: { postTransactionData.groupTitle ?? "" },
                                set: { postTransactionData.groupTitle = $0 }
                            )
                        )
                    }
                }
                ForEach(splits.indices, id: \.self) { index in
                    splitSection(at: index)
                }
            }
            .navigationTitle("Edit Transaction")
            .transactionFormSheet(
                canSave: transactionData.id != nil && !splits.isEmpty
                    && splits.indices.allSatisfy { problem(at: $0) == nil },
                isSaving: isSaving, hasChanges: hasChanges, saveError: $saveError
            ) {
                Task { await save() }
            }
        }
        .task {
            await loadAutocomplete()
        }
    }

    // MARK: - Split

    private func splitSection(at index: Int) -> some View {
        let split = splits[index]
        let type = TransactionType(apiType: split.type)

        return Section {
            DescriptionInput(bindingText: text(\.description, at: index), showsLabel: true)

            LabeledContent("Amount") {
                AmountField(
                    amount: text(\.amount, at: index), currency: currency(at: index), type: type
                )
            }

            DatePicker(
                "Date",
                selection: Binding(
                    get: { formatDateFromJSON(splits[index].date ?? "") },
                    set: {
                        postTransactionData.transactions?[index].date =
                            CachedFormatters.jsonDateTime.string(from: $0)
                    }
                )
            )
            .datePickerStyle(.compact)

            if type == .withdrawal || type == .transfer {
                AccountSelectorRow(
                    title: "Source Account", accounts: accounts.ownAccounts,
                    selectedID: sourceSelection(at: index), currentName: split.sourceName ?? ""
                )
            }
            if type == .income || type == .transfer {
                AccountSelectorRow(
                    title: "Destination Account",
                    accounts: type == .transfer
                        ? accounts.transferDestinations(from: split.sourceID ?? "")
                        : accounts.ownAccounts,
                    selectedID: destinationSelection(at: index), currentName: split.destinationName ?? ""
                )
            }

            CategoryPicker(selection: categorySelection(at: index), categories: categories)

            // Firefly only budgets withdrawals
            if type == .withdrawal {
                BudgetPicker(
                    selection: Binding(
                        get: { splits[index].budgetID ?? nil },
                        // An explicit null is what removes the budget
                        set: { postTransactionData.transactions?[index].budgetID = .some($0) }
                    ),
                    budgets: budgets,
                    currentName: index < originals.count ? originals[index].budgetName : nil
                )
            }

            TextField("Notes", text: text(\.notes, at: index), axis: .vertical)
                .lineLimit(5)

            if index < locations.count, let location = locations[index] {
                locationRow(location, index: index)
            }
        } header: {
            if isSplitTransaction(postTransactionData) {
                Text("Split #\(index + 1)")
            }
        } footer: {
            if let problem = problem(at: index) {
                Text(problem)
            }
        }
    }

    private func text(
        _ field: WritableKeyPath<PostTransactionElement, String?>, at index: Int
    ) -> Binding<String> {
        Binding(
            get: { splits[index][keyPath: field] ?? "" },
            set: { postTransactionData.transactions?[index][keyPath: field] = $0 }
        )
    }

    private func sourceSelection(at index: Int) -> Binding<String> {
        Binding(
            get: { splits[index].sourceID ?? "" },
            set: { id in
                postTransactionData.transactions?[index].sourceID = id
                postTransactionData.transactions?[index].sourceName = accountName(id)

                // The old destination may be this same account, or a kind it can't transfer to
                let destinationID = splits[index].destinationID
                if splits[index].type == TransactionType.transfer.apiType,
                   !accounts.transferDestinations(from: id).contains(where: { $0.id == destinationID }) {
                    postTransactionData.transactions?[index].destinationID = nil
                    postTransactionData.transactions?[index].destinationName = nil
                }
            }
        )
    }

    private func destinationSelection(at index: Int) -> Binding<String> {
        Binding(
            get: { splits[index].destinationID ?? "" },
            set: { id in
                postTransactionData.transactions?[index].destinationID = id
                postTransactionData.transactions?[index].destinationName = accountName(id)
            }
        )
    }

    private func categorySelection(at index: Int) -> Binding<String> {
        Binding(
            get: { splits[index].categoryName ?? "" },
            set: { newValue in
                postTransactionData.transactions?[index].categoryName = newValue
                // Firefly gives `category_id` priority over `category_name`, so drop the stale
                // ID loaded from the original transaction or the change is ignored.
                postTransactionData.transactions?[index].categoryID = nil
            }
        )
    }

    private func accountName(_ id: String) -> String {
        accounts.first { $0.id == id }?.name ?? ""
    }

    // MARK: - Location

    private func locationRow(_ location: TransactionLocation, index: Int) -> some View {
        let isRemoved = removedLocations.contains(index)

        return HStack {
            Label {
                Text(location.name ?? Self.coordinateText(location))
                    .strikethrough(isRemoved)
                    .lineLimit(1)
            } icon: {
                Image(systemName: isRemoved ? "location.slash" : "location.fill")
            }
            .foregroundStyle(isRemoved ? .secondary : .primary)

            Spacer()

            if isRemoved {
                Button("Undo") { removedLocations.remove(index) }
            } else {
                Button("Remove", role: .destructive) { removedLocations.insert(index) }
            }
        }
        .buttonStyle(.borderless)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(isRemoved ? "Location will be removed" : "Location")
    }

    private static func coordinateText(_ location: TransactionLocation) -> String {
        String(format: "%.5f, %.5f", location.latitude, location.longitude)
    }

    /// Applies location removals and, if enabled, the notes marker to each split before saving.
    ///
    /// `appended(to:)` strips any existing marker first, so this can't stack duplicates even if the
    /// user pasted one in by hand.
    private func payloadWithLocations() -> PostTransaction {
        var payload = postTransactionData

        guard var splits = payload.transactions else { return payload }

        for index in splits.indices {
            let original = index < originals.count ? originals[index] : nil
            let location = index < locations.count ? locations[index] : nil
            var notes = splits[index].notes

            if removedLocations.contains(index) {
                TransactionLocation.clear(on: &splits[index])
            } else if writeLocationToNotes, let location {
                notes = location.appended(to: notes ?? "")
            }

            // The editor shows notes with the marker stripped, and a marker-only note arrives as
            // nil — which the encoder would omit, leaving the server's marker in place. Send it
            // explicitly whenever the original had a marker so dropping it actually sticks.
            if notes == nil, TransactionLocation.parse(from: original?.notes) != nil {
                notes = ""
            }

            splits[index].notes = notes
        }

        payload.transactions = splits
        return payload
    }

    // MARK: - Loading and saving

    /// Loads each list on its own, so one failing doesn't leave the others empty.
    private func loadAutocomplete() async {
        async let loadedAccounts = fetchAccountsAutocomplete()
        async let loadedCategories = fetchCategoriesAutocomplete()
        async let loadedBudgets = fetchBudgetsAutocomplete()

        do {
            accounts = try await loadedAccounts
        } catch {
            AppLog.networkError("Failed to load accounts", error)
        }
        do {
            categories = try await loadedCategories.compactMap(\.name)
        } catch {
            AppLog.networkError("Failed to load categories", error)
        }
        do {
            budgets = try await loadedBudgets
        } catch {
            AppLog.networkError("Failed to load budgets", error)
        }
    }

    private func save() async {
        guard let id = transactionData.id, !isSaving else { return }
        isSaving = true
        defer { isSaving = false }

        do {
            try await editTransaction(transactionData: payloadWithLocations(), transactionID: id)
        } catch {
            AppLog.networkError("Failed to edit transaction", error)
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            saveError = error.localizedDescription
            return
        }

        UINotificationFeedbackGenerator().notificationOccurred(.success)
        NotificationCenter.default.post(
            name: AppNotifications.transactionUpdated, object: nil,
            userInfo: ["message": String(localized: "Transaction updated")]
        )
        dismiss()
    }
}
