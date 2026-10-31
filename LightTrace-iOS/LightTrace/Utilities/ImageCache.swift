import UIKit

/// 全局解码图片缓存。NSCache 会在系统内存紧张时主动逐出对象。
final class ImageCache: @unchecked Sendable {
    static let shared = ImageCache()

    private let cache = NSCache<NSString, UIImage>()
    private var observers: [NSObjectProtocol] = []

    private init() {
        cache.countLimit = 160
        cache.totalCostLimit = 96 * 1_024 * 1_024
        observers.append(NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.removeAll()
        })
        // iOS 26 在后台保留大量已解码图片会增加内存压缩和唤醒成本。
        // App 进入后台时主动释放缓存，返回前台后再按需解码可见图片。
        observers.append(NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.removeAll()
        })
    }

    deinit {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    func image(for key: String) -> UIImage? {
        cache.object(forKey: key as NSString)
    }

    func insert(_ image: UIImage, for key: String) {
        let pixels = Int(image.size.width * image.scale * image.size.height * image.scale)
        cache.setObject(image, forKey: key as NSString, cost: pixels * 4)
    }

    func removeAll() {
        cache.removeAllObjects()
    }
}

/// 统一执行图片降采样，保证所有视图遵守相同缓存策略。
enum PhotoImageLoader {
    static func load(
        data: Data,
        key: String,
        maxPixelSize: Int,
        cacheResult: Bool
    ) async -> UIImage? {
        if cacheResult, let cached = ImageCache.shared.image(for: key) { return cached }

        // 多个页面同时请求同一尺寸的照片时共享一次解码，避免 CPU 和内存瞬时翻倍。
        let decoded = await ImageDecodeCoordinator.shared.image(
            data: data,
            key: key,
            maxPixelSize: maxPixelSize
        )

        guard !Task.isCancelled, let decoded else { return nil }
        if cacheResult { ImageCache.shared.insert(decoded, for: key) }
        return decoded
    }
}

/// 合并进行中的相同图片解码任务；任务结束后立即移除，不长期持有 UIImage。
private actor ImageDecodeCoordinator {
    static let shared = ImageDecodeCoordinator()
    private var inFlight: [String: Task<UIImage?, Never>] = [:]

    func image(data: Data, key: String, maxPixelSize: Int) async -> UIImage? {
        if let existing = inFlight[key] { return await existing.value }

        let task = Task.detached(priority: .utility) {
            guard !Task.isCancelled else { return nil as UIImage? }
            return ImageProcessor.thumbnail(data: data, maxPixelSize: maxPixelSize)
        }
        inFlight[key] = task
        let image = await task.value
        inFlight.removeValue(forKey: key)
        return image
    }
}
