import SwiftUI

struct AccountDetail: View {
    let account: AccountsDatum
    @State private var viewModel: AccountDetailViewModel
    @State private var chartStore = ChartOverviewStore()
    @AppStorage(UserDefaultKeys.amountHidden) private var amountHidden = false

    init(account: AccountsDatum) {
        self.account = account
        _viewModel = State(initialValue: AccountDetailViewModel(accountID: account.id ?? "1"))
    }

    private var isLiability: Bool {
        account.attributes?.type == "liabilities" || account.attributes?.type == "liability"
    }

    /// What kind of account this is, in words, for the navigation subtitle.
    private var kindDescription: String {
        if isLiability {
            return account.attributes?.liabilityType?.capitalized ?? String(localized: "Liability")
        }
        switch account.attributes?.accountRole {
        case "savingAsset": return String(localized: "Savings account")
        case "sharedAsset": return String(localized: "Shared account")
        case "ccAsset": return String(localized: "Credit card")
        case "cashWalletAsset": return String(localized: "Cash wallet")
        default: return String(localized: "Asset account")
        }
    }

    private var balanceText: String {
        guard let balance = account.balance else { return "—" }
        return formatAmount(
            balance,
            symbol: account.attributes?.currencySymbol,
            decimalPlaces: account.attributes?.currencyDecimalPlaces
        )
    }

    var body: some View {
        ScrollView {
            // Balance, with its history right under it
            VStack(alignment: .leading, spacing: 4) {
                Text("Current Balance")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(balanceText)
                    .font(.largeTitle.weight(.bold))
                    .monospacedDigit()
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .redacted(reason: amountHidden ? .placeholder : [])

                AccountBalanceChart(
                    store: chartStore,
                    accountName: account.attributes?.name,
                    preselected: isLiability ? "liabilities" : "assets"
                )
                .padding(.horizontal, -16) // the chart pads itself; align with the amount
                .padding(.top, 8)
            }
            .padding(.top, CardStyle.padding)
            .padding(.horizontal, CardStyle.padding)
            .cardBackground()
            .padding(.horizontal)
            .padding(.top, 8)

            if account.attributes?.accountNumber != nil {
                AccountNumberCopiableView(
                    label: "Account Number", value: account.attributes?.accountNumber
                )
                .cardBackground()
                .padding(.horizontal)
                .padding(.top, 12)
            }

            NotesDisplayField(notes: account.attributes?.notes)

            HStack {
                Text("Transactions")
                    .fontWeight(.bold)
                    .font(.title2)
                Spacer()
            }
            .padding(.horizontal)
            .padding(.top, 24)
            .padding(.bottom, 8)

            if viewModel.transactionsIsLoading && viewModel.transactions?.data?.isEmpty != false {
                LoadingSpinner()
                    .padding()
            } else if viewModel.transactions == nil,
                      let message = viewModel.transactionsErrorMessage {
                ErrorStateView(message: message) {
                    Task { await viewModel.fetchTransactions() }
                }
            } else {
                TransactionsList(
                    transactions: viewModel.transactions,
                    hasMorePages: viewModel.hasMorePages,
                    onLoadMore: {
                        Task {
                            await viewModel.fetchTransactions(loadMore: true)
                        }
                    }
                )
                // Signs amounts and day totals from this account's side
                .environment(\.transactionListAccountID, account.id)
            }
        }
        .contentMargins(.bottom, 24, for: .scrollContent)
        .groupedPageBackground()
        .refreshable {
            chartStore.invalidate()
            await viewModel.fetchTransactions()
        }
        .onAppear {
            Task {
                if viewModel.transactions == nil {
                    await viewModel.fetchTransactions()
                }
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: AppNotifications.transactionDeleted)
        ) { _ in
            Task { await viewModel.fetchTransactions() }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: AppNotifications.transactionCreated)
        ) { _ in
            Task { await viewModel.fetchTransactions() }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: AppNotifications.transactionUpdated)
        ) { _ in
            Task { await viewModel.fetchTransactions() }
        }
        .navigationTitle(account.attributes?.name ?? String(localized: "Account"))
        .navigationSubtitle(kindDescription)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarOverflowMenu {
                if let accountID = account.id {
                    WebviewButton(url: WebviewPaths.account(accountID))
                }
            }
        }
        .toolbarMinimizationBehavior(.onScrollDown, for: .navigationBar)
    }
}

struct AccountNumberCopiableView: View {
    var label: String
    var value: String?
    @State private var copied = false
    @State private var refreshed = false
    @State private var bounce = 0
    @State private var spin = false
    @State private var loading = false
    @State private var feedbackTrigger = 0

    var body: some View {
        let empty = value == nil || (value?.isEmpty ?? false)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .bottom) {
                Text(label).fontWeight(.semibold)
                Spacer()
                HStack(spacing: 12) {
                    Button {
                        feedbackTrigger += 1
                        UIPasteboard.general.string = value
                        withAnimation(.bouncy) {
                            copied = true
                            bounce += 1
                        }
                        doThisAfter(0.3) {
                            withAnimation {
                                copied = false
                            }
                        }
                    } label: {
                        Image(systemName: "doc.on.clipboard")
                            .symbolRenderingMode(.hierarchical)
                            .brightness(copied ? 0.2 : 0)
                            .symbolEffect(.bounce, value: bounce)
                    }
                    .accessibilityLabel("Copy \(label.lowercased())")
                }
            }
            Text((empty ? "Empty" : value) ?? "Empty").opacity(0.5)
                .fontDesign(.monospaced)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(CardStyle.padding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .compositingGroup()
        .opacity(empty ? 0.75 : 1)
        .sensoryFeedback(.success, trigger: feedbackTrigger)
    }
}

struct NotesDisplayField: View {
    let notes: String?

    var body: some View {
        if notes == nil {
            EmptyView()
        } else {
            VStack {
                TransactionDetailSectionHeader(title: "Notes")
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading) {
                        Text(notes ?? "Something went wrong").textSelection(.enabled)
                        Spacer() // This will push the content to the top
                    }
                    .frame(maxWidth: .infinity, minHeight: 100, alignment: .topLeading)
                    .padding(.vertical)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal)
                .cardBackground()
            }.padding()
        }
    }
}

//
//// #Preview {
////    AccountDetail()
//// }
