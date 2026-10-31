import Foundation
import Observation

/// 首页展示规则集中在 ViewModel，View 只负责绘制结果。
@Observable
final class GalleryViewModel {
    private enum DefaultsKey {
        static let sortOption = "gallery.sort.option"
        static let sortDirection = "gallery.sort.direction"
    }

    var searchText = ""
    private(set) var committedSearchText = ""
    var category: CategoryFilter = .all
    var favoritesOnly = false
    var fourStarsOnly = false
    var selectedTag: String?
    var shootingYear: Int?
    var sortOption: GallerySortOption {
        didSet { UserDefaults.standard.set(sortOption.rawValue, forKey: DefaultsKey.sortOption) }
    }
    var sortDirection: GallerySortDirection {
        didSet { UserDefaults.standard.set(sortDirection.rawValue, forKey: DefaultsKey.sortDirection) }
    }

    init() {
        let defaults = UserDefaults.standard
        let savedOption = defaults.string(forKey: DefaultsKey.sortOption)
            .flatMap(GallerySortOption.init(rawValue:)) ?? .addedDate
        sortOption = savedOption
        sortDirection = defaults.string(forKey: DefaultsKey.sortDirection)
            .flatMap(GallerySortDirection.init(rawValue:)) ?? savedOption.defaultDirection
    }

    var hasActiveFilters: Bool {
        category != .all || favoritesOnly || fourStarsOnly || selectedTag != nil || shootingYear != nil
    }

    var activeFilterCount: Int {
        [category != .all, favoritesOnly, fourStarsOnly, selectedTag != nil, shootingYear != nil]
            .filter { $0 }.count
    }

    var trimmedSearchText: String {
        committedSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var selectionSignature: String {
        "\(committedSearchText)|\(category.rawValue)|\(favoritesOnly)|\(fourStarsOnly)|\(selectedTag ?? "")|\(shootingYear.map(String.init) ?? "")|\(sortOption.rawValue)|\(sortDirection.rawValue)"
    }

    func commitSearchText() {
        committedSearchText = searchText
    }

    func results(from works: [PhotoWork]) -> [PhotoWork] {
        let query = SearchNormalizer.normalized(committedSearchText)
        let calendar = Calendar.current

        let filtered = works.filter { work in
            guard category == .all || work.category == category.rawValue else { return false }
            guard !favoritesOnly || work.favoriteValue else { return false }
            guard !fourStarsOnly || work.ratingValue >= 4 else { return false }
            guard selectedTag == nil || work.tagList.contains(where: {
                SearchNormalizer.normalized($0) == SearchNormalizer.normalized(selectedTag ?? "")
            }) else { return false }
            guard shootingYear == nil || calendar.component(.year, from: work.shootingDate) == shootingYear else { return false }
            guard !query.isEmpty else { return true }

            let fields: [String?] = [
                work.title, work.locationName, work.story, work.category, work.tags,
                work.aiDescription, work.aiDescriptionChinese, work.aiDescriptionEnglish,
                work.cameraMake, work.cameraModel, work.lensModel
            ]
            return fields.contains { SearchNormalizer.contains($0, query: query) }
        }

        let isAscending = sortDirection == .ascending
        return filtered.sorted { lhs, rhs in
            switch sortOption {
            case .shootingDate:
                if lhs.shootingDate == rhs.shootingDate {
                    return isAscending ? lhs.createdAt < rhs.createdAt : lhs.createdAt > rhs.createdAt
                }
                return isAscending ? lhs.shootingDate < rhs.shootingDate : lhs.shootingDate > rhs.shootingDate
            case .addedDate:
                return isAscending ? lhs.createdAt < rhs.createdAt : lhs.createdAt > rhs.createdAt
            case .rating:
                if lhs.ratingValue == rhs.ratingValue {
                    return isAscending ? lhs.createdAt < rhs.createdAt : lhs.createdAt > rhs.createdAt
                }
                return isAscending ? lhs.ratingValue < rhs.ratingValue : lhs.ratingValue > rhs.ratingValue
            case .title:
                let comparison = lhs.displayTitle.localizedStandardCompare(rhs.displayTitle)
                if comparison == .orderedSame {
                    return isAscending ? lhs.createdAt < rhs.createdAt : lhs.createdAt > rhs.createdAt
                }
                return isAscending ? comparison == .orderedAscending : comparison == .orderedDescending
            }
        }
    }

    /// 首页重复点击当前依据时切换方向；选择新依据时采用常用默认方向。
    func selectSortOption(_ option: GallerySortOption) {
        if option == sortOption {
            sortDirection.toggle()
        } else {
            sortOption = option
            sortDirection = option.defaultDirection
        }
    }

    /// 筛选页使用独立 Picker，因此切换依据时不把重复选择解释成方向切换。
    func setSortOption(_ option: GallerySortOption) {
        guard option != sortOption else { return }
        sortOption = option
        sortDirection = option.defaultDirection
    }

    func resetFilters() {
        category = .all
        favoritesOnly = false
        fourStarsOnly = false
        selectedTag = nil
        shootingYear = nil
        sortOption = .addedDate
        sortDirection = .descending
    }
}
