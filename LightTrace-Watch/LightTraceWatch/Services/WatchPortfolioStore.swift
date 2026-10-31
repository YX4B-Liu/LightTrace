import Foundation
import ImageIO
import UIKit
import WatchConnectivity

/// 手表端接收并落地 iPhone 推来的内容：
/// - **清单**（`applicationContext`）→ 作品标题、地点、日期、精选状态；
/// - **原图**（`transferFile`，逐张）→ 直接存成文件，不做缩放。
///
/// 列表行为了省内存会用 ImageIO 现场降采样出小图；详情页读原图。
@MainActor
final class WatchPortfolioStore: NSObject, ObservableObject, WCSessionDelegate {
    @Published private(set) var works: [WatchPortfolioItem] = []
    @Published private(set) var lastUpdated: Date?
    /// 已收到的原图数量（文件真实落盘的张数）。
    @Published private(set) var receivedImageCount = 0

    private let manifestStorageKey = "watchPortfolioManifest"
    private var rowThumbnails: [UUID: UIImage] = [:]

    nonisolated static var photosDirectory: URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Photos", isDirectory: true)
    }

    override init() {
        super.init()
        try? FileManager.default.createDirectory(at: Self.photosDirectory, withIntermediateDirectories: true)
        loadCachedManifest()
        refreshImageCount()
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    var favorites: [WatchPortfolioItem] { works.filter(\.isFavorite) }

    // MARK: - 图片访问

    func imageURL(for id: UUID) -> URL? {
        let url = Self.photosDirectory.appendingPathComponent("\(id.uuidString).jpg")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func hasImage(for id: UUID) -> Bool { imageURL(for: id) != nil }

    /// 列表用的小图：从原图现场降采样，避免把整张原图读进内存。
    func thumbnail(for id: UUID) -> UIImage? {
        if let cached = rowThumbnails[id] { return cached }
        guard let url = imageURL(for: id) else { return nil }
        guard let image = Self.downsample(url: url, maxPixel: 120) else { return nil }
        rowThumbnails[id] = image
        return image
    }

    /// 详情页用的原图。
    func fullImage(for id: UUID) -> UIImage? {
        guard let url = imageURL(for: id) else { return nil }
        return UIImage(contentsOfFile: url.path)
    }

    private static func downsample(url: URL, maxPixel: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: cgImage)
    }

    // MARK: - 收藏

    func toggleFavorite(_ work: WatchPortfolioItem) {
        guard let index = works.firstIndex(where: { $0.id == work.id }) else { return }
        works[index].isFavorite.toggle()
        persistManifest()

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

    /// 下拉刷新：请 iPhone 立刻回推一次（清单 + 新增原图）。
    func requestSync() {
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        let payload: [String: Any] = ["request": "sync"]
        if session.isReachable {
            session.sendMessage(payload, replyHandler: nil, errorHandler: nil)
        }
    }

    // MARK: - 清单

    private func apply(_ manifest: WatchManifest) {
        works = manifest.works
        lastUpdated = manifest.updatedAt
        persistManifest()
        pruneImages(keeping: Set(works.map(\.id)))
        refreshImageCount()
    }

    private func loadCachedManifest() {
        guard let data = UserDefaults.standard.data(forKey: manifestStorageKey),
              let manifest = try? JSONDecoder().decode(WatchManifest.self, from: data) else { return }
        works = manifest.works
        lastUpdated = manifest.updatedAt
    }

    private func persistManifest() {
        let manifest = WatchManifest(updatedAt: lastUpdated ?? Date(), works: works)
        guard let data = try? JSONEncoder().encode(manifest) else { return }
        UserDefaults.standard.set(data, forKey: manifestStorageKey)
    }

    /// 清单里已经没有的作品，把它的原图文件删掉。
    private func pruneImages(keeping ids: Set<UUID>) {
        let directory = Self.photosDirectory
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension == "jpg" {
            let name = file.deletingPathExtension().lastPathComponent
            if let id = UUID(uuidString: name), !ids.contains(id) {
                try? FileManager.default.removeItem(at: file)
                rowThumbnails[id] = nil
            }
        }
    }

    private func refreshImageCount() {
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.photosDirectory, includingPropertiesForKeys: nil)) ?? []
        receivedImageCount = files.filter { $0.pathExtension == "jpg" }.count
    }

    private func handleIncomingImage(id: UUID) {
        rowThumbnails[id] = nil
        refreshImageCount()
        objectWillChange.send()
    }

    // MARK: - WCSessionDelegate

    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        guard activationState == .activated else { return }
        if let data = session.receivedApplicationContext[Self.manifestKey] as? Data,
           let manifest = try? JSONDecoder().decode(WatchManifest.self, from: data) {
            Task { @MainActor [weak self] in self?.apply(manifest) }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let data = applicationContext[Self.manifestKey] as? Data,
              let manifest = try? JSONDecoder().decode(WatchManifest.self, from: data) else { return }
        Task { @MainActor [weak self] in self?.apply(manifest) }
    }

    /// 原图送达：必须在回调线程里立刻把文件搬走，系统随后会清理临时目录。
    nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        guard let idString = file.metadata?["id"] as? String, let id = UUID(uuidString: idString) else { return }
        let directory = Self.photosDirectory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent("\(id.uuidString).jpg")
        try? FileManager.default.removeItem(at: destination)
        do {
            try FileManager.default.moveItem(at: file.fileURL, to: destination)
        } catch {
            try? FileManager.default.copyItem(at: file.fileURL, to: destination)
        }
        Task { @MainActor [weak self] in self?.handleIncomingImage(id: id) }
    }

    nonisolated func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {}

    private nonisolated static let manifestKey = "manifest"
}
