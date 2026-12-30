import SwiftUI

struct AccountsView: View {
    @Environment(MenuViewModel.self) private var menuViewModel
    @State private var accounts = AccountsViewModel()
    @State private var chartStore = ChartOverviewStore()
    @AppStorage("accountsBalanceChartExpanded") private var balanceChartExpanded = true
    @Namespace private var accountTransition

    private var assets: [AccountsDatum] {
        accounts.accounts?.data ?? []
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Only before the first load; pull-to-refresh keeps the grid on screen
                    if accounts.isLoading, accounts.accounts == nil {
                        LoadingSpinner()
                    } else if accounts.accounts == nil, let message = accounts.errorMessage {
                        ErrorStateView(message: message) {
                            Task { await accounts.fetchAccounts() }
                        }
                        .padding(.top, 80)
                    } else if assets.isEmpty, accounts.liabilities.isEmpty {
                        EmptyStateView(icon: "creditcard", message: "No accounts found")
                    } else {
                        NetWorthHeader(totals: accounts.netWorth)

                        // Headings only when there's more than one group to tell apart
                        let showGroupTitles = !accounts.liabilities.isEmpty
                        accountGrid(
                            title: showGroupTitles ? "Assets" : nil,
                            accounts: assets
                        )
                        if showGroupTitles {
                            accountGrid(title: "Liabilities", accounts: accounts.liabilities)
                        }

                        balanceChartSection
                    }
                }
                .padding(.horizontal)
                .padding(.top, 8)
            }
            // Room for the chart's scrub-selection card, which appears below the chart:
            // while scrubbing, the finger is locked to the chart's drag gesture, so the
            // card has to be reachable without scrolling. Also clears the add button.
            .contentMargins(.bottom, 160, for: .scrollContent)
            .groupedPageBackground()
            // On the root screen rather than the stack, so it doesn't follow pushed
            // screens such as an account's detail
            .overlay(alignment: .bottomTrailing) {
                FloatingButton(action: {
                    menuViewModel.openTransactionSheet()
                })
            }
            .navigationTitle(Text("Accounts"))
            .transactionNavigationDestination()
            .scrollBounceBehavior(.always)
            .refreshable {
                await accounts.fetchAccounts()
                if balanceChartExpanded {
                    chartStore.invalidate()
                }
            }
        }
        .transactionNavigationScope()
        .onAppear {
            if accounts.accounts == nil {
                Task {
                    await accounts.fetchAccounts()
                }
            }
        }
    }

    /// Cards fill their column, so the grid's outer edges line up with the cards around it.
    private func accountGrid(title: LocalizedStringKey?, accounts: [AccountsDatum]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
                    .accessibilityAddTraits(.isHeader)
            }
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 160), spacing: 12)],
                spacing: 12
            ) {
                ForEach(accounts, id: \.id) { accountData in
                    AccountItem(account: accountData, namespace: accountTransition)
                }
            }
        }
    }

    private var balanceChartSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation {
                    balanceChartExpanded.toggle()
                }
            } label: {
                HStack {
                    Text("Balance over time")
                        .font(.headline)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .background(Color(.tertiarySystemFill), in: .circle)
                        .rotationEffect(.degrees(balanceChartExpanded ? 180 : 0))
                        .animation(.bouncy, value: balanceChartExpanded)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.primary)
            .padding(CardStyle.padding)
            .accessibilityValue(balanceChartExpanded ? "Expanded" : "Collapsed")
            .sensoryFeedback(.impact(weight: .light), trigger: balanceChartExpanded)

            if balanceChartExpanded {
                AccountBalanceChart(store: chartStore)
            }
        }
        .cardBackground()
    }
}

struct AccountItem: View {
    var account: AccountsDatum
    let namespace: Namespace.ID
    /// Fixed card width for horizontal strips (Home). `nil` fills the grid column.
    var fixedWidth: CGFloat?
    @AppStorage(UserDefaultKeys.amountHidden) private var amountHidden = false
    @State private var isPeeking = false

    /// Source/destination pairing key for the zoom transition. Falls back to the
    /// account name so two accounts never share an id if the API omits one.
    private var transitionID: String {
        account.id ?? account.attributes?.name ?? "unknown"
    }

    var body: some View {
        // The card itself is the link's label, so VoiceOver reads the account and the
        // card gets the plain style's press highlight.
        NavigationLink {
            AccountDetail(account: account)
                .navigationTransition(.zoom(sourceID: transitionID, in: namespace))
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    Text(account.attributes?.name ?? "Unknown")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(.tertiary)
                }

                // Tapping opens the account, so a peek comes from the context menu instead
                BalanceText(text: balanceText, tapToPeek: false, isPeeking: isPeeking)
                    .font(.title2)
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .contentTransition(.numericText())
                    .animation(.default, value: account.attributes?.currentBalance)

                // Balances are always current, so no "As of" date; a liability says what
                // kind it is instead
                if let kind = account.attributes?.liabilityType, !kind.isEmpty {
                    Text(kind.capitalized)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(14)
            .frame(width: fixedWidth, alignment: .leading)
            .frame(maxWidth: fixedWidth == nil ? .infinity : nil, alignment: .leading)
            .cardBackground()
            .contentShape(.rect(cornerRadius: CardStyle.cornerRadius, style: .continuous))
            // Applied to the card rather than the link, so the zoom starts from the
            // card's clipped bounds.
            .matchedTransitionSource(id: transitionID, in: namespace) { source in
                source.clipShape(.rect(cornerRadius: CardStyle.cornerRadius, style: .continuous))
            }
        }
        .buttonStyle(.plain)
        .contextMenu {
            if amountHidden {
                Button("Show Balance", systemImage: "eye") { isPeeking = true }
            }
            if let accountID = account.id {
                WebviewButton(url: WebviewPaths.account(accountID))
            }
        }
        .task(id: isPeeking) {
            guard isPeeking else { return }
            try? await Task.sleep(for: BalanceText.peekDuration)
            isPeeking = false
        }
        .onChange(of: amountHidden) { isPeeking = false }
    }

    private var balanceText: String {
        guard let balance = account.balance else { return "—" }
        return formatAmount(
            balance,
            symbol: account.attributes?.currencySymbol,
            decimalPlaces: account.attributes?.currencyDecimalPlaces
        )
    }
}

/// Net worth across every account that counts towards it, one line per currency.
struct NetWorthHeader: View {
    let totals: [NetWorthTotal]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Net Worth")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(totals) { total in
                HStack(spacing: 10) {
                    BalanceText(
                        text: formatAmount(total.amount, symbol: total.symbol, decimalPlaces: total.decimalPlaces)
                    )
                    .font(.largeTitle.weight(.bold))
                    .monospacedDigit()
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .contentTransition(.numericText())
                    .animation(.default, value: total.amount)

                    // One eye hides everything, so further currencies don't repeat it
                    if total.id == totals.first?.id {
                        HideBalancesButton()
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }
}

// #Preview {
//    AccountsView()
// }
