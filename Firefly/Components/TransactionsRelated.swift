import SwiftUI

// MARK: - Value-based navigation to TransactionDetail

/// Pushed by `TransactionsRow`. `zoomSourceID` is unique per row instance rather than
/// the transaction id, because the same transaction can be on screen in two stacked
/// views (Home's recent list and an account's list pushed above it) and the zoom must
/// return to the row that was actually tapped.
struct TransactionRoute: Hashable {
    let transactionID: String
    let zoomSourceID: String
}

extension EnvironmentValues {
    /// Shared by every row in a stack and its detail destination; `nil` outside a stack
    /// set up with `transactionNavigationScope()`, in which case rows simply don't zoom.
    @Entry var transactionZoomNamespace: Namespace.ID?

    /// Set on a list of one account's transactions (`AccountDetail`). Rows and day totals
    /// are then signed from that account's side, so a transfer out of it reads as money
    /// leaving, and rows leave out the account name the whole screen is about.
    @Entry var transactionListAccountID: String?

    /// Set on a list of one category's transactions (`CategoryDetailView`), so rows don't
    /// repeat the category the whole screen is about.
    @Entry var transactionListHidesCategory = false
}

extension TransactionsDatum {
    /// The total signed from `accountID`'s side: negative when money leaves that account,
    /// positive when it arrives. Without an account (or when it's on neither side),
    /// withdrawals are negative, deposits positive and transfers `nil`, since they only
    /// move money between the user's own accounts.
    func signedTotal(from accountID: String?) -> Decimal? {
        guard let first = attributes?.transactions?.first else { return nil }
        let total = calculateTransactionTotalAmount(self)
        if let accountID {
            if first.sourceID == accountID {
                return -total
            }
            if first.destinationID == accountID {
                return total
            }
        }
        switch first.type {
        case "withdrawal": return -total
        case "deposit": return total
        default: return nil
        }
    }
}

extension View {
    /// Apply to the `NavigationStack` itself (not its root content) so views pushed
    /// later — e.g. `AccountDetail`'s transaction list — inherit the namespace too.
    func transactionNavigationScope() -> some View {
        modifier(TransactionZoomScope())
    }

    /// Apply to a `NavigationStack`'s root content, outside any lazy container.
    /// Registers the single `TransactionDetail` destination for the whole stack.
    func transactionNavigationDestination() -> some View {
        modifier(TransactionDestination())
    }

    /// Zooms from `id` when a namespace is available; a no-op otherwise.
    @ViewBuilder
    func zoomTransition(sourceID id: String, in namespace: Namespace.ID?) -> some View {
        if let namespace {
            navigationTransition(.zoom(sourceID: id, in: namespace))
        } else {
            self
        }
    }
}

private struct TransactionZoomScope: ViewModifier {
    @Namespace private var namespace

    func body(content: Content) -> some View {
        content.environment(\.transactionZoomNamespace, namespace)
    }
}

private struct TransactionDestination: ViewModifier {
    @Environment(\.transactionZoomNamespace) private var namespace

    func body(content: Content) -> some View {
        content.navigationDestination(for: TransactionRoute.self) { route in
            TransactionDetail(transactionID: route.transactionID)
                .zoomTransition(sourceID: route.zoomSourceID, in: namespace)
        }
    }
}

/// Enables `TransactionsRow`'s swipe actions in non-`List` stacks, when the
/// "Swipe actions" setting is on.
private struct TransactionSwipeActionsContainer: ViewModifier {
    @AppStorage(UserDefaultKeys.transactionRowSwipeActions) private var swipeActionsEnabled = true

    func body(content: Content) -> some View {
        if swipeActionsEnabled {
            content.swipeActionsContainer()
        } else {
            content
        }
    }
}

extension View {
    func transactionSwipeActionsContainer() -> some View {
        modifier(TransactionSwipeActionsContainer())
    }
}

/// One calendar day's transactions, in the order the API returned them (newest first).
struct TransactionDay: Identifiable {
    let id: Date
    let transactions: [TransactionsDatum]

    /// Groups consecutive transactions by the day they happened on. Transactions whose
    /// date can't be parsed are kept with the day before them rather than dropped.
    static func group(_ transactions: [TransactionsDatum]) -> [TransactionDay] {
        let calendar = Calendar.current
        var days: [TransactionDay] = []
        var currentDay: Date?
        var bucket: [TransactionsDatum] = []

        for datum in transactions {
            let day = datum.date.map { calendar.startOfDay(for: $0) } ?? currentDay ?? .distantPast
            if day != currentDay, !bucket.isEmpty, let currentDay {
                days.append(TransactionDay(id: currentDay, transactions: bucket))
                bucket = []
            }
            currentDay = day
            bucket.append(datum)
        }
        if let currentDay, !bucket.isEmpty {
            days.append(TransactionDay(id: currentDay, transactions: bucket))
        }
        return days
    }

    /// Net of the day's money in and out, signed as `TransactionsDatum.signedTotal(from:)`
    /// does — so across all accounts transfers are left out, while on one account's list
    /// they count. `nil` when the day mixes currencies or nothing counts.
    func netTotal(from accountID: String?) -> (amount: Decimal, symbol: String?, decimalPlaces: Int?)? {
        let counted = transactions.compactMap { datum -> (Decimal, TransactionsTransaction)? in
            guard let signed = datum.signedTotal(from: accountID),
                  let first = datum.attributes?.transactions?.first else { return nil }
            return (signed, first)
        }
        guard let first = counted.first?.1,
              counted.allSatisfy({ $0.1.currencyCode == first.currencyCode }) else { return nil }

        let net = counted.reduce(Decimal.zero) { $0 + $1.0 }
        return (net, first.currencySymbol, first.currencyDecimalPlaces)
    }
}

extension TransactionsDatum {
    /// When the (first split of the) transaction happened.
    var date: Date? {
        attributes?.transactions?.first?.date.flatMap { CachedFormatters.iso8601.date(from: $0) }
    }
}

/// A transaction list grouped into one card per day, with the day and its net total above
/// each card. Pages in more results as the end of the list scrolls into view.
struct TransactionsList: View {
    var transactions: Transactions?
    var hasMorePages: Bool
    let onLoadMore: () -> Void
    @Environment(PendingDeleteManager.self) private var pendingDeleteManager

    private var visibleTransactions: [TransactionsDatum] {
        (transactions?.data ?? []).filter { datum in
            guard let id = datum.id else { return true }
            return !pendingDeleteManager.hiddenIDs.contains(id)
        }
    }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 20) {
            // Checks the visible rows, so hiding the last one (pending delete) shows
            // the empty state rather than a blank screen
            if transactions?.data != nil, visibleTransactions.isEmpty {
                EmptyStateView(message: "No transactions in this period")
            } else {
                ForEach(TransactionDay.group(visibleTransactions)) { day in
                    VStack(alignment: .leading, spacing: 8) {
                        TransactionDayHeader(day: day)
                        TransactionRowsCard(transactions: day.transactions, dateStyle: .time)
                    }
                }
                // Only page while there is loaded, non-empty data — otherwise the
                // spinner would show forever and refire load-more on empty results
                if hasMorePages, transactions?.data?.isEmpty == false {
                    LoadingSpinner()
                        .frame(maxWidth: .infinity)
                        .onAppear {
                            onLoadMore()
                        }
                }
            }
        }
        .padding(.horizontal)
        .transactionSwipeActionsContainer()
    }
}

/// "Today", "Yesterday", the weekday within the last week, otherwise the date — with the
/// day's net total trailing.
struct TransactionDayHeader: View {
    let day: TransactionDay
    @Environment(\.transactionListAccountID) private var accountID

    private var title: String {
        let calendar = Calendar.current
        let date = day.id
        if calendar.isDateInToday(date) {
            return String(localized: "Today")
        }
        if calendar.isDateInYesterday(date) {
            return String(localized: "Yesterday")
        }
        if let daysAgo = calendar.dateComponents([.day], from: date, to: .now).day, daysAgo < 7 {
            return date.formatted(.dateTime.weekday(.wide))
        }
        if calendar.isDate(date, equalTo: .now, toGranularity: .year) {
            return date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        }
        return date.formatted(date: .abbreviated, time: .omitted)
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
            Spacer()
            if let total = day.netTotal(from: accountID), total.amount != 0 {
                Text(signedAmountText(total.amount, symbol: total.symbol, decimalPlaces: total.decimalPlaces))
                    .monospacedDigit()
                    .accessibilityLabel(
                        "Net \(signedAmountText(total.amount, symbol: total.symbol, decimalPlaces: total.decimalPlaces))"
                    )
            }
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Transaction rows stacked in a single card, separated by inset dividers.
struct TransactionRowsCard: View {
    let transactions: [TransactionsDatum]
    var dateStyle: TransactionRowDateStyle = .relativeDay

    /// Matches the row's icon, so the divider lines up with the text column.
    @ScaledMetric(relativeTo: .body) private var iconSize: CGFloat = TransactionTypeBadge.defaultSize

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(transactions.enumerated()), id: \.element.id) { index, transaction in
                if index > 0 {
                    Divider()
                        .padding(.leading, TransactionsRow.horizontalPadding + iconSize + TransactionsRow.iconSpacing)
                }
                TransactionsRow(transaction: transaction, dateStyle: dateStyle)
            }
        }
        .cardBackground()
        .clipShape(.rect(cornerRadius: CardStyle.cornerRadius, style: .continuous))
    }
}

/// The tinted circular symbol that leads a transaction row.
struct TransactionTypeBadge: View {
    static let defaultSize: CGFloat = 40

    let type: String
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = TransactionTypeBadge.defaultSize

    var body: some View {
        let color = transactionTypeColor(type: type)
        Image(systemName: transactionTypeSymbol(type))
            .font(.body.weight(.semibold))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.15), in: .circle)
            .accessibilityHidden(true)
    }
}

/// What a row shows under its amount.
enum TransactionRowDateStyle {
    /// "Today", the weekday, or the date — for rows outside a day-grouped list.
    case relativeDay
    /// The time of day — for rows under a day header.
    case time
}

/// Formats an amount with an explicit sign: "−" for negative, "+" for positive.
func signedAmountText(_ amount: Decimal, symbol: String?, decimalPlaces: Int?) -> String {
    let formatted = formatAmount(abs(amount), symbol: symbol, decimalPlaces: decimalPlaces)
    if amount < 0 {
        return "−\(formatted)"
    }
    return amount > 0 ? "+\(formatted)" : formatted
}

struct TransactionsRow: View {
    static let horizontalPadding: CGFloat = 16
    static let iconSpacing: CGFloat = 12

    var transaction: TransactionsDatum
    var dateStyle: TransactionRowDateStyle = .relativeDay
    var showAccount = true
    var showContextEditAction = true
    var showContextDeleteAction = true
    var showContextWebviewAction = true
    @Environment(PendingDeleteManager.self) private var pendingDeleteManager

    init(
        transaction: TransactionsDatum,
        dateStyle: TransactionRowDateStyle = .relativeDay,
        showAccount: Bool = true,
        showContextEditAction: Bool = true,
        showContextDeleteAction: Bool = true,
        showContextWebviewAction: Bool = true
    ) {
        self.transaction = transaction
        self.dateStyle = dateStyle
        self.showAccount = showAccount
        self.showContextEditAction = showContextEditAction
        self.showContextDeleteAction = showContextDeleteAction
        self.showContextWebviewAction = showContextWebviewAction
    }

    @State private var editSheetShown = false
    @State private var cloneSheetShown = false
    @State private var cloneLoading = false
    @AppStorage(UserDefaultKeys.transactionRowSwipeActions) private var swipeActionsEnabled = true

    @Environment(\.transactionZoomNamespace) private var zoomNamespace
    @Environment(\.transactionListAccountID) private var listAccountID
    @Environment(\.transactionListHidesCategory) private var hidesCategory
    /// Per-row zoom source — see `TransactionRoute`.
    @State private var zoomSourceID = UUID().uuidString

    private var first: TransactionsTransaction? {
        transaction.attributes?.transactions?.first
    }

    private var type: String {
        first?.type ?? "unknown"
    }

    /// Money out is negative, money in positive — from the list's account when there is one.
    /// `nil` for a transfer on an all-accounts list, which is shown unsigned.
    private var signedAmount: Decimal? {
        transaction.signedTotal(from: listAccountID)
    }

    private var amountText: String {
        let symbol = first?.currencySymbol
        let places = first?.currencyDecimalPlaces
        if let signedAmount {
            return signedAmountText(signedAmount, symbol: symbol, decimalPlaces: places)
        }
        return formatAmount(calculateTransactionTotalAmount(transaction), symbol: symbol, decimalPlaces: places)
    }

    /// Category, then the account the money moved through.
    private var subtitle: String {
        if transaction.isSplitTransaction {
            let count = transaction.attributes?.transactions?.count ?? 0
            return String(localized: "Split · \(count) parts")
        }
        var parts: [String] = []
        if !hidesCategory, let category = first?.categoryName, !category.isEmpty {
            parts.append(category)
        }
        if let listAccountID {
            // The screen is already about this account; only a transfer's other side is news
            if type == "transfer" {
                if first?.sourceID == listAccountID, let destination = first?.destinationName {
                    parts.append(String(localized: "To \(destination)"))
                } else if let source = first?.sourceName {
                    parts.append(String(localized: "From \(source)"))
                }
            }
        } else if showAccount {
            switch type {
            case "deposit":
                if let name = first?.destinationName {
                    parts.append(name)
                }
            case "transfer":
                if let source = first?.sourceName, let destination = first?.destinationName {
                    parts.append("\(source) → \(destination)")
                }
            default:
                if let name = first?.sourceName {
                    parts.append(name)
                }
            }
        }
        return parts.joined(separator: " · ")
    }

    private var dateText: String {
        guard let date = transaction.date else { return "" }
        switch dateStyle {
        case .time:
            return date.formatted(date: .omitted, time: .shortened)
        case .relativeDay:
            return formatDate(first?.date)
        }
    }

    var body: some View {
        NavigationLink(
            value: TransactionRoute(transactionID: transaction.id ?? "", zoomSourceID: zoomSourceID)
        ) {
            HStack(spacing: Self.iconSpacing) {
                TransactionTypeBadge(type: type)

                VStack(alignment: .leading, spacing: 2) {
                    Text(transactionMainTitle(transaction))
                        .font(.body.weight(.semibold))
                        .lineLimit(1)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 2) {
                    Text(amountText)
                        .font(.body.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle((signedAmount ?? 0) > 0 ? Color.green : Color.primary)
                        .lineLimit(1)
                    if !dateText.isEmpty {
                        Text(dateText)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .layoutPriority(1)
            }
            .padding(.horizontal, Self.horizontalPadding)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
            .zoomSource(id: zoomSourceID, in: zoomNamespace, cornerRadius: 0)
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
        // Only take effect inside a `transactionSwipeActionsContainer()`; the context
        // menu stays available either way.
        .swipeActions(edge: .leading) {
            if swipeActionsEnabled, showContextEditAction {
                Button("Edit", systemImage: "pencil") {
                    editSheetShown = true
                }
                .tint(.blue)
            }
        }
        .swipeActions(edge: .trailing) {
            // No confirmation alert: PendingDeleteManager always offers an undo window.
            if swipeActionsEnabled, showContextDeleteAction, let id = transaction.id {
                Button("Delete", systemImage: "trash", role: .destructive) {
                    pendingDeleteManager.scheduleDelete(id: id, title: transaction.transactionTitle)
                }
            }
        }
        .contextMenu {
            if showContextEditAction {
                Button("Edit", systemImage: "pencil.circle.fill") {
                    editSheetShown = true
                }
            }

            // Same as the swipe action: no confirmation, the undo bar covers mistakes
            if showContextDeleteAction, let id = transaction.id {
                Button("Delete", systemImage: "trash", role: .destructive) {
                    pendingDeleteManager.scheduleDelete(id: id, title: transaction.transactionTitle)
                }
            }

            if showContextWebviewAction, let id = transaction.id {
                WebviewButton(url: WebviewPaths.transaction(id))
            }

            // Clone menu
            Menu {
                Button("Clone and Save", systemImage: "document.on.document.fill") {
                    Task {
                        await cloneAndSave()
                    }
                }
                Button("Clone and Edit", systemImage: "long.text.page.and.pencil.fill") {
                    cloneSheetShown = true
                }
            } label: {
                Label("Clone", systemImage: "document.on.document.fill")
            }
        }
        .sheet(
            isPresented: $editSheetShown,
            content: {
                TransactionEdit(transactionData: transaction)
            }
        )
        .sheet(
            isPresented: $cloneSheetShown,
            content: {
                TransactionCreate(initialTransaction: transaction)
            }
        )
    }

    /// Clone and save transaction directly
    private func cloneAndSave() async {
        guard let trans = transaction.attributes?.transactions?.first else {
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
                // Drop the original's location — see the matching note in TransactionDetail's clone.
                notes: TransactionLocation.strip(from: trans.notes) ?? "",
                budgetID: trans.budgetID
            )
            // Trigger refresh on success
            NotificationCenter.default.post(name: AppNotifications.transactionCreated, object: nil)
        } catch {
            AppLog.networkError("Failed to clone transaction", error)
        }
        cloneLoading = false
    }

    /// date formatter specific to this View
    private func formatDate(_ dateString: String?) -> String {
        guard let dateString = dateString,
              let date = CachedFormatters.iso8601.date(from: dateString) else {
            return "Unknown Date"
        }

        let calendar = Calendar.current
        let now = Date()

        if calendar.isDate(date, equalTo: now, toGranularity: .day) {
            return "Today"
        }

        if calendar.isDate(date, equalTo: now, toGranularity: .weekOfYear) {
            return CachedFormatters.weekdayName.string(from: date)
        }
        return CachedFormatters.mediumDate.string(from: date)
    }
}

private extension View {
    @ViewBuilder
    func zoomSource(id: String, in namespace: Namespace.ID?, cornerRadius: CGFloat) -> some View {
        if let namespace {
            matchedTransitionSource(id: id, in: namespace) { source in
                source.clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            }
        } else {
            self
        }
    }
}

struct SplitBadge: View {
    let text: String
    let imageName: String
    let font: Font
    let foregroundStyle: Color
    let backgroundColor: Color

    init(
        text: String = "Split",
        imageName: String = "arrow.branch",
        font: Font = .subheadline,
        foregroundStyle: Color = .white,
        backgroundColor: Color = .green
    ) {
        self.text = text
        self.imageName = imageName
        self.font = font
        self.foregroundStyle = foregroundStyle
        self.backgroundColor = backgroundColor
    }

    var body: some View {
        HStack {
            Image(systemName: imageName)
            Text(text)
        }
        .font(font)
        .foregroundStyle(foregroundStyle)
        .padding(.horizontal, 10)
        .padding(.vertical, 1)
        .background(backgroundColor)
        .clipShape(Capsule())
    }
}
