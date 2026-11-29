import Combine
import CryptoKit
import Foundation
import SwiftData

enum WatchSyncStatus: Equatable {
    case idle
    case unsupported
    case syncing
    case sent(count: Int, images: Int)
    case failed(String)
}

enum WatchSyncPreferences {
    static let autoSyncKey = "lighttrace.watch.autoSync"
}

#if os(iOS) && !targetEnvironment(macCatalyst)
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

    private static let lastSyncDefaultsKey = "lighttrace.watch.lastSyncDate"
    // 旧缓存记录的是入队状态，不能用来判断文件已送达。
    private static let deliveredVersionsKey = "lighttrace.watch.deliveredVersions"
    private static let manifestKey = "manifest"
    private nonisolated static let requestKey = "request"

    @Published private(set) var status: WatchSyncStatus = .idle
    @Published private(set) var lastSyncedAt: Date?
    @Published private(set) var isWatchReachable = false

    /// 本轮同步的总张数与已完成张数——UI 上的 "x/y" 与进度条都来自这里。
    @Published private(set) var syncTotal = 0
    @Published private(set) var syncCompleted = 0

    var syncProgress: Double {
        guard syncTotal > 0 else { return 0 }
        return min(1, Double(syncCompleted) / Double(syncTotal))
    }

    private weak var modelContainer: ModelContainer?
    private var debounceTask: Task<Void, Never>?
    /// 本轮已排队、还没回报完成的照片 id。
    private var queuedIDs: Set<String> = []
    private var completedAtStart = 0
    private var deliveredVersions: [String: String] = [:]

    private override init() {
        super.init()
        if let stored = UserDefaults.standard.object(forKey: Self.lastSyncDefaultsKey) as? Date {
            lastSyncedAt = stored
        }
        if let data = UserDefaults.standard.data(forKey: Self.deliveredVersionsKey),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            deliveredVersions = decoded
        }
    }

    private var autoSyncEnabled: Bool {
        UserDefaults.standard.object(forKey: WatchSyncPreferences.autoSyncKey) as? Bool ?? true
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
        debounceTask?.cancel()
        publish()
    }

    /// 前台恢复、连接变化与作品变动共用防抖，避免连续读取数据库。
    func scheduleAutoSync() {
        guard autoSyncEnabled else { return }
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled, let self, self.autoSyncEnabled else { return }
            self.publish(reportUnavailable: false)
        }
    }

    // MARK: - 发送

    private func publish(reportUnavailable: Bool = true) {
        guard WCSession.isSupported() else {
            status = .unsupported
            return
        }
        let session = WCSession.default
        guard let modelContainer, session.activationState == .activated,
              session.isPaired, session.isWatchAppInstalled else {
            if reportUnavailable {
                status = .failed(L10n.text("手表同步尚未就绪，请确认配对的手表已安装光迹。"))
            }
            return
        }

        let context = ModelContext(modelContainer)
        let works: [PhotoWork]
        do {
            works = try context.fetch(FetchDescriptor<PhotoWork>())
        } catch {
            // 读取失败时不向手表发送一个会清除本地作品的空清单。
            status = .failed(L10n.format("无法读取作品：%@", error.localizedDescription))
            return
        }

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

        do {
            try session.updateApplicationContext([Self.manifestKey: manifestData])
        } catch {
            status = .failed(L10n.format("清单发送失败：%@", error.localizedDescription))
            return
        }

        let liveIDs = Set(works.map { $0.id.uuidString })
        queuedIDs.formUnion(session.outstandingFileTransfers.compactMap { $0.file.metadata?["id"] as? String })
        queuedIDs.formIntersection(liveIDs)
        let liveVersions = deliveredVersions.filter { liveIDs.contains($0.key) }
        if liveVersions != deliveredVersions {
            deliveredVersions = liveVersions
            persistVersions()
        }

        var alreadyCurrent = 0
        for work in ordered {
            let id = work.id.uuidString
            guard !queuedIDs.contains(id) else { continue }
            let data = work.imageData
            let digest = Self.digest(of: data)
            if deliveredVersions[id] == digest {
                alreadyCurrent += 1
                continue
            }
            guard let fileURL = Self.writeTemporaryImage(data) else { continue }
            session.transferFile(fileURL, metadata: ["id": id, "digest": digest])
            queuedIDs.insert(id)
        }

        syncTotal = ordered.count
        syncCompleted = alreadyCurrent
        completedAtStart = alreadyCurrent
        isWatchReachable = session.isReachable
        updateProgressStatus()
    }

    private func persistVersions() {
        if let data = try? JSONEncoder().encode(deliveredVersions) {
            UserDefaults.standard.set(data, forKey: Self.deliveredVersionsKey)
        }
    }

    private static func digest(of data: Data) -> String {
        SHA256.hash(data: data).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    /// 原图直写临时文件交给 WatchConnectivity，不做缩放。
    private static func writeTemporaryImage(_ data: Data) -> URL? {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("watch-sync-\(UUID().uuidString).jpg")
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    /// 一张原图传完（成功或失败）时推进 "x/y" 与进度条。
    private func handleTransferFinished(id: String, deliveredDigest: String?) {
        if let deliveredDigest {
            deliveredVersions[id] = deliveredDigest
            persistVersions()
        }
        guard queuedIDs.remove(id) != nil else { return }
        if deliveredDigest != nil { syncCompleted += 1 }
        updateProgressStatus()
    }

    private func updateProgressStatus() {
        if !queuedIDs.isEmpty {
            status = .syncing
        } else if syncCompleted < syncTotal {
            status = .failed(L10n.text("部分原图传输失败，可再次同步重试。"))
        } else {
            let now = Date()
            lastSyncedAt = now
            UserDefaults.standard.set(now, forKey: Self.lastSyncDefaultsKey)
            status = .sent(count: syncTotal, images: syncCompleted - completedAtStart)
        }
    }

    // MARK: - 手表回传

    private func applyFavoriteChange(id: UUID, isFavorite: Bool) {
        guard let modelContainer else { return }
        let context = ModelContext(modelContainer)
        let descriptor = FetchDescriptor<PhotoWork>(predicate: #Predicate { $0.id == id })
        guard let work = try? context.fetch(descriptor).first else { return }
        work.favoriteValue = isFavorite
        do { try context.save() } catch { return }
        // 手表改精选属于用户操作，即使关掉自动同步也回推一次清单。
        syncNow()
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
            if activationState == .activated { self.scheduleAutoSync() }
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

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor [weak self] in self?.scheduleAutoSync() }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        if message[Self.requestKey] as? String != nil {
            Task { @MainActor [weak self] in self?.syncNow() }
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

        guard let id = fileTransfer.file.metadata?["id"] as? String else { return }
        let digest = error == nil ? fileTransfer.file.metadata?["digest"] as? String : nil
        Task { @MainActor [weak self] in
            self?.handleTransferFinished(id: id, deliveredDigest: digest)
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

/// Mac Catalyst 上没有 Apple Watch 通道。这里保留同名 API，
/// 让设置页、App 入口照常编译；状态固定为「不支持」，界面会如实显示，
/// 而不是假装同步成功。
@MainActor
final class WatchPortfolioSync: ObservableObject {
    static let shared = WatchPortfolioSync()
    let status: WatchSyncStatus = .unsupported
    let lastSyncedAt: Date? = nil
    let isWatchReachable = false
    let syncTotal = 0
    let syncCompleted = 0
    let syncProgress = 0.0

    private init() {}

    func start(with modelContainer: ModelContainer) {}
    func syncNow() {}
    func scheduleAutoSync() {}
}

#endif
