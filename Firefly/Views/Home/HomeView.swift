import SwiftUI

/// The dashboard (the app's first tab). One period selection drives every section:
/// the summary card, budget bars and the category chart all read the same range.
struct HomeView: View {
    @State private var viewModel = HomeViewModel()
    @State private var insightStore = CategoriesInsightStore()
    @Environment(MenuViewModel.self) private var menuViewModel

    @AppStorage("homeDashboardPeriod") private var selectedPeriod: TimePeriod = .currentMonth
    @State private var customStartDate = Calendar.current.date(
        byAdding: .day, value: -30, to: Date()
    ) ?? Date()
    @State private var customEndDate = Date()
    @State private var refreshTrigger = UUID()

    private var range: HomeDateRange {
        selectedPeriod.resolve(customStart: customStartDate, customEnd: customEndDate)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if selectedPeriod == .custom {
                        customRangeCard
                    }

                    HomeSummaryCard(
                        state: viewModel.summary,
                        primaryCurrencyCode: viewModel.primaryCurrencyCode,
                        onRetry: reload
                    )

                    HomeAccountsStrip(state: viewModel.accounts, onRetry: reload)

                    HomeBudgetProgress(state: viewModel.budgets, onRetry: reload)

                    categoriesSection

                    HomeRecentTransactions(state: viewModel.recentTransactions, onRetry: reload)
                }
                .padding(.top, 4)
            }
            // Keeps the last section clear of the floating add button
            .contentMargins(.bottom, 96, for: .scrollContent)
            .groupedPageBackground()
            // On the root screen rather than the stack, so it doesn't follow pushed screens
            .overlay(alignment: .bottomTrailing) {
                FloatingButton(action: {
                    menuViewModel.openTransactionSheet()
                })
            }
            .refreshable {
                await refreshAll()
            }
            // The title is the period every section below is scoped to; tapping it changes it
            .navigationTitle(Text(selectedPeriod.title))
            .navigationSubtitle(range.label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarTitleMenu {
                Picker("Period", selection: $selectedPeriod) {
                    ForEach(TimePeriod.allCases) { period in
                        Text(period.title).tag(period)
                    }
                }
            }
            .transactionNavigationDestination()
            // Re-runs whenever the selected period resolves to a different range
            .task(id: range.key) {
                await viewModel.load(range: range)
            }
            .onReceive(
                NotificationCenter.default.publisher(for: AppNotifications.transactionCreated)
            ) { _ in
                Task { await refreshAll() }
            }
            .onReceive(
                NotificationCenter.default.publisher(for: AppNotifications.transactionUpdated)
            ) { _ in
                Task { await refreshAll() }
            }
            .onReceive(
                NotificationCenter.default.publisher(for: AppNotifications.transactionDeleted)
            ) { _ in
                Task { await refreshAll() }
            }
        }
        .transactionNavigationScope()
    }

    private var customRangeCard: some View {
        HomeCard(padding: 14) {
            VStack(spacing: 10) {
                DatePicker("Start", selection: $customStartDate, displayedComponents: .date)
                DatePicker("End", selection: $customEndDate, displayedComponents: .date)
            }
            .datePickerStyle(.compact)
        }
    }

    private var categoriesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HomeSectionHeader(title: "Spending by Category") {
                NavigationLink("See all") {
                    CategoriesView()
                }
            }
            HomeCard {
                CategoriesBarChart(
                    startDate: range.start,
                    endDate: range.end,
                    insightStore: insightStore,
                    refreshTrigger: refreshTrigger
                )
            }
        }
    }

    private func reload() {
        Task { await viewModel.load(range: range, force: true) }
    }

    private func refreshAll() async {
        insightStore.invalidate()
        refreshTrigger = UUID()
        await viewModel.load(range: range, force: true)
    }
}
