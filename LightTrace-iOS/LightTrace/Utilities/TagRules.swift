import Foundation

/// 标签规范集中在一处，添加页、编辑页和 AI 合并都遵循相同限制。
enum TagRules {
    static let maximumCount = 20
    static let maximumLength = 20

    static func normalized(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(maximumLength))
    }

    static func unique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for value in values {
            guard let tag = normalized(value) else { continue }
            let key = tag.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            guard seen.insert(key).inserted else { continue }
            result.append(tag)
            if result.count == maximumCount { break }
        }
        return result
    }

    static func parse(_ value: String) -> [String] {
        let separators = CharacterSet(charactersIn: "、,，;；\n")
        return unique(value.components(separatedBy: separators))
    }

    static func serialize(_ values: [String]) -> String {
        unique(values).joined(separator: "、")
    }

    static func merging(_ existing: [String], with incoming: [String]) -> [String] {
        unique(existing + incoming)
    }
}
