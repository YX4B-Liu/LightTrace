import Combine
import Foundation

#if os(iOS) && !targetEnvironment(macCatalyst)
import SwiftData
import WatchConnectivity

/// 把手表的作品快照同步做成一件事，而不是散落在视图里。
///
/// 三条触发路径：
/// 1. **自动**：作品数据变化（`updateSnapshot`）或 App 回到前台（`handleAppActive`），
///    受「自动同步」开关控制；
/// 2. **手动**：设置页的「立即同步」调用 `syncNow()`；
/// 3. **手表主动要**：手表下拉刷新时发来 `request` 消息，直接回推一次。
///
/// 只推送轻量快照（精选优先、最多 12 件、缩略图 120 像素、约 52 KB），
/// 原图、摄影故事、AI 结果与 EXIF 始终留在 iPhone。
@MainActor
final class WatchPortfolioSync: NSObject, ObservableObject {
    static let shared = WatchPortfolioSync()

    /// 「自动同步」开关，设置页与同步逻辑共用同一个键。
    static let autoSyncDefaultsKey = "lighttrace.watch.autoSync"
    private static let lastSyncDefaultsKey = "lighttrace.watch.lastSyncDate"
    private static let payloadKey = "portfolioSnapshot"
    private static let requestKey = "request"

    enum SyncStatus: Equatable {
        case idle
        case unsupported
        case syncing
        case sent(count: Int)
        case failed(String)
    }

    @Published private(set) var status: SyncStatus = .idle
    @Published private(set) var lastSyncedAt: Date?
    /// 手表可达说明手表 App 正在前台、蓝牙/Wi-Fi 通路正常。
    @Published private(set) var isWatchReachable = false

    private weak var modelContainer: ModelContainer?
    private var pendingSnapshot: Data?
    private var isSyncing = false

    private override init() {
        super.init()
        if let stored = UserDefaults.standard.object(forKey: Self.lastSyncDefaultsKey) as? Date {
            lastSyncedAt = stored
        }
    }

    var autoSyncEnabled: Bool {
        UserDefaults.standard.object(forKey: Self.autoSyncDefaultsKey) as? Bool ?? true
    }

    func start(with modelContainer: ModelContainer) {
        self.modelContainer = modelContainer
        guard WCSession.isSupported() else {
            status = .unsupported
            return
        }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    // MARK: - 触发入口

    /// 设置页「立即同步」：不受自动同步开关影响，点一次走一次。
    func syncNow() {
        Task { await publish() }
    }

    /// App 回到前台时调用：自动同步开着才推。
    func handleAppActive() {
        guard autoSyncEnabled else { return }
        Task { await publish() }
    }

    /// 作品集合发生可见变化后调用（新增、编辑、删除、改精选）。
    /// 只更新待发快照，真正发送交给 `sendPendingSnapshotIfPossible`，避免批量导入时堆积传输任务。
    func updateSnapshot(works: [PhotoWork]) {
        guard autoSyncEnabled else { return }
        guard let data = Self.makeSnapshotData(from: works) else { return }
        pendingSnapshot = data
        sendPendingSnapshotIfPossible()
    }

    // MARK: - 发送

    private func publish() async {
        guard !isSyncing else { return }
        guard WCSession.isSupported() else {
            status = .unsupported
            return
        }
        guard let modelContainer else { return }

        isSyncing = true
        status = .syncing
        defer { isSyncing = false }

        let context = ModelContext(modelContainer)
        let works = (try? context.fetch(FetchDescriptor<PhotoWork>())) ?? []
        guard let data = Self.makeSnapshotData(from: works) else {
            status = .failed(L10n.text("快照生成失败。"))
            return
        }
        pendingSnapshot = data
        sendPendingSnapshotIfPossible()
    }

    private func sendPendingSnapshotIfPossible() {
        guard let pendingSnapshot else { return }
        let session = WCSession.default
        guard session.activationState == .activated else {
            // 会话还没激活（例如刚启动）：快照留着，等 activationDidComplete 再发。
            return
        }
        do {
            try session.updateApplicationContext([Self.payloadKey: pendingSnapshot])
            self.pendingSnapshot = nil
            let now = Date()
            lastSyncedAt = now
            UserDefaults.standard.set(now, forKey: Self.lastSyncDefaultsKey)
            isWatchReachable = session.isReachable
            status = .sent(count: Self.snapshotWorkCount(in: pendingSnapshot))
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    private static func snapshotWorkCount(in data: Data) -> Int {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let works = object["works"] as? [Any] else { return 0 }
        return works.count
    }

    // MARK: - 手表回传

    private func applyFavoriteChange(id: UUID, isFavorite: Bool) {
        guard let modelContainer else { return }
        let context = ModelContext(modelContainer)
        let descriptor = FetchDescriptor<PhotoWork>(predicate: #Predicate { $0.id == id })
        guard let work = try? context.fetch(descriptor).first else { return }
        work.favoriteValue = isFavorite
        try? context.save()

        let allWorks = (try? context.fetch(FetchDescriptor<PhotoWork>())) ?? []
        // 手表改过精选属于用户操作，即使关掉自动同步也回推一次，保证两端一致。
        guard let data = Self.makeSnapshotData(from: allWorks) else { return }
        pendingSnapshot = data
        sendPendingSnapshotIfPossible()
    }

    // MARK: - 快照

    static func makeSnapshotData(from works: [PhotoWork]) -> Data? {
        try? JSONEncoder().encode(WatchPortfolioSnapshot.make(from: works))
    }
}

// MARK: - WCSessionDelegate

extension WatchPortfolioSync: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isWatchReachable = session.isReachable
            if self.autoSyncEnabled {
                await self.publish()
            }
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        // 换配对手表后必须重新激活，否则后续快照不再送达。
        session.activate()
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor [weak self] in self?.isWatchReachable = session.isReachable }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {}

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        if message[Self.requestKey] as? String != nil {
            // 手表主动要，属于用户操作，不受自动同步开关影响。
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.publish()
            }
            return
        }
        guard let identifier = message["favoriteWorkID"] as? String,
              let id = UUID(uuidString: identifier),
              let isFavorite = message["isFavorite"] as? Bool else { return }
        Task { @MainActor [weak self] in self?.applyFavoriteChange(id: id, isFavorite: isFavorite) }
    }

    nonisolated func session(_ watchSession: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        self.session(watchSession, didReceiveMessage: userInfo)
    }
}

// MARK: - 快照格式

/// 与手表端 `WatchPortfolioItem` 的字段必须一一对应，改动要两边同时改。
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
