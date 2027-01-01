import AppIntents
import SwiftUI

/// The card Siri and Shortcuts show after `AddTransactionIntent`, with an Undo button.
///
/// The system can run `perform()` again at any time to redraw the card (it does after Undo is
/// tapped), so it only reads: whether the transaction still exists is asked of the server.
struct TransactionCardIntent: SnippetIntent {
    static let title: LocalizedStringResource = "Transaction Card"
    static let isDiscoverable = false

    /// Nil when the server's reply didn't say; the card then has no Undo.
    @Parameter(title: "Transaction ID") var transactionID: String?
    @Parameter(title: "Description") var transactionDescription: String
    @Parameter(title: "Amount") var formattedAmount: String
    @Parameter(title: "Account") var accountName: String
    @Parameter(title: "Category") var categoryName: String?
    @Parameter(title: "Budget") var budgetName: String?

    init() {}

    init(
        transactionID: String?, description: String, formattedAmount: String,
        accountName: String, categoryName: String?, budgetName: String?
    ) {
        self.transactionID = transactionID
        transactionDescription = description
        self.formattedAmount = formattedAmount
        self.accountName = accountName
        self.categoryName = categoryName
        self.budgetName = budgetName
    }

    func perform() async throws -> some IntentResult & ShowsSnippetView {
        let isRemoved = await isRemoved()
        return .result(
            view: TransactionCard(
                transactionID: transactionID,
                description: transactionDescription,
                formattedAmount: formattedAmount,
                accountName: accountName,
                categoryName: categoryName,
                budgetName: budgetName,
                isRemoved: isRemoved
            )
        )
    }

    /// Only a definite "not found" counts; a failed check leaves the card as it was.
    private func isRemoved() async -> Bool {
        guard let transactionID else { return false }
        do {
            _ = try await fetchTransactionGroup(id: transactionID)
            return false
        } catch TransactionsModelError.invalidResponse(statusCode: 404) {
            return true
        } catch {
            return false
        }
    }
}

/// The card's Undo button. The system redraws the card once this finishes.
struct UndoAddTransactionIntent: AppIntent {
    static let title: LocalizedStringResource = "Undo Add Transaction"
    static let isDiscoverable = false
    static let supportedModes: IntentModes = .background

    @Parameter(title: "Transaction ID") var transactionID: String

    init() {}

    init(transactionID: String) {
        self.transactionID = transactionID
    }

    func perform() async throws -> some IntentResult {
        do {
            try await AddedTransactionUndo.shared.remove(id: transactionID)
        } catch {
            throw AddTransactionIntentError.undoFailed
        }
        return .result()
    }
}

// MARK: - Undo

/// Removes a transaction that `AddTransactionIntent` created.
@MainActor
final class AddedTransactionUndo {
    static let shared = AddedTransactionUndo()

    func remove(id: String) async throws {
        do {
            try await deleteTransaction(transactionID: id)
        } catch TransactionPostError.rejected(_, statusCode: 404) {
            // Already gone, which is what was asked for
        }
        NotificationCenter.default.post(name: AppNotifications.transactionDeleted, object: nil)
    }

    /// For the system's own undo, whose handler can't wait for the server. Asks for background
    /// time, since the app usually isn't open then and could be suspended mid-request.
    func removeInBackground(id: String, title: String) {
        let removal = Task {
            do {
                try await remove(id: id)
                TransactionCardIntent.reload()
            } catch {
                AppLog.networkError("Failed to undo added transaction", error)
                NotificationCenter.default.post(
                    name: AppNotifications.operationFailed, object: nil,
                    userInfo: ["message": String(localized: "Failed to delete \"\(title)\"")]
                )
            }
        }
        // Cancelling ends the request, and with it the background task below
        let backgroundTask = UIApplication.shared.beginBackgroundTask { removal.cancel() }
        Task {
            await removal.value
            UIApplication.shared.endBackgroundTask(backgroundTask)
        }
    }
}

// MARK: - Card

private struct TransactionCard: View {
    let transactionID: String?
    let description: String
    let formattedAmount: String
    let accountName: String
    let categoryName: String?
    let budgetName: String?
    let isRemoved: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label {
                Text(isRemoved ? "Transaction Removed" : "Transaction Added")
                    .foregroundStyle(.secondary)
            } icon: {
                Image(systemName: isRemoved ? "minus.circle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(isRemoved ? Color.secondary : Color.green)
            }
            .font(.subheadline)

            VStack(alignment: .leading, spacing: 2) {
                Text(description)
                    .font(.headline)
                Text(formattedAmount)
                    .font(.title.weight(.semibold))
                    .monospacedDigit()
            }
            .strikethrough(isRemoved)
            .foregroundStyle(isRemoved ? .secondary : .primary)
            .accessibilityElement(children: .combine)

            VStack(spacing: 6) {
                LabeledContent("Account", value: accountName)
                if let categoryName {
                    LabeledContent("Category", value: categoryName)
                }
                if let budgetName {
                    LabeledContent("Budget", value: budgetName)
                }
            }
            .font(.subheadline)

            if let transactionID, !isRemoved {
                Button(intent: UndoAddTransactionIntent(transactionID: transactionID)) {
                    Label("Undo", systemImage: "arrow.uturn.backward")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
    }
}

#Preview("Added") {
    TransactionCard(
        transactionID: "1", description: "Coffee", formattedAmount: "¥480", accountName: "Wallet",
        categoryName: "Eating out", budgetName: "Food", isRemoved: false
    )
}

#Preview("Removed") {
    TransactionCard(
        transactionID: "1", description: "Coffee", formattedAmount: "¥480", accountName: "Wallet",
        categoryName: nil, budgetName: nil, isRemoved: true
    )
}
