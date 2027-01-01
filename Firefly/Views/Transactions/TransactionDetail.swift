import AlertToast
import SafariServices
import SwiftUI

// MARK: - Notifications

// Posts transaction-related notifications that other views can listen for
// Notifications defined in: Firefly/Helpers/NotificationConstants.swift
// Example: AppNotifications.transactionDeleted

struct TransactionDetail: View {
    let transactionID: String
    @State private var viewModel: TransactionDetailViewModel

    init(transactionID: String) {
        self.transactionID = transactionID
        _viewModel = State(initialValue: TransactionDetailViewModel(transactionId: transactionID))
    }

    /// Toasts and controllers
    @Environment(\.dismiss) private var dismiss
    @Environment(PendingDeleteManager.self) private var pendingDeleteManager

    @State private var editSheetShown = false
    @State private var cloneSheetShown = false
    @State private var cloneLoading = false
    @State private var toastParams = AlertToast(
        displayMode: .hud, type: .error(Color.red)
    )
    @State private var showToast = false
    /// The large in-page title has scrolled under the bar, so the bar shows it instead.
    @State private var showsBarTitle = false

    /// The loaded transaction, if any — gates the actions that need one.
    private var loadedTransaction: TransactionsDatum? {
        viewModel.transaction?.data
    }

    /// The description, which is what people know a transaction by.
    private var title: String {
        loadedTransaction.map(transactionMainTitle) ?? String(localized: "Transaction")
    }

    var body: some View {
        ScrollView {
            VStack {
                if viewModel.isLoading {
                    LoadingSpinner()
                } else if let transaction = loadedTransaction {
                    TransactionBodyView(transaction: transaction)
                } else if viewModel.isDeleted {
                    ContentUnavailableView(
                        "Transaction Deleted", systemImage: "trash",
                        description: Text("This transaction is no longer on your Firefly III server.")
                    )
                } else if let message = viewModel.errorMessage {
                    ErrorStateView(message: message) {
                        Task { await viewModel.fetchTransaction() }
                    }
                }
            }
        }
        // Keeps the last section clear of the tab bar
        .contentMargins(.bottom, 32, for: .scrollContent)
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top > 150
        } action: { _, isPastHeader in
            withAnimation(.easeInOut(duration: 0.2)) {
                showsBarTitle = isPastHeader
            }
        }
        .task {
            await viewModel.fetchTransaction()
        }
        .refreshable {
            await viewModel.refreshTransaction()
        }
        .toolbar {
            // Like Fitness's session screen: the page opens with its own large title, and the
            // bar only takes it over once that has scrolled away
            ToolbarItem(placement: .principal) {
                Text(title)
                    .font(.headline)
                    .lineLimit(1)
                    .opacity(showsBarTitle ? 1 : 0)
                    .accessibilityHidden(!showsBarTitle)
            }
            // Edit is the primary action, so it stays in the bar
            ToolbarItem(placement: .topBarPinnedTrailing) {
                Button("Edit", systemImage: "pencil") {
                    editSheetShown = true
                }
                .disabled(loadedTransaction == nil)
            }
            ToolbarOverflowMenu {
                Button("Clone and Save", systemImage: "document.on.document") {
                    Task {
                        await cloneAndSave()
                    }
                }
                .disabled(loadedTransaction == nil || cloneLoading)

                Button("Clone and Edit", systemImage: "long.text.page.and.pencil") {
                    cloneSheetShown = true
                }
                .disabled(loadedTransaction == nil)

                WebviewButton(url: WebviewPaths.transaction(viewModel.transactionId))

                if let transaction = loadedTransaction {
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        deleteTransaction(transaction)
                    }
                }
            }
        }
        .toolbarMinimizationBehavior(.onScrollDown, for: .navigationBar)
        .sheet(
            isPresented: $editSheetShown,
            onDismiss: {
                Task { await viewModel.refreshTransaction() }
            },
            content: {
                if let transaction = loadedTransaction {
                    TransactionEdit(transactionData: transaction)
                }
            }
        )
        .sheet(isPresented: $cloneSheetShown) {
            if let transaction = loadedTransaction {
                TransactionCreate(initialTransaction: transaction)
            }
        }
        .toast(isPresenting: $showToast, tapToDismiss: false) {
            toastParams
        }
        .groupedPageBackground()
        .navigationTitle(title)
        .toolbarTitleDisplayMode(.inline)
    }

    /// Schedules the delete and leaves the screen; no confirmation, since the undo bar
    /// in the tab bar's accessory offers Undo for the whole timeout.
    private func deleteTransaction(_ transaction: TransactionsDatum) {
        pendingDeleteManager.scheduleDelete(
            id: transaction.id ?? transactionID, title: transaction.transactionTitle
        )
        dismiss()
    }

    /// Clone and save transaction directly
    @MainActor
    private func cloneAndSave() async {
        guard let trans = viewModel.transaction?.data?.attributes?.transactions?.first else {
            AppLog.app.error("No transaction data to clone")
            return
        }

        cloneLoading = true
        do {
            try await postTransaction(
                description: trans.description ?? "",
                amount: formatAmountForTextField(
                    trans.amount ?? "0",
                    decimalPlace: trans.currencyDecimalPlaces ?? 2
                ),
                date: Date(), // Use current date and time
                category: trans.categoryName ?? "",
                type: convertTypeToDisplay(trans.type ?? "withdrawal"),
                sourceAccount: (
                    id: trans.sourceID ?? "",
                    name: trans.sourceName ?? ""
                ),
                destinationAccount: (
                    id: trans.destinationID ?? "",
                    name: trans.destinationName ?? ""
                ),
                // Drop the original's location — this clone is happening here and now, not where
                // the original was made. Quick clones don't capture a fresh fix; that would put a
                // multi-second wait behind a one-tap action.
                notes: TransactionLocation.strip(from: trans.notes) ?? "",
                budgetID: trans.budgetID
            )
            toastParams = AlertToast(
                displayMode: .alert, type: .complete(Color.green),
                title: "Transaction cloned successfully"
            )
            showToast = true

            // Post notification to refresh TransactionsView
            NotificationCenter.default.post(name: AppNotifications.transactionCreated, object: nil)
        } catch {
            toastParams = AlertToast(
                displayMode: .alert,
                type: .systemImage("exclamationmark.triangle.fill", Color.red),
                title: "Failed to clone transaction"
            )
            showToast = true
            AppLog.networkError("Failed to clone transaction", error)
        }
        cloneLoading = false
    }
}

// MARK: - Body

/// The detail screen's content, modelled on Apple Fitness's session screen: a large header
/// glowing in the transaction type's colour, a grid of coloured details, then tables and
/// sections under bold headings. Delete lives in the toolbar's overflow menu.
struct TransactionBodyView: View {
    /// A plain `let` so a refresh in the parent re-renders this view with the new data.
    let transaction: TransactionsDatum

    private var first: TransactionsTransaction? {
        transaction.attributes?.transactions?.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            TransactionHero(transaction: transaction)

            VStack(alignment: .leading, spacing: 10) {
                DetailSectionTitle(title: "Details")
                TransactionMetricsCard(transaction: transaction)
            }

            if transaction.isSplitTransaction, let splits = transaction.attributes?.transactions {
                VStack(alignment: .leading, spacing: 10) {
                    DetailSectionTitle(title: "Splits")
                    SplitsTable(splits: splits)
                }
            }

            if let tags = first?.tags, !tags.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    DetailSectionTitle(title: "Tags")
                    TagsCard(tags: tags)
                }
            }

            // Strip the location marker: it's Hotaru's own bookkeeping, not something the user wrote.
            // A transaction whose notes are *only* a marker has no notes to show at all.
            if let notes = TransactionLocation.strip(from: first?.notes) {
                VStack(alignment: .leading, spacing: 10) {
                    DetailSectionTitle(title: "Notes")
                    NotesCard(notes: notes)
                }
            }

            if let location = TransactionLocation.resolve(for: first) {
                VStack(alignment: .leading, spacing: 10) {
                    DetailSectionTitle(title: "Location")
                    TransactionLocationCard(location: location)
                }
            }

            TransactionMoreInfo(transaction: transaction)
        }
        .padding(.horizontal)
    }
}

// MARK: - Header

/// Where the money moved, the description as a large title, the amount in the type's colour,
/// when, and a row of small facts — Fitness's place, workout name, distance, date and weather.
private struct TransactionHero: View {
    let transaction: TransactionsDatum
    @Environment(\.colorScheme) private var colorScheme

    private var first: TransactionsTransaction? {
        transaction.attributes?.transactions?.first
    }

    private var type: String {
        first?.type ?? "unknown"
    }

    private var typeColor: Color {
        transactionTypeColor(type: type).readable(in: colorScheme)
    }

    /// The account the money went through: Fitness's location line.
    private var accountLine: String? {
        let source = first?.sourceName
        let destination = first?.destinationName
        switch type {
        case "withdrawal": return source
        case "deposit": return destination
        default:
            guard let source, let destination else { return source ?? destination }
            return "\(source) → \(destination)"
        }
    }

    /// The day; the time is in the facts row below.
    private var dateLine: String {
        transaction.date?.formatted(.dateTime.weekday(.wide).day().month(.wide).year()) ?? ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let accountLine {
                Label(accountLine, systemImage: "creditcard.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Text(transactionMainTitle(transaction))
                .font(.largeTitle.weight(.bold))
                .lineLimit(3)
                .minimumScaleFactor(0.7)

            HeroAmount(transaction: transaction, color: typeColor)

            if !dateLine.isEmpty {
                Text(dateLine)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            HeroFacts(transaction: transaction, typeColor: typeColor)
                .padding(.top, 12)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 12)
        // Fitness puts the route map behind its header; a glow in the type's colour plays that
        // part here. Drawn past the top so it reaches under the navigation bar.
        .background(alignment: .bottom) {
            LinearGradient(
                colors: [transactionTypeColor(type: type).opacity(0.35), .clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 520)
            .padding(.horizontal, -16)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The amount in large rounded figures with a smaller sign and currency symbol, the way
/// Fitness sets "2.14" large and "KM" small.
private struct HeroAmount: View {
    let transaction: TransactionsDatum
    let color: Color

    private var first: TransactionsTransaction? {
        transaction.attributes?.transactions?.first
    }

    var body: some View {
        let total = calculateTransactionTotalAmount(transaction)
        let signed = transaction.signedTotal(from: nil)
        let sign = (signed ?? 0) < 0 ? "−" : (signed ?? 0) > 0 ? "+" : ""
        let places = first?.currencyDecimalPlaces ?? 2
        let number = total.formatted(.number.precision(.fractionLength(places)))
        let prefix = Text(sign + (first?.currencySymbol ?? ""))
            .font(.system(.title, design: .rounded).weight(.bold))

        VStack(alignment: .leading, spacing: 2) {
            Text("\(prefix)\(Text(number).font(.system(.largeTitle, design: .rounded).weight(.bold)))")
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText())

            if let foreignAmount = first?.foreignAmount.flatMap({ Decimal(string: $0) }),
               let foreignSymbol = first?.foreignCurrencySymbol {
                Text(
                    "≈ \(formatAmount(foreignAmount, symbol: foreignSymbol, decimalPlaces: first?.foreignCurrencyDecimalPlaces))"
                )
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            }
        }
    }
}

/// A row of small icon-and-value facts with captions, like Fitness's weather row.
private struct HeroFacts: View {
    let transaction: TransactionsDatum
    let typeColor: Color

    private var first: TransactionsTransaction? {
        transaction.attributes?.transactions?.first
    }

    var body: some View {
        HStack(alignment: .top, spacing: 24) {
            fact(
                value: TransactionType(apiType: first?.type)?.displayName
                    ?? (first?.type ?? "unknown").capitalized,
                caption: "Type",
                systemImage: transactionTypeSymbol(first?.type ?? "unknown"),
                tint: typeColor
            )
            if let date = transaction.date {
                fact(
                    value: date.formatted(date: .omitted, time: .shortened),
                    caption: "Time",
                    systemImage: "clock.fill"
                )
            }
            if transaction.isSplitTransaction {
                fact(
                    value: "\(transaction.attributes?.transactions?.count ?? 0)",
                    caption: "Parts",
                    systemImage: "arrow.triangle.branch"
                )
            }
            if first?.reconciled == true {
                fact(
                    value: String(localized: "Yes"),
                    caption: "Reconciled",
                    systemImage: "checkmark.seal.fill"
                )
            }
        }
    }

    private func fact(
        value: String,
        caption: LocalizedStringKey,
        systemImage: String,
        tint: Color? = nil
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label {
                Text(value)
                    .lineLimit(1)
            } icon: {
                Image(systemName: systemImage)
                    .foregroundStyle(tint ?? .secondary)
            }
            .font(.subheadline.weight(.semibold))
            .labelStyle(.titleAndIcon)

            Text(caption)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Sections

/// Bold section heading above a card, as Fitness heads "Workout Details" and "Splits".
private struct DetailSectionTitle: View {
    let title: LocalizedStringKey

    var body: some View {
        Text(title)
            .font(.title3.weight(.bold))
            .padding(.horizontal, 4)
            .accessibilityAddTraits(.isHeader)
    }
}

/// One figure in the details grid: a plain label above a value in its own colour.
private struct MetricTile: View {
    let title: String
    let value: String
    let color: Color
    var caption: String?
    /// An account's balance, so it's hidden along with the others.
    var isBalance = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.subheadline)
                .lineLimit(1)
            Group {
                if isBalance {
                    BalanceText(text: value, color: color.readable(in: colorScheme))
                } else {
                    Text(value)
                }
            }
            .font(.system(.title3, design: .rounded).weight(.semibold))
            .foregroundStyle(color.readable(in: colorScheme))
            .lineLimit(2)
            .minimumScaleFactor(0.7)
            if let caption {
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Where the money moved and how it's filed, as a two-column grid of coloured figures —
/// Fitness's "Workout Details" card. Empty fields are left out.
private struct TransactionMetricsCard: View {
    let transaction: TransactionsDatum

    @AppStorage(UserDefaultKeys.showSourceBalanceAfter) private var showSourceBalanceAfter = false
    @AppStorage(UserDefaultKeys.showDestinationBalanceAfter) private var showDestinationBalanceAfter = false

    private var first: TransactionsTransaction? {
        transaction.attributes?.transactions?.first
    }

    private struct Metric: Identifiable {
        let id: String
        let title: String
        let value: String
        let color: Color
        let isBalance: Bool
    }

    private var metrics: [Metric] {
        var result: [Metric] = []
        func add(_ id: String, _ title: String, _ value: String?, _ color: Color, isBalance: Bool = false) {
            guard let value, !value.isEmpty else { return }
            result.append(Metric(id: id, title: title, value: value, color: color, isBalance: isBalance))
        }
        func money(_ raw: String?) -> String? {
            raw.flatMap { Decimal(string: $0) }.map {
                formatAmount($0, symbol: first?.currencySymbol, decimalPlaces: first?.currencyDecimalPlaces)
            }
        }

        add("from", String(localized: "From"), first?.sourceName, .orange)
        add("to", String(localized: "To"), first?.destinationName, .cyan)
        // A split's category, budget and bill are per part, in the Splits table instead
        if !transaction.isSplitTransaction {
            add("category", String(localized: "Category"), first?.categoryName, .yellow)
            add("budget", String(localized: "Budget"), first?.budgetName, .pink)
            add("bill", String(localized: "Bill"), first?.billName, .mint)
        }
        if showSourceBalanceAfter, let name = first?.sourceName {
            let balance = money(first?.sourceBalanceAfter)
            add("sourceAfter", String(localized: "\(name) After"), balance, .green, isBalance: true)
        }
        if showDestinationBalanceAfter, let name = first?.destinationName {
            let balance = money(first?.destinationBalanceAfter)
            add("destinationAfter", String(localized: "\(name) After"), balance, .blue, isBalance: true)
        }
        return result
    }

    var body: some View {
        LazyVGrid(
            columns: [GridItem(.flexible(), spacing: 16, alignment: .top), GridItem(.flexible(), alignment: .top)],
            alignment: .leading,
            spacing: 18
        ) {
            ForEach(metrics) { metric in
                MetricTile(
                    title: metric.title, value: metric.value, color: metric.color, isBalance: metric.isBalance
                )
            }
        }
        .padding(CardStyle.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
    }
}

/// A split transaction's parts as a table with coloured columns, like Fitness's splits.
private struct SplitsTable: View {
    let splits: [TransactionsTransaction]
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
            GridRow {
                Text("")
                Text("Description")
                Text("Category")
                Text("Amount")
                    .gridColumnAlignment(.trailing)
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            ForEach(Array(splits.enumerated()), id: \.element.transactionJournalID) { index, split in
                GridRow {
                    Text("\(index + 1)")
                        .foregroundStyle(.secondary)
                    Text(split.description ?? String(localized: "Unknown"))
                        .lineLimit(2)
                    Text(split.categoryName ?? "—")
                        .foregroundStyle(Color.yellow.readable(in: colorScheme))
                        .lineLimit(1)
                    Text(formatAmount(
                        Decimal(string: split.amount ?? "") ?? 0,
                        symbol: split.currencySymbol,
                        decimalPlaces: split.currencyDecimalPlaces
                    ))
                    .monospacedDigit()
                    .foregroundStyle(transactionTypeColor(type: split.type ?? "unknown").readable(in: colorScheme))
                }
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
            }
        }
        .padding(CardStyle.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
    }
}

/// IDs and bookkeeping most people never need, collapsed by default.
private struct TransactionMoreInfo: View {
    let transaction: TransactionsDatum
    @State private var isExpanded = false

    private var first: TransactionsTransaction? {
        transaction.attributes?.transactions?.first
    }

    var body: some View {
        DisclosureGroup("More Info", isExpanded: $isExpanded) {
            VStack(spacing: 0) {
                infoRow("Transaction ID", transaction.id)
                infoRow("Journal ID", first?.transactionJournalID)
                infoRow("Internal Reference", first?.internalReference)
                infoRow("External ID", first?.externalID)
            }
            .padding(.top, 8)
        }
        .padding(CardStyle.padding)
        .cardBackground()
    }

    @ViewBuilder
    private func infoRow(_ title: LocalizedStringKey, _ value: String?) -> some View {
        if let value, !value.isEmpty {
            LabeledContent(title) {
                Text(value)
                    .monospaced()
                    .textSelection(.enabled)
            }
            .font(.subheadline)
            .padding(.vertical, 6)
        }
    }
}

extension Color {
    /// Fitness's bright figures are made for a dark background; in light mode they're darkened
    /// so they stay readable on a light card.
    func readable(in colorScheme: ColorScheme) -> Color {
        colorScheme == .light ? mix(with: .black, by: 0.3) : self
    }
}

// MARK: - Shared pieces

struct TagView: View {
    let tag: String

    var body: some View {
        Text(tag)
            .font(.subheadline)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color.accentColor.opacity(0.15), in: .capsule)
            .foregroundStyle(.tint)
    }
}

/// A section heading above a card, in the same style as the Accounts tab's group headings.
struct TransactionDetailSectionHeader: View {
    let title: LocalizedStringKey

    var body: some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .accessibilityAddTraits(.isHeader)
    }
}

struct NotesCard: View {
    let notes: String

    var body: some View {
        Text(notes)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(CardStyle.padding)
            .cardBackground()
    }
}

struct TagsCard: View {
    let tags: [String]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(tags, id: \.self) { tag in
                    TagView(tag: tag)
                }
            }
            .padding(.vertical, 12)
            .padding(.horizontal, CardStyle.padding)
        }
        .frame(maxWidth: .infinity)
        .cardBackground()
        .clipShape(.rect(cornerRadius: CardStyle.cornerRadius, style: .continuous))
    }
}
