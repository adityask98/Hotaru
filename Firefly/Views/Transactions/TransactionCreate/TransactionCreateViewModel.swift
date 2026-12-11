import Foundation

@MainActor
@Observable
final class DescriptionInputViewModel {
    /// Mirrors the description field. Each change restarts the debounce; once typing
    /// pauses, `debouncedText` catches up and the view fetches suggestions.
    var text = "" {
        didSet { scheduleDebounce() }
    }

    private(set) var debouncedText = ""
    var transactionsAutocomplete: [AutoTransactionElement] = []
    var transactionsAutocompleteEmptyQuery: [AutoTransactionElement] = []

    @ObservationIgnored private var fetchTask: Task<Void, Never>?
    @ObservationIgnored private var debounceTask: Task<Void, Never>?

    init() {
        Task {
            try? await self.performFetch()
        }
    }

    private func scheduleDebounce() {
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.75))
            guard !Task.isCancelled, let self else { return }
            if debouncedText != text {
                debouncedText = text
            }
        }
    }

    func fetch() {
        fetchTask?.cancel()

        if debouncedText.isEmpty {
            return
        }

        fetchTask = Task {
            try? await performFetch()
        }
    }

    func performFetch(onlyForInit: Bool = false) async throws {
        var request = try RequestBuilder(apiURL: AutocompleteApiPaths.transactions)
        request.url?.append(queryItems: [
            URLQueryItem(name: "query", value: String(debouncedText)),
        ])

        let (data, response) = try await AppNetworking.session.data(for: request)

        guard let response = response as? HTTPURLResponse, response.statusCode == 200 else {
            throw AutocompleteError.common
        }

        let result = try JSONDecoder().decode(AutoTransactions.self, from: data)
        if onlyForInit {
            transactionsAutocompleteEmptyQuery = result
        }
        transactionsAutocomplete = result
    }
}
