import UIKit
import ImageIO

/// 集中处理图片方向、缩放与 JPEG 压缩，视图无需关心图像细节。
enum ImageProcessor {
    static func prepareForStorage(
        data: Data,
        maxDimension: CGFloat = 2_000,
        compressionQuality: CGFloat = 0.86
    ) -> Data? {
        autoreleasepool {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
            let width = (properties?[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue ?? maxDimension
            let height = (properties?[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue ?? maxDimension
            let targetPixelSize = max(1, Int(min(maxDimension, max(width, height)).rounded(.up)))
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: targetPixelSize,
                kCGImageSourceShouldCacheImmediately: true
            ]
            guard let resized = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
                return nil
            }
            return UIImage(cgImage: resized).jpegData(compressionQuality: compressionQuality)
        }
    }

    /// 直接按目标像素解码缩略图，避免网格为了小图反复解码 2000 像素原图。
    static func thumbnail(data: Data, maxPixelSize: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: image)
    }
}
