import Foundation

/// 手表端保存的作品信息。字段必须与 iPhone 端 `WatchManifestItem` 一一对应。
/// 图片不再随清单传输，而是以原图文件单独发送（见 `WatchPortfolioStore`）。
struct WatchPortfolioItem: Codable, Identifiable, Hashable {
    let id: UUID
    let title: String
    let locationName: String
    let shootingDate: Date
    let category: String
    var isFavorite: Bool
    let rating: Int
}

struct WatchManifest: Codable {
    let updatedAt: Date
    let works: [WatchPortfolioItem]
}
