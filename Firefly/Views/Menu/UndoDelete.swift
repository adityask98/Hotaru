import SwiftUI

// MARK: - PendingDeleteManager

/// Handles transaction deletion with an undo window.
///
/// Deletes are not sent to the server immediately. Instead they are scheduled,
/// a snackbar with an Undo button is shown (see `UndoSnackbar`), and the actual
/// DELETE request is only performed once the timeout elapses. Undoing cancels
/// the request before it is ever sent, so nothing needs to be re-created.
///
/// The timeout is configurable in Settings (`UserDefaultKeys.undoTimeoutSeconds`).
@MainActor
@Observable
final class PendingDeleteManager {
    struct PendingDelete: Identifiable, Equatable {
        let id: String
        let title: String
    }

    /// The delete currently awaiting its timeout (drives the snackbar).
    private(set) var pending: PendingDelete?

    /// IDs hidden from transaction lists: pending deletes plus already-committed
    /// deletes that the server-backed lists haven't refreshed away yet.
    private(set) var hiddenIDs: Set<String> = []

    @ObservationIgnored private var countdownTask: Task<Void, Never>?

    static let defaultTimeoutSeconds = 5

    var timeoutSeconds: Int {
        let stored = UserDefaults.standard.integer(forKey: UserDefaultKeys.undoTimeoutSeconds)
        return stored > 0 ? stored : Self.defaultTimeoutSeconds
    }

    /// Schedules a transaction for deletion after the undo timeout.
    /// If another delete is already pending, it is committed immediately.
    func scheduleDelete(id: String, title: String) {
        commitNow()

        // Animated so the row collapses out of whichever list shows it
        withAnimation(.snappy) {
            pending = PendingDelete(id: id, title: title)
            hiddenIDs.insert(id)
        }

        countdownTask = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: .seconds(self.timeoutSeconds))
            guard !Task.isCancelled else { return }
            self.commitNow()
        }
    }

    /// Cancels the pending delete and restores the row.
    func undo() {
        countdownTask?.cancel()
        countdownTask = nil
        withAnimation(.snappy) {
            if let pending {
                hiddenIDs.remove(pending.id)
            }
            pending = nil
        }
    }

    /// Commits the pending delete immediately, skipping the remaining timeout.
    /// Called on app backgrounding so a scheduled delete is not lost.
    func commitNow() {
        countdownTask?.cancel()
        countdownTask = nil
        guard let item = pending else { return }
        pending = nil

        Task {
            do {
                try await deleteTransaction(transactionID: item.id)
                // Keep the ID hidden; lists refresh from the server via this notification.
                NotificationCenter.default.post(
                    name: AppNotifications.transactionDeleted, object: nil
                )
            } catch {
                // Restore the row and surface the failure as a toast.
                _ = withAnimation(.snappy) {
                    hiddenIDs.remove(item.id)
                }
                NotificationCenter.default.post(
                    name: AppNotifications.operationFailed, object: nil,
                    userInfo: ["message": "Failed to delete \"\(item.title)\""]
                )
                AppLog.networkError("Failed to delete transaction", error)
            }
        }
    }
}

// MARK: - UndoSnackbar

/// Content of the tab bar's bottom accessory while a delete is pending, offering Undo.
///
/// The accessory supplies its own Liquid Glass platter, so this is just the content. When the
/// tab bar minimizes the accessory goes inline, where the shorter "Deleted" label fits better.
struct UndoSnackbar: View {
    let title: String
    let onUndo: () -> Void

    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "trash")
                .foregroundStyle(.red)
            Group {
                if placement == .inline {
                    Text("Deleted")
                } else {
                    Text("Deleted \"\(title)\"")
                }
            }
            .font(.subheadline)
            .lineLimit(1)
            Spacer(minLength: 8)
            Button("Undo") {
                onUndo()
            }
            .font(.subheadline.weight(.semibold))
            .accessibilityLabel("Undo delete of \(title)")
        }
        .padding(.horizontal, 16)
    }
}
