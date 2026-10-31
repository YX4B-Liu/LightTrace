import Foundation

#if os(iOS) && !targetEnvironment(macCatalyst)
import SwiftData
import WatchConnectivity

/// 仅向 Apple Watch 发送轻量作品快照：小缩略图与阅读所需的信息。
/// 原图、故事、AI 结果与 EXIF 均留在 iPhone，避免占用手表空间和电量。
@MainActor
final class WatchPortfolioSync: NSObject, WCSessionDelegate {
    static let shared = WatchPortfolioSync()

    private weak var modelContainer: ModelContainer?
    private var pendingSnapshot: Data?

    private override init() { super.init() }

    func start(with modelContainer: ModelContainer) {
        self.modelContainer = modelContainer
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    /// 每次作品集合发生可见变化后调用。applicationContext 会自动合并旧更新，
    /// 因而批量导入时不会持续堆积传输任务。
    func updateSnapshot(works: [PhotoWork]) {
        guard WCSession.isSupported() else { return }
        let snapshot = WatchPortfolioSnapshot.make(from: works)
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        pendingSnapshot = data
        sendPendingSnapshotIfPossible()
    }

    private func sendPendingSnapshotIfPossible() {
        guard let pendingSnapshot, WCSession.default.activationState == .activated else { return }
        do {
            try WCSession.default.updateApplicationContext(["portfolioSnapshot": pendingSnapshot])
            self.pendingSnapshot = nil
        } catch {
            // 系统将在下次激活或前台同步时重试；不打扰作品浏览流程。
        }
    }

    private func applyFavoriteChange(id: UUID, isFavorite: Bool) {
        guard let modelContainer else { return }
        let context = ModelContext(modelContainer)
        let descriptor = FetchDescriptor<PhotoWork>(predicate: #Predicate { $0.id == id })
        guard let work = try? context.fetch(descriptor).first else { return }
        work.favoriteValue = isFavorite
        try? context.save()

        let allWorks = (try? context.fetch(FetchDescriptor<PhotoWork>())) ?? []
        updateSnapshot(works: allWorks)
    }

    // MARK: WCSessionDelegate

    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        Task { @MainActor [weak self] in self?.sendPendingSnapshotIfPossible() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        // 换配对手表后必须重新激活，否则后续快照不再送达。
        session.activate()
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {}

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let identifier = message["favoriteWorkID"] as? String,
              let id = UUID(uuidString: identifier),
              let isFavorite = message["isFavorite"] as? Bool else { return }
        Task { @MainActor [weak self] in self?.applyFavoriteChange(id: id, isFavorite: isFavorite) }
    }

    nonisolated func session(_ watchSession: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        self.session(watchSession, didReceiveMessage: userInfo)
    }
}

private struct WatchPortfolioSnapshot: Codable {
    let updatedAt: Date
    let works: [WatchPortfolioItem]

    static func make(from works: [PhotoWork]) -> Self {
        let orderedWorks = works.sorted {
            if $0.favoriteValue != $1.favoriteValue { return $0.favoriteValue && !$1.favoriteValue }
            return $0.createdAt > $1.createdAt
        }

        // applicationContext 有大小限制。按数据预算逐项添加，确保在普通蜂窝/蓝牙场景也可靠。
        var items: [WatchPortfolioItem] = []
        var usedBytes = 0
        let byteBudget = 52_000
        for work in orderedWorks {
            guard items.count < 12 else { break }
            let thumbnail = compactThumbnail(for: work)
            let item = WatchPortfolioItem(work: work, thumbnailData: thumbnail)
            guard let encoded = try? JSONEncoder().encode(item) else { continue }
            guard usedBytes + encoded.count <= byteBudget else { continue }
            items.append(item)
            usedBytes += encoded.count
        }
        return .init(updatedAt: Date(), works: items)
    }

    private static func compactThumbnail(for work: PhotoWork) -> Data? {
        let source = work.thumbnailData ?? work.imageData
        return ImageProcessor.prepareForStorage(data: source, maxDimension: 120, compressionQuality: 0.58)
    }
}

private struct WatchPortfolioItem: Codable {
    let id: UUID
    let title: String
    let locationName: String
    let shootingDate: Date
    let category: String
    let isFavorite: Bool
    let rating: Int
    let thumbnailData: Data?

    init(work: PhotoWork, thumbnailData: Data?) {
        id = work.id
        title = work.displayTitle
        locationName = work.locationName
        shootingDate = work.shootingDate
        category = work.category
        isFavorite = work.favoriteValue
        rating = work.ratingValue
        self.thumbnailData = thumbnailData
    }
}
#endif
