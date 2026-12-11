import SwiftUI

struct AccountDetail: View {
    let account: AccountsDatum
    @State private var viewModel: AccountDetailViewModel
    @Environment(\.openURL) private var openURL
    @AppStorage(UserDefaultKeys.amountHidden) private var amountHidden = false

    init(account: AccountsDatum) {
        self.account = account
        _viewModel = State(initialValue: AccountDetailViewModel(accountID: account.id ?? "1"))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 4) {
                Text("Current balance")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(
                    formatAmount(
                        account.attributes?.currentBalance ?? "Unknown",
                        symbol: account.attributes?.currencySymbol
                    )
                )
                .font(.largeTitle)
                .fontWeight(.bold)
                .monospacedDigit()
                .redacted(reason: amountHidden ? .placeholder : [])
            }
            .padding(.top, 32)
            .padding(.bottom)

            // Notes
            NotesDisplayField(notes: account.attributes?.notes)

            if account.attributes?.accountNumber != nil {
                AccountNumberCopiableView(
                    label: "Account Number", value: account.attributes?.accountNumber
                )
                .cardBackground()
                .padding(.horizontal)
            }

            HStack {
                Text("Recent Transactions")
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
            }
        }
        .groupedPageBackground()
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
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack {
                    Text(account.attributes?.name ?? "Unknown").font(.headline)
                    if let type = account.attributes?.type {
                        Text("\(type.capitalized) Account")
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Open Webview", systemImage: "safari") {
                        if let accountID = account.id {
                            SafariBuilder(apiURL: WebviewPaths.account(accountID), openURL: openURL)
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("More options")
            }
        }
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
