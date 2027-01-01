import Foundation

// MARK: - AutoCategoryElement

struct AutoCategoryElement: Codable {
    let id, name: String?
}

typealias AutoCategory = [AutoCategoryElement]

func fetchCategoriesAutocomplete() async throws -> AutoCategory {
    try await fetchAutocomplete(for: "\(AutocompleteApiPaths.categories)?limit=\(autocompleteListLimit)")
}
