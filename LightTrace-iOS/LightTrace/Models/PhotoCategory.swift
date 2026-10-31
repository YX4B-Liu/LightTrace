import Foundation

/// 摄影分类。RawValue 会直接保存到 SwiftData，便于未来迁移。
enum PhotoCategory: String, CaseIterable, Identifiable, Codable, Sendable {
    case landscape = "风景"
    case city = "城市"
    case campus = "校园"
    case plant = "植物"
    case architecture = "建筑"
    case travel = "旅行"
    case other = "其他"

    var id: String { rawValue }

    /// 数据库继续保存旧版中文 rawValue，只在界面层按系统语言显示名称。
    var localizedName: String { L10n.text(rawValue) }

    /// Qwen 使用稳定、不依赖界面语言的代码返回分类，避免英文结果无法映射。
    var apiValue: String {
        switch self {
        case .landscape: "landscape"
        case .city: "city"
        case .campus: "campus"
        case .plant: "plant"
        case .architecture: "architecture"
        case .travel: "travel"
        case .other: "other"
        }
    }

    init?(apiValue: String) {
        switch apiValue.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) {
        case "landscape", "风景": self = .landscape
        case "city", "城市": self = .city
        case "campus", "校园": self = .campus
        case "plant", "植物": self = .plant
        case "architecture", "建筑": self = .architecture
        case "travel", "旅行": self = .travel
        case "other", "其他": self = .other
        default: return nil
        }
    }

    var symbolName: String {
        switch self {
        case .landscape: "mountain.2"
        case .city: "building.2"
        case .campus: "graduationcap"
        case .plant: "leaf"
        case .architecture: "building.columns"
        case .travel: "airplane"
        case .other: "camera"
        }
    }
}

/// 首页筛选额外包含“全部”，但不写入数据库。
enum CategoryFilter: String, CaseIterable, Identifiable {
    case all = "全部"
    case landscape = "风景"
    case city = "城市"
    case campus = "校园"
    case plant = "植物"
    case architecture = "建筑"
    case travel = "旅行"
    case other = "其他"

    var id: String { rawValue }

    var localizedName: String { L10n.text(rawValue) }
}
