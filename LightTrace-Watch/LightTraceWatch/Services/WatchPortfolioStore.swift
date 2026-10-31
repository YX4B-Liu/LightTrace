import Foundation
import WatchConnectivity

/// 从 iPhone 接收并缓存作品快照；未连接手机时依旧能浏览上一次同步的内容。
@MainActor
final class WatchPortfolioStore: NSObject, ObservableObject, WCSessionDelegate {
    @Published private(set) var works: [WatchPortfolioItem] = []
    @Published private(set) var lastUpdated: Date?

    private let storageKey = "watchPortfolioSnapshot"

    override init() {
        super.init()
        loadCachedSnapshot()
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    var favorites: [WatchPortfolioItem] { works.filter(\.isFavorite) }

    func toggleFavorite(_ work: WatchPortfolioItem) {
        guard let index = works.firstIndex(where: { $0.id == work.id }) else { return }
        works[index].isFavorite.toggle()
        persist()

        let payload: [String: Any] = [
            "favoriteWorkID": work.id.uuidString,
            "isFavorite": works[index].isFavorite
        ]
        let session = WCSession.default
        if session.isReachable {
            session.sendMessage(payload, replyHandler: nil, errorHandler: nil)
        } else {
            session.transferUserInfo(payload)
        }
    }

    /// 下拉刷新时向 iPhone 索要一次最新快照。手表不能主动拉数据，
    /// 只能发一条消息让 iPhone 立刻回推 applicationContext。
    func requestSync() {
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        let payload: [String: Any] = ["request": "sync"]
        if session.isReachable {
            session.sendMessage(payload, replyHandler: nil, errorHandler: nil)
        }
    }

    private func loadCachedSnapshot() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let snapshot = try? JSONDecoder().decode(WatchPortfolioSnapshot.self, from: data) else { return }
        works = snapshot.works
        lastUpdated = snapshot.updatedAt
    }

    private func persist() {
        let snapshot = WatchPortfolioSnapshot(updatedAt: lastUpdated ?? Date(), works: works)
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }

    private func apply(_ snapshot: WatchPortfolioSnapshot) {
        works = snapshot.works
        lastUpdated = snapshot.updatedAt
        persist()
    }

    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        guard let data = session.receivedApplicationContext["portfolioSnapshot"] as? Data,
              let snapshot = try? JSONDecoder().decode(WatchPortfolioSnapshot.self, from: data) else { return }
        Task { @MainActor [weak self] in self?.apply(snapshot) }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let data = applicationContext["portfolioSnapshot"] as? Data,
              let snapshot = try? JSONDecoder().decode(WatchPortfolioSnapshot.self, from: data) else { return }
        Task { @MainActor [weak self] in self?.apply(snapshot) }
    }
}
