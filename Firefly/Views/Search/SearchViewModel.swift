import Foundation

@MainActor
@Observable
final class SearchViewModel {
    /// Bound to the search field. Each change restarts the debounce; once typing
    /// pauses, `searchDebouncedText` catches up and the view runs the search.
    var searchText = "" {
        didSet { scheduleDebounce() }
    }

    private(set) var searchDebouncedText = ""
    var searchResults: Transactions?
    var isLoading = false
    var errorMessage: String?

    @ObservationIgnored private var searchTask: Task<Void, Never>?
    @ObservationIgnored private var debounceTask: Task<Void, Never>?

    /// True from the first keystroke until that text's results arrive, so the debounce
    /// pause counts as searching too.
    var isSearching: Bool {
        !searchText.isEmpty && (searchText != searchDebouncedText || isLoading)
    }

    private func scheduleDebounce() {
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.75))
            guard !Task.isCancelled, let self else { return }
            if searchDebouncedText != searchText {
                searchDebouncedText = searchText
                // Started here rather than from the view, so there's no frame where the
                // debounce has finished but the search hasn't begun
                search()
            }
        }
    }

    func search() {
        errorMessage = nil
        searchTask?.cancel()

        if searchDebouncedText.isEmpty {
            searchResults = nil
            isLoading = false
            return
        }

        isLoading = true

        searchTask = Task {
            do {
                try await performSearch()
                if Task.isCancelled {
                    return
                }
            } catch {
                if Task.isCancelled {
                    return
                }
                errorMessage = "Search failed: \(error.localizedDescription)"
                isLoading = false
            }
        }
    }

    func performSearch() async throws {
        var request = try RequestBuilder(apiURL: ApiPaths.searchTransactions)
        request.url?.append(queryItems: [
            URLQueryItem(name: "query", value: String(searchDebouncedText)),
        ])

        let (data, response) = try await AppNetworking.session.data(for: request)

        guard let response = response as? HTTPURLResponse, response.statusCode == 200 else {
            throw TransactionsModelError.invalidResponse(statusCode: (response as? HTTPURLResponse)?.statusCode)
        }

        let result = try JSONDecoder().decode(Transactions.self, from: data)
        searchResults = result
        isLoading = false
    }
}
