import Combine
import CryptoKit
import Foundation

#if os(iOS) && !targetEnvironment(macCatalyst)
import SwiftData
import WatchConnectivity

/// 把手表同步做成一件事：**全部作品 + 原图**。
///
/// 两条通道：
/// 1. `updateApplicationContext` 只送「清单」（标题、地点、日期、分类、精选、评分），体积很小；
/// 2. 每张照片的原图用 `transferFile` 逐张送 —— applicationContext 有明显的体积上限，装不下大图。
///
/// 重传策略：按图片内容哈希去重，只有新增或改动过的照片才会重新排队；
/// 全部作品都在清单里，手表端据此删除已被移除的作品。
///
/// 触发路径：数据变化 / App 回到前台 / WCSession 激活 / 手表下拉请求 / 设置页手动同步。
@MainActor
final class WatchPortfolioSync: NSObject, ObservableObject {
    static let shared = WatchPortfolioSync()

    static let autoSyncDefaultsKey = "lighttrace.watch.autoSync"
    private static let lastSyncDefaultsKey = "lighttrace.watch.lastSyncDate"
    private static let sentVersionsDefaultsKey = "lighttrace.watch.sentVersions"
    private static let manifestKey = "manifest"
    private static let requestKey = "request"

    enum SyncStatus: Equatable {
        case idle
        case unsupported
        case syncing
        case sent(count: Int, images: Int)
        case failed(String)
    }

    @Published private(set) var status: SyncStatus = .idle
    @Published private(set) var lastSyncedAt: Date?
    @Published private(set) var isWatchReachable = false
    /// 已成功送达过的原图数量（按内容哈希去重后的累计值）。
    @Published private(set) var transferredImageCount = 0

    /// 本轮同步的总张数与已完成张数——UI 上的 "x/y" 与进度条都来自这里。
    @Published private(set) var syncTotal = 0
    @Published private(set) var syncCompleted = 0
    /// 是否有一轮原图传输正在进行。
    @Published private(set) var isTransferringImages = false

    var syncProgress: Double {
        guard syncTotal > 0 else { return 0 }
        return min(1, Double(syncCompleted) / Double(syncTotal))
    }

    private weak var modelContainer: ModelContainer?
    private var isSyncing = false
    private var pendingPublish = false
    private var debounceTask: Task<Void, Never>?
    /// 本轮已排队、还没回报完成的照片 id。
    private var queuedIDs: Set<String> = []
    /// work.id → 已发送图片的内容哈希，用于跳过没变的照片。
    private var sentVersions: [String: String]

    private override init() {
        sentVersions = [:]
        super.init()
        if let stored = UserDefaults.standard.object(forKey: Self.lastSyncDefaultsKey) as? Date {
            lastSyncedAt = stored
        }
        if let data = UserDefaults.standard.data(forKey: Self.sentVersionsDefaultsKey),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            sentVersions = decoded
        }
        transferredImageCount = sentVersions.count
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

    /// 设置页「立即同步」：不受自动同步开关影响。
    func syncNow() {
        Task { await publish() }
    }

    /// App 回到前台：自动同步开着才推。
    func handleAppActive() {
        guard autoSyncEnabled else { return }
        Task { await publish() }
    }

    /// 作品集合变化：合并短时间内的多次改动，避免批量导入时反复整轮同步。
    func updateSnapshot(works: [PhotoWork]) {
        guard autoSyncEnabled else { return }
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled else { return }
            await self?.publish()
        }
    }

    // MARK: - 发送

    private func publish() async {
        guard !isSyncing else {
            pendingPublish = true
            return
        }
        guard WCSession.isSupported() else {
            status = .unsupported
            return
        }
        guard let modelContainer else { return }

        isSyncing = true
        status = .syncing
        defer {
            isSyncing = false
            if pendingPublish {
                pendingPublish = false
                Task { await publish() }
            }
        }

        let context = ModelContext(modelContainer)
        let works = (try? context.fetch(FetchDescriptor<PhotoWork>())) ?? []
        let session = WCSession.default
        let activated = session.activationState == .activated

        // 1) 清单：全部作品，精选优先，其次按创建时间倒序。
        let ordered = works.sorted {
            if $0.favoriteValue != $1.favoriteValue { return $0.favoriteValue && !$1.favoriteValue }
            return $0.createdAt > $1.createdAt
        }
        let manifest = WatchManifest(updatedAt: Date(), works: ordered.map { WatchManifestItem(work: $0) })
        guard let manifestData = try? JSONEncoder().encode(manifest) else {
            status = .failed(L10n.text("清单生成失败。"))
            return
        }

        if activated {
            do {
                try session.updateApplicationContext([Self.manifestKey: manifestData])
            } catch {
                status = .failed(L10n.format("清单发送失败：%@", error.localizedDescription))
                return
            }
        }

        // 2) 原图：只送新增或内容变化的照片，且不做任何缩放。
        var versions = sentVersions
        let liveIDs = Set(ordered.map { $0.id.uuidString })
        versions = versions.filter { liveIDs.contains($0.key) }

        // 进度以「本轮需要送达的张数」为分母：已经是最新的照片直接算完成，
        // 这样进度条从 0 走到满，而不是一上来就从半截开始。
        var roundQueued: Set<String> = []
        var alreadyCurrent = 0

        for work in ordered {
            let id = work.id.uuidString
            let digest = Self.digest(of: work.imageData)
            if versions[id] == digest {
                alreadyCurrent += 1
                continue
            }
            guard activated, let fileURL = Self.writeTemporaryImage(work.imageData, id: work.id) else {
                // 会话没激活或写盘失败：这一张留到下一轮，不计入完成。
                continue
            }
            let transfer = session.transferFile(fileURL, metadata: ["id": id])
            if transfer.isTransferring {
                roundQueued.insert(id)
                versions[id] = digest
            }
        }

        queuedIDs = roundQueued
        syncTotal = ordered.count
        syncCompleted = alreadyCurrent
        isTransferringImages = !roundQueued.isEmpty

        sentVersions = versions
        persistVersions()

        if activated {
            let now = Date()
            lastSyncedAt = now
            UserDefaults.standard.set(now, forKey: Self.lastSyncDefaultsKey)
            isWatchReachable = session.isReachable
            transferredImageCount = versions.count
            status = roundQueued.isEmpty
                ? .sent(count: ordered.count, images: 0)
                : .sent(count: ordered.count, images: roundQueued.count)
        }
    }

    private func persistVersions() {
        if let data = try? JSONEncoder().encode(sentVersions) {
            UserDefaults.standard.set(data, forKey: Self.sentVersionsDefaultsKey)
        }
    }

    private static func digest(of data: Data) -> String {
        SHA256.hash(data: data).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    /// 原图直写临时文件交给 WatchConnectivity，不做缩放。
    private static func writeTemporaryImage(_ data: Data, id: UUID) -> URL? {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("watch-sync-\(id.uuidString).jpg")
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    /// 一张原图传完（成功或失败）时推进 "x/y" 与进度条。
    private func handleTransferFinished(id: String?, failed: Bool) {
        if let id, queuedIDs.contains(id) {
            queuedIDs.remove(id)
            if !failed { syncCompleted = min(syncTotal, syncCompleted + 1) }
        }
        isTransferringImages = !queuedIDs.isEmpty
        if !isTransferringImages {
            status = failed
                ? .failed(L10n.text("部分原图传输失败，可再次同步重试。"))
                : .sent(count: syncTotal, images: 0)
        }
    }

    // MARK: - 手表回传

    private func applyFavoriteChange(id: UUID, isFavorite: Bool) {
        guard let modelContainer else { return }
        let context = ModelContext(modelContainer)
        let descriptor = FetchDescriptor<PhotoWork>(predicate: #Predicate { $0.id == id })
        guard let work = try? context.fetch(descriptor).first else { return }
        work.favoriteValue = isFavorite
        try? context.save()
        // 手表改精选属于用户操作，即使关掉自动同步也回推一次清单。
        Task { await publish() }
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
        // 换配对手表后必须重新激活，否则后续传输不再送达。
        session.activate()
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor [weak self] in self?.isWatchReachable = session.isReachable }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {}

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        if message[Self.requestKey] as? String != nil {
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

    nonisolated func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        // 传输结束后清理临时文件，原图仍保留在 SwiftData 里。
        try? FileManager.default.removeItem(at: fileTransfer.file.fileURL)

        let id = fileTransfer.file.metadata?["id"] as? String
        let failed = error != nil
        Task { @MainActor [weak self] in
            self?.handleTransferFinished(id: id, failed: failed)
        }
    }
}

// MARK: - 清单结构（与手表端 WatchManifestItem 字段一一对应）

struct WatchManifest: Codable {
    let updatedAt: Date
    let works: [WatchManifestItem]
}

struct WatchManifestItem: Codable {
    let id: UUID
    let title: String
    let locationName: String
    let shootingDate: Date
    let category: String
    var isFavorite: Bool
    let rating: Int

    init(work: PhotoWork) {
        id = work.id
        title = work.displayTitle
        locationName = work.locationName
        shootingDate = work.shootingDate
        category = work.category
        isFavorite = work.favoriteValue
        rating = work.ratingValue
    }
}

// MARK: - Mac Catalyst

#else

import SwiftData

/// Mac Catalyst 上没有 Apple Watch 通道。这里保留同名 API，
/// 让设置页、App 入口照常编译；状态固定为「不支持」，界面会如实显示，
/// 而不是假装同步成功。
@MainActor
final class WatchPortfolioSync: NSObject, ObservableObject {
    static let shared = WatchPortfolioSync()
    static let autoSyncDefaultsKey = "lighttrace.watch.autoSync"

    enum SyncStatus: Equatable {
        case idle
        case unsupported
        case syncing
        case sent(count: Int, images: Int)
        case failed(String)
    }

    @Published private(set) var status: SyncStatus = .unsupported
    @Published private(set) var lastSyncedAt: Date?
    @Published private(set) var isWatchReachable = false
    @Published private(set) var transferredImageCount = 0
    @Published private(set) var syncTotal = 0
    @Published private(set) var syncCompleted = 0
    @Published private(set) var isTransferringImages = false

    var syncProgress: Double { 0 }
    var autoSyncEnabled: Bool { false }

    private override init() { super.init() }

    func start(with modelContainer: ModelContainer) {}
    func syncNow() {}
    func handleAppActive() {}
    func updateSnapshot(works: [PhotoWork]) {}
}

#endif
