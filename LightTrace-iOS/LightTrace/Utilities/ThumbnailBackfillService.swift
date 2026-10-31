import Foundation

/// 防止同一件旧作品因多个卡片生命周期同时生成缩略图。
actor ThumbnailBackfillService {
    static let shared = ThumbnailBackfillService()
    private var runningIDs: Set<UUID> = []

    func claim(_ id: UUID) -> Bool {
        runningIDs.insert(id).inserted
    }

    func finish(_ id: UUID) {
        runningIDs.remove(id)
    }
}
