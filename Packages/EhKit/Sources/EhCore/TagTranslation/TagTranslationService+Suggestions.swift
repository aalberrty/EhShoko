import EhDatabase
import EhModels
import Foundation

extension TagTranslationService {
    /// Ranked tag suggestions for the search text being typed (legacy `TagTranslationHandler`),
    /// computed off the main actor. Cancel the calling task when the text changes.
    ///
    /// Each keyword is looked up with the database's contains-search instead of scanning every
    /// translation, then ranked with legacy's weights. Results match legacy whenever a keyword
    /// matches at most `TagSuggestionEngine.candidateLimit` rows; beyond that only the rows the
    /// database ranks first (prefix matches, then shorter tags) are weighed.
    ///
    /// Show `TagSuggestionEngine.normalizedSearchText(text)` in the search field, as legacy did.
    public func suggestions(for text: String) async -> [TagSuggestion] {
        guard !translations.isEmpty, let database = try? await database() else { return [] }
        return await Self.suggestions(for: text, database: database)
    }

    @concurrent
    nonisolated static func suggestions(for text: String, database: AppDatabase) async -> [TagSuggestion] {
        var result = [TagSuggestion]()
        var seen = Set<String>()
        for keyword in TagSuggestionEngine.keywords(of: TagSuggestionEngine.normalizedSearchText(text)) {
            guard !Task.isCancelled else { return [] }
            let (namespace, term) = TagSuggestionEngine.namespaceAndTerm(of: keyword)
            let suggestions: [TagSuggestion]
            do {
                if let namespace, term.isEmpty {
                    // Legacy listed the whole namespace in dictionary (random) order.
                    let candidates = try await database.tagTranslations(
                        in: namespace, limit: TagSuggestionEngine.candidateLimit
                    )
                    suggestions = TagSuggestionEngine.namespaceOnly(
                        candidates.map(\.translation), originalKeyword: keyword
                    )
                } else {
                    let candidates = try await database.searchTagTranslations(
                        matching: term, limit: TagSuggestionEngine.candidateLimit
                    )
                    suggestions = TagSuggestionEngine.ranked(
                        candidates.map(\.translation), term: term, originalKeyword: keyword, namespace: namespace
                    )
                }
            } catch {
                return []
            }
            TagSuggestionEngine.merge(suggestions, into: &result, seen: &seen)
        }
        return result
    }
}
