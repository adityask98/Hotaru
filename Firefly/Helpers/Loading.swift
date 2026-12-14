import SwiftUI

struct LoadingSpinner: View {
    var body: some View {
        Spacer()
        HStack(alignment: .center) {
            Spacer()
            ProgressView()
            Spacer()
        }
        Spacer()
    }
}

/// Shared empty state for lists with no content, in the system's
/// `ContentUnavailableView` style.
struct EmptyStateView: View {
    var icon = "tray"
    var message: String

    var body: some View {
        ContentUnavailableView(message, systemImage: icon)
    }
}

/// Shared error state with a retry button, in the system's `ContentUnavailableView` style.
struct ErrorStateView: View {
    var message: String
    let onRetry: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Couldn't Load", systemImage: "exclamationmark.triangle")
        } description: {
            Text(message)
        } actions: {
            Button("Try Again", action: onRetry)
                .buttonStyle(.bordered)
        }
    }
}

#Preview {
    LoadingSpinner()
}

#Preview("Error") {
    ErrorStateView(message: "Couldn't load transactions.", onRetry: {})
}
