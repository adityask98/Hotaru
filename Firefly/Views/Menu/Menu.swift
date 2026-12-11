import SwiftUI

struct RootView: View {
    @Environment(MenuViewModel.self) private var menuViewModel
    @Environment(PendingDeleteManager.self) private var pendingDeleteManager
    @State private var tokenSettingsValue = TokenSettingsViewModel()
    @State private var tokenSheetShown = false
    /// Whether stored credentials are missing, checked once when the launch check fails,
    /// rather than reading the Keychain on every body evaluation.
    @State private var credentialsMissing = false
    @AppStorage("tabViewLast") private var tabViewLast = 1
    @AppStorage(UserDefaultKeys.minimizeTabBarOnScroll) private var minimizeTabBarOnScroll = true
    /// Off by default: the HIG favours labelled tabs. Icon-only stays available in Settings.
    @AppStorage(UserDefaultKeys.hideTabTitles) private var hideTabTitles = false

    var body: some View {
        @Bindable var menuViewModel = menuViewModel

        TabView(selection: $tabViewLast) {
            Tab(value: 1) {
                HomeView()
            } label: {
                tabLabel("Home", systemImage: "chart.bar.yaxis")
            }
            Tab(value: 2) {
                TransactionsView()
            } label: {
                tabLabel("Transactions", systemImage: "list.bullet")
            }
            Tab(value: 3) {
                AccountsView()
            } label: {
                tabLabel("Accounts", systemImage: "creditcard")
            }
            Tab(value: 4) {
                Settings()
            } label: {
                tabLabel("Settings", systemImage: "gearshape")
            }
            Tab(value: 5, role: .search) {
                SearchPage()
            } label: {
                // Explicit label so "Hide tab titles" applies here too; without one
                // the system supplies its own "Search" title.
                tabLabel("Search", systemImage: "magnifyingglass")
            }
        }
        // Rebuild the tab bar when "Hide tab titles" changes: switching a Tab's label from
        // Label back to a bare Image doesn't clear the title the bar item already has.
        // Resets each tab's navigation state; the selected tab persists via `tabViewLast`.
        .id(hideTabTitles)
        .tabBarMinimizeBehavior(minimizeTabBarOnScroll ? .onScrollDown : .never)
        .sheet(isPresented: $tokenSheetShown) {
            // Only lock the sheet when credentials are genuinely missing — a failed
            // check against a server that's merely unreachable must stay dismissable.
            TokenSettings(requiresCredentials: credentialsMissing)
        }
        .sheet(isPresented: $menuViewModel.transactionSheetShown) {
            TransactionCreate()
        }
        .sheet(isPresented: $menuViewModel.transactionAddSheetShown) {
            TransactionAdd()
        }
        .task {
            do {
                try await tokenSettingsValue.testUserAccessInfo()
            } catch {
                credentialsMissing = Self.storedCredentialsMissing
                tokenSheetShown = true
            }
        }
        .transition(.opacity)
        .ignoresSafeArea(.all)
        .overlay(alignment: .bottom) {
            if let pending = pendingDeleteManager.pending {
                UndoSnackbar(title: pending.title) {
                    pendingDeleteManager.undo()
                }
                .padding(.bottom, 70) // keep clear of the tab bar
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.35), value: pendingDeleteManager.pending)
    }

    /// Icon-only when "Hide tab titles" is on; the title stays as the VoiceOver label.
    @ViewBuilder
    private func tabLabel(_ title: String, systemImage: String) -> some View {
        if hideTabTitles {
            Image(systemName: systemImage)
                .accessibilityLabel(title)
        } else {
            Label(title, systemImage: systemImage)
        }
    }

    private static var storedCredentialsMissing: Bool {
        let token = KeychainHelper.standard.read(
            service: KeychainConsts.accessToken,
            account: KeychainConsts.account,
            type: TokenObject.self
        )?.accessToken ?? ""
        let baseURL = UserDefaults.standard.string(forKey: UserDefaultKeys.baseURLKey) ?? ""
        return token.isEmpty || baseURL.isEmpty
    }
}
