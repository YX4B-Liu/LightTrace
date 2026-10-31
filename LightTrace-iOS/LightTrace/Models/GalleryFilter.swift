import Foundation

/// 排序依据与升降方向分开保存，菜单不再重复展示同类选项。
enum GallerySortOption: String, CaseIterable, Identifiable {
    case shootingDate
    case addedDate
    case rating
    case title

    var id: String { rawValue }

    var localizedName: String {
        switch self {
        case .shootingDate: L10n.text("拍摄时间")
        case .addedDate: L10n.text("导入时间")
        case .rating: L10n.text("评分")
        case .title: L10n.text("标题")
        }
    }

    /// 切换到新的排序依据时使用符合直觉的默认方向。
    var defaultDirection: GallerySortDirection {
        switch self {
        case .shootingDate, .addedDate, .rating: .descending
        case .title: .ascending
        }
    }
}

enum GallerySortDirection: String, CaseIterable, Identifiable {
    case ascending
    case descending

    var id: String { rawValue }
    var localizedName: String { L10n.text(self == .ascending ? "升序" : "降序") }
    var symbolName: String { self == .ascending ? "arrow.up" : "arrow.down" }

    mutating func toggle() {
        self = self == .ascending ? .descending : .ascending
    }
}
