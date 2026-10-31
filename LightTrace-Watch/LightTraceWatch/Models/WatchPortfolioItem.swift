import Foundation

/// Watch 端独立保存的小型作品快照；不包含原图或摄影故事。
struct WatchPortfolioItem: Codable, Identifiable, Hashable {
    let id: UUID
    let title: String
    let locationName: String
    let shootingDate: Date
    let category: String
    var isFavorite: Bool
    let rating: Int
    let thumbnailData: Data?
}

struct WatchPortfolioSnapshot: Codable {
    let updatedAt: Date
    let works: [WatchPortfolioItem]
}
