import Combine
import SwiftUI

/// Centralized notification constants for the app
/// Add new notifications here to keep them organized
enum AppNotifications {
    // Transaction notifications
    static let transactionDeleted = Notification.Name("transactionDeleted")
    static let transactionCreated = Notification.Name("transactionCreated")
    static let transactionUpdated = Notification.Name("transactionUpdated")

    /// Generic failure notification; AlertViewModel shows userInfo["message"] as a warning toast
    static let operationFailed = Notification.Name("operationFailed")

    // Safari notifications (defined in SafariHelper.swift)
    // - SafariErrorNotification
    // - SafariSuccessNotification
}

extension View {
    /// Runs `action` whenever a transaction is created, updated or deleted anywhere in the app,
    /// so a screen showing transactions can reload them.
    func onTransactionsChanged(perform action: @escaping () async -> Void) -> some View {
        let center = NotificationCenter.default
        return onReceive(
            center.publisher(for: AppNotifications.transactionCreated)
                .merge(
                    with: center.publisher(for: AppNotifications.transactionUpdated),
                    center.publisher(for: AppNotifications.transactionDeleted)
                )
        ) { _ in
            Task { await action() }
        }
    }
}
