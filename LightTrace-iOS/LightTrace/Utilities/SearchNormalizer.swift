import Foundation

enum SearchNormalizer {
    static func normalized(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
    }

    static func contains(_ field: String?, query: String) -> Bool {
        guard !query.isEmpty, let field else { return false }
        return normalized(field).contains(query)
    }
}
