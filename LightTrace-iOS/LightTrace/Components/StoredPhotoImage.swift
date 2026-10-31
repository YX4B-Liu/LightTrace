import SwiftUI

/// 延迟生成适合当前视图大小的图片，减少内存占用和重复解码。
struct StoredPhotoImage: View {
    let id: UUID
    let data: Data
    let maxPixelSize: Int
    var contentMode: ContentMode = .fill
    var cacheResult = true
    var onImageLoaded: ((UIImage) -> Void)?

    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                Rectangle()
                    .fill(.quaternary)
                    .overlay { ProgressView().controlSize(.small) }
            }
        }
        .task(id: loadIdentity) {
            let loaded = await PhotoImageLoader.load(
                data: data,
                key: cacheKey,
                maxPixelSize: maxPixelSize,
                cacheResult: cacheResult
            )
            guard !Task.isCancelled else { return }
            image = loaded
            if let loaded { onImageLoaded?(loaded) }
        }
        // 屏幕外不再由 View 强持有图片；常用缩略图由有成本上限的 NSCache 接管。
        .onDisappear { image = nil }
    }

    private var cacheKey: String { "\(id.uuidString)-\(maxPixelSize)-\(data.count)" }
    private var loadIdentity: String { "\(cacheKey)-\(cacheResult)" }
}
