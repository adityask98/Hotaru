import SwiftUI
import UIKit

/// Everything the Add sheet collects.
private struct TransactionDraft {
    var type = TransactionType.withdrawal
    var amount = ""
    var date = Date()
    var description = ""
    var category = ""
    var budgetID: String?
    var source = AccountChoice()
    var destination = AccountChoice()
    var note = ""

    init() {}

    /// A copy of `transaction`, dated now.
    init(cloning transaction: TransactionsTransaction) {
        type = TransactionType(apiType: transaction.type) ?? .withdrawal
        amount = formatAmountForTextField(
            transaction.amount ?? "0",
            decimalPlace: transaction.currencyDecimalPlaces ?? 2
        )
        description = transaction.description ?? ""
        category = transaction.categoryName ?? ""
        budgetID = transaction.budgetID
        source = AccountChoice(id: transaction.sourceID ?? "", name: transaction.sourceName ?? "")
        destination = AccountChoice(
            id: transaction.destinationID ?? "", name: transaction.destinationName ?? ""
        )
        // Strip any location marker: a clone happens somewhere else, at some other time, so
        // inheriting the original's coordinates would be plainly wrong.
        note = TransactionLocation.strip(from: transaction.notes) ?? ""
    }

    /// Whether there's anything worth asking about before it's thrown away. The type and
    /// accounts are left out: they start filled in and take a tap to set again.
    func hasChanges(from original: TransactionDraft) -> Bool {
        amount != original.amount || date != original.date || description != original.description
            || category != original.category || budgetID != original.budgetID || note != original.note
    }
}

struct TransactionCreate: View {
    @Environment(\.dismiss) private var dismiss

    // To populate
    @State private var categories: [String] = []
    @State private var budgets = AutoBudget()
    @State private var accounts = AutoAccounts()

    @State private var draft: TransactionDraft
    @State private var originalDraft: TransactionDraft
    /// The accounts were picked by hand (or cloned), so defaults mustn't replace them.
    @State private var hasPickedAccounts: Bool
    /// A clone's own currency, used until its account has loaded.
    private let clonedCurrency: AmountCurrency?

    // Location (beta) — see docs/LOCATION_IN_NOTES.md
    @AppStorage(UserDefaultKeys.attachLocationToTransactions) private var locationFeatureEnabled = true
    @AppStorage(UserDefaultKeys.writeLocationToNotes) private var writeLocationToNotes = false
    @State private var locationProvider = LocationProvider()
    @State private var attachLocation = true
    @State private var capturedLocation: TransactionLocation?
    @State private var locationStatus: LocationCaptureStatus = .idle

    @FocusState private var isAmountFocused: Bool
    @State private var isSaving = false
    @State private var saveError: String?

    /// Initializer with optional initial transaction data
    init(initialTransaction: TransactionsDatum? = nil) {
        let cloned = initialTransaction?.attributes?.transactions?.first
        let draft = cloned.map(TransactionDraft.init(cloning:)) ?? TransactionDraft()
        _draft = State(initialValue: draft)
        _originalDraft = State(initialValue: draft)
        _hasPickedAccounts = State(initialValue: cloned != nil)
        clonedCurrency = cloned.map {
            AmountCurrency(symbol: $0.currencySymbol, decimalPlaces: $0.currencyDecimalPlaces)
        }
    }

    /// The account the amount is recorded against: where the money leaves, or for income,
    /// where it arrives.
    private var mainAccount: AccountChoice {
        draft.type == .income ? draft.destination : draft.source
    }

    private var currency: AmountCurrency {
        accounts.first { $0.id == mainAccount.id }?.amountCurrency ?? clonedCurrency ?? .primary
    }

    private var problem: String? {
        transactionFormProblem(
            type: draft.type, amount: draft.amount, decimalPlaces: currency.decimalPlaces,
            description: draft.description, sourceID: draft.source.id,
            destinationID: draft.destination.id
        )
    }

    private var hasChanges: Bool {
        draft.hasChanges(from: originalDraft)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack {
                        Picker("Type", selection: typeSelection.animation()) {
                            ForEach(TransactionType.allCases) { type in
                                Text(type.displayName)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()

                        AmountField(
                            amount: $draft.amount, currency: currency, type: draft.type,
                            focus: $isAmountFocused
                        )
                        .font(.largeTitle)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 20)

                        DatePicker("Date", selection: $draft.date)
                            .labelsHidden()
                            .frame(maxWidth: .infinity)
                    }
                } footer: {
                    // Says why Save is dimmed, but not before anything has been entered
                    if hasChanges, let problem {
                        Text(problem)
                    }
                }

                Section("Details") {
                    DescriptionInput(bindingText: $draft.description) { suggestion in
                        Task { await fillIn(from: suggestion) }
                    }
                    CategoryPicker(selection: $draft.category, categories: categories)
                    // Firefly only budgets withdrawals
                    if draft.type == .withdrawal {
                        BudgetPicker(selection: $draft.budgetID, budgets: budgets)
                    }
                }

                Section("Accounts") {
                    if draft.type != .income {
                        AccountSelectorRow(
                            title: "Source Account", accounts: accounts.ownAccounts,
                            selectedID: sourceSelection, currentName: draft.source.name
                        )
                    }
                    if draft.type != .withdrawal {
                        AccountSelectorRow(
                            title: "Destination Account",
                            accounts: draft.type == .transfer
                                ? accounts.transferDestinations(from: draft.source.id)
                                : accounts.ownAccounts,
                            selectedID: destinationSelection, currentName: draft.destination.name
                        )
                    }
                }

                Section("Notes") {
                    TextField("Notes", text: $draft.note, axis: .vertical)
                        .lineLimit(5)
                }

                if locationFeatureEnabled {
                    Section {
                        locationRow
                    } header: {
                        Text("Location")
                    } footer: {
                        Text("Attaching a location is a beta feature.")
                    }
                }
            }
            .navigationTitle("Add Transaction")
            .transactionFormSheet(
                canSave: problem == nil, isSaving: isSaving, hasChanges: hasChanges,
                saveError: $saveError
            ) {
                Task { await save() }
            }
        }
        .task {
            await loadAutocomplete()
        }
        .task {
            // Wait for the sheet's presentation to settle before raising the keyboard. Done here
            // because the amount's own row reappears, and would refocus, whenever it's scrolled back.
            try? await Task.sleep(for: .seconds(0.3))
            isAmountFocused = true
        }
        .task {
            // Start early so a fix is usually ready by the time the form is filled in. Capture never
            // gates submission — if nothing has arrived, the transaction posts without a location.
            await captureLocationIfNeeded()
        }
        .onChange(of: attachLocation) { _, isOn in
            if isOn {
                Task { await captureLocationIfNeeded() }
            } else {
                capturedLocation = nil
                locationStatus = .idle
            }
        }
    }

    // MARK: - Accounts

    private var typeSelection: Binding<TransactionType> {
        Binding(get: { draft.type }, set: { changeType(to: $0) })
    }

    private var sourceSelection: Binding<String> {
        Binding(
            get: { draft.source.id },
            set: { id in
                hasPickedAccounts = true
                draft.source = account(id: id) ?? AccountChoice()
                // The old destination may be this same account, or a kind it can't transfer to
                if draft.type == .transfer {
                    draft.destination = transferDestination(id: draft.destination.id)
                }
            }
        )
    }

    private var destinationSelection: Binding<String> {
        Binding(
            get: { draft.destination.id },
            set: { id in
                hasPickedAccounts = true
                draft.destination = account(id: id) ?? AccountChoice()
            }
        )
    }

    /// One of the user's own accounts, if it still exists.
    private func account(id: String?) -> AccountChoice? {
        accounts.ownAccounts.first { $0.id == id }?.choice
    }

    /// The account if the current source can transfer to it, else empty.
    private func transferDestination(id: String?) -> AccountChoice {
        accounts.transferDestinations(from: draft.source.id).first { $0.id == id }?.choice ?? AccountChoice()
    }

    /// Switches type, carrying the user's own account over. Until one has been picked by
    /// hand, the account last used for the new type is preferred. The other side is always
    /// cleared: an account left there would be sent as where the money came from or went.
    private func changeType(to newType: TransactionType) {
        let oldType = draft.type
        guard newType != oldType else { return }

        let usesDestination = oldType == .income || (oldType == .transfer && newType == .income)
        let current = usesDestination ? draft.destination : draft.source
        draft.type = newType

        switch newType {
        case .withdrawal:
            draft.source = preferred(LastUsedAccounts.sourceID(for: newType), over: current)
            draft.destination = AccountChoice()
        case .income:
            draft.destination = preferred(LastUsedAccounts.destinationID(for: newType), over: current)
            draft.source = AccountChoice()
        case .transfer where oldType == .income && hasPickedAccounts:
            let source = account(id: LastUsedAccounts.sourceID(for: newType))
            draft.source = source == current ? AccountChoice() : source ?? AccountChoice()
            draft.destination = current
        case .transfer:
            draft.source = preferred(LastUsedAccounts.sourceID(for: newType), over: current)
            draft.destination = transferDestination(id: LastUsedAccounts.destinationID(for: newType))
        }
    }

    private func preferred(_ lastUsedID: String?, over current: AccountChoice) -> AccountChoice {
        hasPickedAccounts ? current : account(id: lastUsedID) ?? current
    }

    /// Starts a new transaction with the accounts used last time, or the only one there is.
    private func applyDefaultAccounts() {
        guard !hasPickedAccounts else { return }
        let own = accounts.ownAccounts
        let only = own.count == 1 ? own.first?.choice : nil

        if draft.type != .income {
            draft.source = account(id: LastUsedAccounts.sourceID(for: draft.type)) ?? only ?? AccountChoice()
        }
        switch draft.type {
        case .withdrawal:
            break
        case .income:
            draft.destination = account(id: LastUsedAccounts.destinationID(for: .income))
                ?? only ?? AccountChoice()
        case .transfer:
            draft.destination = transferDestination(id: LastUsedAccounts.destinationID(for: .transfer))
        }
    }

    /// Fills in what's still blank from the transaction a description suggestion came from.
    private func fillIn(from suggestion: AutoTransactionElement) async {
        guard let groupID = suggestion.transactionGroupId else { return }
        let splits: [TransactionsTransaction]
        do {
            splits = try await fetchTransactionGroup(id: groupID).data?.attributes?.transactions ?? []
        } catch {
            // Only a convenience; the description itself is already filled in
            AppLog.networkError("Failed to load suggested transaction", error)
            return
        }

        // Skip it if the form has moved on while this was loading
        guard draft.description == suggestion.description,
              let match = splits.first(where: { $0.transactionJournalID == suggestion.id }) ?? splits.first,
              TransactionType(apiType: match.type) == draft.type else { return }

        withAnimation {
            if draft.category.isEmpty {
                draft.category = match.categoryName ?? ""
            }
            if draft.type == .withdrawal, draft.budgetID == nil {
                draft.budgetID = match.budgetID
            }
            guard !hasPickedAccounts else { return }
            if draft.type != .income, let source = account(id: match.sourceID) {
                draft.source = source
            }
            switch draft.type {
            case .withdrawal:
                break
            case .income:
                draft.destination = account(id: match.destinationID) ?? draft.destination
            case .transfer:
                draft.destination = transferDestination(id: match.destinationID)
            }
        }
    }

    // MARK: - Location (beta)

    @ViewBuilder
    private var locationRow: some View {
        Toggle("Attach Location", isOn: $attachLocation)
            .disabled(locationProvider.isDenied)

        switch locationStatus {
        case .idle:
            EmptyView()

        case .locating:
            Label("Finding your location…", systemImage: "location")
                .font(.caption)
                .foregroundStyle(.secondary)

        case .captured:
            Label(capturedLocation?.name ?? "Location recorded", systemImage: "location.fill")
                .font(.caption)
                .foregroundStyle(.secondary)

        case .denied:
            VStack(alignment: .leading, spacing: 6) {
                Text("Hotaru doesn't have permission to use your location.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Open Settings") {
                    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                    UIApplication.shared.open(url)
                }
                .font(.caption)
            }

        case .unavailable:
            Label("Couldn't get an accurate location", systemImage: "location.slash")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func captureLocationIfNeeded() async {
        guard locationFeatureEnabled, attachLocation, capturedLocation == nil else { return }

        locationStatus = .locating

        switch await locationProvider.capture() {
        case .success(let location):
            capturedLocation = location
            locationStatus = .captured

        case .denied:
            // Only offer the Settings shortcut if permission was actually refused — an
            // authorization request that resolved to something else shouldn't send the user there.
            locationStatus = locationProvider.isDenied ? .denied : .unavailable

        case .unavailable:
            locationStatus = .unavailable
        }
    }

    /// The location to send, honouring both the master setting and the per-transaction toggle.
    private var locationToAttach: TransactionLocation? {
        guard locationFeatureEnabled, attachLocation else { return nil }
        return capturedLocation
    }

    // MARK: - Loading and saving

    private func save() async {
        guard problem == nil, !isSaving else { return }
        isSaving = true
        defer { isSaving = false }

        let location = locationToAttach
        do {
            try await postTransaction(
                description: draft.description, amount: draft.amount, date: draft.date,
                category: draft.category, type: draft.type.rawValue,
                sourceAccount: (id: draft.source.id, name: draft.source.name),
                destinationAccount: (id: draft.destination.id, name: draft.destination.name),
                notes: writeLocationToNotes
                    ? location?.appended(to: draft.note) ?? draft.note
                    : draft.note,
                budgetID: draft.type == .withdrawal ? draft.budgetID : nil,
                location: location
            )
        } catch {
            AppLog.networkError("Failed to submit transaction", error)
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            saveError = error.localizedDescription
            return
        }

        LastUsedAccounts.remember(
            sourceID: draft.type == .income ? nil : draft.source.id,
            destinationID: draft.type == .withdrawal ? nil : draft.destination.id,
            for: draft.type
        )
        // Played directly because `sensoryFeedback` wouldn't outlive the closing sheet
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        NotificationCenter.default.post(
            name: AppNotifications.transactionCreated, object: nil,
            userInfo: ["message": String(localized: "Transaction added")]
        )
        dismiss()
    }

    /// Loads each list on its own, so one failing doesn't leave the others empty.
    private func loadAutocomplete() async {
        async let loadedAccounts = fetchAccountsAutocomplete()
        async let loadedCategories = fetchCategoriesAutocomplete()
        async let loadedBudgets = fetchBudgetsAutocomplete()

        do {
            accounts = try await loadedAccounts
            applyDefaultAccounts()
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
}

struct DescriptionInput: View {
    var bindingText: Binding<String>
    /// Shows "Description" above the field, for forms that open with it already filled in.
    var showsLabel = false
    /// Called when a suggestion is tapped, after its text has been filled in.
    var onSuggestion: ((AutoTransactionElement) -> Void)?
    @FocusState private var focused: Bool
    @State private var showSuggestions = false
    @State private var viewModel = DescriptionInputViewModel()

    init(
        bindingText: Binding<String>, showsLabel: Bool = false,
        onSuggestion: ((AutoTransactionElement) -> Void)? = nil
    ) {
        self.bindingText = bindingText
        self.showsLabel = showsLabel
        self.onSuggestion = onSuggestion
    }

    private var filteredAutocomplete: [AutoTransactionElement] {
        if bindingText.wrappedValue.isEmpty {
            return viewModel.transactionsAutocomplete
        } else {
            return viewModel.transactionsAutocomplete.filter {
                ($0.description ?? "").localizedCaseInsensitiveContains(bindingText.wrappedValue)
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading) {
            if showsLabel {
                Text("Description")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            HStack {
                TextField("Description", text: bindingText)
                    .focused($focused)
                if !bindingText.wrappedValue.isEmpty && focused {
                    Button("Clear", systemImage: "xmark.circle.fill") {
                        bindingText.wrappedValue = ""
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .tint(.gray)
                }
            }

            if showSuggestions {
                VStack(alignment: .leading) {
                    Text("Suggestions").font(.caption).fontWeight(.light)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(filteredAutocomplete, id: \.id) { suggestion in
                                Button {
                                    bindingText.wrappedValue = suggestion.description ?? ""
                                    focused = false
                                    onSuggestion?(suggestion)
                                } label: {
                                    SuggestionChip(label: suggestion.description ?? "Unknown")
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .onAppear {
            // Initialize viewModel.text with the external binding value
            viewModel.text = bindingText.wrappedValue
        }

        .onChange(of: viewModel.text) { _, newValue in
            // Keep the external binding in sync with the ViewModel
            if bindingText.wrappedValue != newValue {
                bindingText.wrappedValue = newValue
            }
        }
        .onChange(of: bindingText.wrappedValue) { _, newValue in
            // Keep the ViewModel in sync with the external binding
            if viewModel.text != newValue {
                viewModel.text = newValue
            }
        }
        .onChange(of: viewModel.debouncedText) { _, _ in
            viewModel.fetch()
        }
        .onChange(of: focused) { _, newValue in
            withAnimation(.default) {
                showSuggestions = newValue
            }
        }
    }
}

struct SuggestionChip: View {
    let label: String
    var backgroundColor = Color.gray.opacity(0.2)
    var textColor: Color = .primary
    var borderColor: Color = .gray.opacity(0.5)
    var cornerRadius: CGFloat = 16
    var body: some View {
        Text(label)
            .font(.subheadline)
            .foregroundStyle(textColor)
            .padding(.vertical, 6)
            .padding(.horizontal, 14)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(backgroundColor)
            )
            .shadow(color: .black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

/// Row showing the selected account; tapping opens a searchable list with balance and account type.
struct AccountSelectorRow: View {
    let title: LocalizedStringKey
    let accounts: AutoAccounts
    @Binding var selectedID: String
    /// Shown while the selected account isn't in `accounts`, such as before they've loaded.
    var currentName = ""

    @State private var showingList = false
    /// Applied in `onDismiss` so the parent's state change doesn't race the sheet closing.
    @State private var pendingID: String?

    private var selectedName: String {
        if let selected = accounts.first(where: { $0.id == selectedID }),
           let name = selected.nameWithBalance ?? selected.name {
            return name
        }
        return currentName.isEmpty ? String(localized: "Select") : currentName
    }

    var body: some View {
        Button {
            showingList = true
        } label: {
            HStack {
                Text(title).foregroundStyle(Color.primary)
                Spacer()
                Text(selectedName)
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption)
                    .foregroundStyle(Color(uiColor: .tertiaryLabel))
            }
        }
        .sheet(isPresented: $showingList, onDismiss: {
            if let id = pendingID {
                selectedID = id
                pendingID = nil
            }
        }) {
            AccountSelectorList(title: title, accounts: accounts, selectedID: selectedID) { id in
                pendingID = id
            }
            .presentationDetents([.medium, .large])
        }
    }
}

private struct AccountSelectorList: View {
    let title: LocalizedStringKey
    let accounts: AutoAccounts
    let selectedID: String
    let onSelect: (String) -> Void

    @State private var query = ""
    @Environment(\.dismiss) private var dismiss

    private var filtered: AutoAccounts {
        let valid = accounts.filter { $0.id != nil }
        guard !query.isEmpty else { return valid }
        return valid.filter {
            ($0.name ?? "").localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        NavigationStack {
            List(filtered, id: \.id) { account in
                let isSelected = account.id == selectedID
                Button {
                    if let id = account.id {
                        onSelect(id)
                        dismiss()
                    }
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(account.nameWithBalance ?? account.name ?? "Unnamed Account")
                                .foregroundStyle(Color.primary)
                            if let type = account.type {
                                Text(type)
                                    .font(.subheadline)
                                    .foregroundStyle(Color.secondary)
                            }
                        }
                        Spacer()
                        if isSelected {
                            Image(systemName: "checkmark")
                                .fontWeight(.semibold)
                                .foregroundStyle(Color.accentColor)
                                .accessibilityHidden(true)
                        }
                    }
                }
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search accounts")
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}
