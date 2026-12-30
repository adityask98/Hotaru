import SwiftUI

/// Settings-app style row label: a white glyph on a coloured rounded tile, so every row's text
/// starts at the same x-position regardless of the symbol's width.
private struct SettingsLabel: View {
    let title: LocalizedStringKey
    let systemImage: String
    let color: Color

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: systemImage)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(color, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
    }
}

struct Settings: View {
    @State private var settings = SettingsViewModel()
    @State private var showTokenSheet = false
    @AppStorage(UserDefaultKeys.webviewsInline) private var webviewsInline = false
    @AppStorage(UserDefaultKeys.undoTimeoutSeconds) private var undoTimeoutSeconds =
        PendingDeleteManager.defaultTimeoutSeconds
    @AppStorage(UserDefaultKeys.paginationEnabled) private var paginationEnabled = true
    @AppStorage(UserDefaultKeys.attachLocationToTransactions) private var attachLocation = true
    @AppStorage(UserDefaultKeys.writeLocationToNotes) private var writeLocationToNotes = false
    @AppStorage(UserDefaultKeys.minimizeTabBarOnScroll) private var minimizeTabBarOnScroll = true
    @AppStorage(UserDefaultKeys.hideTabTitles) private var hideTabTitles = false
    @AppStorage(UserDefaultKeys.hideBalancesOnOpen) private var hideBalancesOnOpen = false

    var body: some View {
        NavigationStack {
            List {
                Section("Appearance") {
                    NavigationLink(destination: ThemeView()) {
                        SettingsLabel(title: "Theme", systemImage: "paintpalette.fill", color: .pink)
                    }
                    NavigationLink(destination: TransactionDisplaySettings()) {
                        SettingsLabel(title: "Transaction Display", systemImage: "slider.horizontal.3", color: .indigo)
                    }
                    Toggle(isOn: $minimizeTabBarOnScroll) {
                        SettingsLabel(title: "Minimize tab bar on scroll", systemImage: "dock.rectangle", color: .teal)
                    }
                    Toggle(isOn: $hideTabTitles) {
                        SettingsLabel(title: "Hide tab titles", systemImage: "textformat", color: .teal)
                    }
                }

                Section {
                    Toggle(isOn: $hideBalancesOnOpen) {
                        SettingsLabel(title: "Hide balances on open", systemImage: "eye.slash.fill", color: .indigo)
                    }
                } header: {
                    Text("Privacy")
                } footer: {
                    Text("""
                    Hides balances every time you open Hotaru, until you tap the eye on Home or \
                    Accounts. The app switcher never shows balances.
                    """)
                }

                Section {
                    Toggle(isOn: $webviewsInline) {
                        SettingsLabel(title: "Open Webviews inline", systemImage: "safari.fill", color: .blue)
                    }
                    Toggle(isOn: $paginationEnabled) {
                        SettingsLabel(title: "Load more on scroll", systemImage: "arrow.down.circle.fill", color: .blue)
                    }
                    Picker(selection: $undoTimeoutSeconds) {
                        Text("3 seconds").tag(3)
                        Text("5 seconds").tag(5)
                        Text("10 seconds").tag(10)
                        Text("15 seconds").tag(15)
                    } label: {
                        SettingsLabel(title: "Undo timeout", systemImage: "arrow.uturn.backward", color: .gray)
                    }
                } header: {
                    Text("General")
                } footer: {
                    Text("""
                    Some self-hosted Firefly III servers report the wrong web address (http instead \
                    of https) when the app asks for more transactions, which can make "load more" \
                    fail with an authentication error. Turn off "Load more on scroll" to only load a \
                    single page until your server's reverse proxy configuration is fixed.
                    """)
                }

                Section {
                    Toggle(isOn: $attachLocation) {
                        SettingsLabel(title: "Attach location", systemImage: "location.fill", color: .blue)
                    }
                } header: {
                    Text("Location (beta)")
                } footer: {
                    Text("""
                    Records where you are when you create a transaction, so it can be shown on a \
                    map later. The location is saved in Firefly III itself, so the web interface \
                    shows it on the transaction's map too.
                    """)
                }

                Section {
                    Toggle(isOn: $writeLocationToNotes) {
                        SettingsLabel(title: "Also save location in notes", systemImage: "note.text", color: .orange)
                    }
                    .disabled(!attachLocation)
                    NavigationLink(destination: LocationMigrationView()) {
                        SettingsLabel(
                            title: "Move locations out of notes",
                            systemImage: "tray.and.arrow.up.fill",
                            color: .gray
                        )
                    }
                } footer: {
                    Text("""
                    Writes the location as an extra line at the end of the transaction's notes. \
                    Hotaru hides that line, but the web interface and other apps show it as plain \
                    text. Turn this on if your server runs Firefly III older than 6.7.0: those \
                    versions drop a location when a transaction is edited, and the notes line \
                    keeps it safe. Transactions that already have the line always show their \
                    location.
                    """)
                }

                Section {
                    Button {
                        showTokenSheet = true
                    } label: {
                        SettingsLabel(title: "Credentials", systemImage: "key.horizontal.fill", color: .yellow)
                            // `.primary` alone would resolve against the button's accent tint
                                .foregroundStyle(Color.primary)
                    }
                    Button {
                        Task { await settings.exportAllTransactions() }
                    } label: {
                        HStack {
                            SettingsLabel(
                                title: "Export all transactions",
                                systemImage: "square.and.arrow.up.fill",
                                color: .green
                            )
                            Spacer()
                            if settings.isExportingTransactions {
                                ProgressView()
                            }
                        }
                        .foregroundStyle(Color.primary)
                        .contentShape(Rectangle())
                    }
                    .disabled(settings.isExportingTransactions)
                    NavigationLink(destination: SystemAbout()) {
                        SettingsLabel(title: "About", systemImage: "info.circle.fill", color: .gray)
                    }
                } footer: {
                    Text("""
                    "Export all transactions" downloads every transaction as a CSV file, the same \
                    file as in the Firefly III web interface.
                    """)
                }
            }
            .navigationTitle("Settings")
            .transactionNavigationDestination()
            .navigationBarTitleDisplayMode(.large)
            .sheet(isPresented: $showTokenSheet) {
                TokenSettings()
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(24)
                    .presentationBackgroundInteraction(.enabled(upThrough: .medium))
            }
            .sheet(item: $settings.exportedTransactions) { file in
                ActivityView(items: [file.url])
                    .presentationDetents([.medium, .large])
                    .ignoresSafeArea()
            }
            .alert("Couldn't export transactions", item: $settings.exportErrorMessage) { _ in
                Button("OK", role: .cancel) {}
            } message: { message in
                Text(message)
            }
        }
        .transactionNavigationScope()
    }
}

/// The system share sheet for an already-downloaded file. `ShareLink` needs its item before it's
/// tapped, but the export file only exists once the download finishes, so this is presented after.
private struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context _: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_: UIActivityViewController, context _: Context) {}
}

#Preview {
    Settings()
}
