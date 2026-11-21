import CoreLocation
import ImageIO
import Photos
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// 系统分享面板。传入海报图或原图即可。
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

/// 把作品**原图**写进系统相册。
///
/// - 优先使用导入时保留的原始字节（HEIC / JPEG / DNG 原样），而不是 2000px 的处理版本；
/// - 原图缺少拍摄时间或 GPS 时补齐再写入；已有则**原样字节**写进去，避免二次编码损失；
/// - 同时设置相册资源的 creationDate 与 location，保证系统相册里时间、地点都对。
enum PhotoLibrarySaver {
    enum Result {
        case saved
        case denied
        case failed(String)
    }

    @MainActor
    static func saveOriginal(of work: PhotoWork) async -> Result {
        let data = originalData(of: work)
        guard !data.isEmpty, UIImage(data: data) != nil else {
            return .failed("这张作品没有可保存的图像数据。")
        }

        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            return .denied
        }

        let coordinate = coordinate(of: work)
        let payload = MetadataWriter.embedIfNeeded(in: data, capturedAt: work.shootingDate, coordinate: coordinate)

        do {
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                let options = PHAssetResourceCreationOptions()
                options.originalFilename = fileName(for: work, data: data)
                request.addResource(with: .photo, data: payload, options: options)
                request.creationDate = work.shootingDate
                if let coordinate {
                    request.location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
                }
            }
            return .saved
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    private static func originalData(of work: PhotoWork) -> Data {
        if let original = work.originalImageData, !original.isEmpty { return original }
        if !work.imageData.isEmpty { return work.imageData }
        return work.thumbnailData ?? Data()
    }

    private static func coordinate(of work: PhotoWork) -> CLLocationCoordinate2D? {
        guard work.latitude != 0 || work.longitude != 0 else { return nil }
        return CLLocationCoordinate2D(latitude: work.latitude, longitude: work.longitude)
    }

    private static func fileName(for work: PhotoWork, data: Data) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let ext = fileExtension(of: data)
        return "LTC_\(formatter.string(from: work.shootingDate)).\(ext)"
    }

    private static func fileExtension(of data: Data) -> String {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source) as String? else { return "jpg" }
        if type.contains("heic") || type.contains("heif") { return "heic" }
        if type.contains("dng") { return "dng" }
        if type.contains("png") { return "png" }
        return "jpg"
    }
}

/// 只做「补齐」：原图已有时间与 GPS 时原样返回，绝不重新编码。
enum MetadataWriter {
    static func embedIfNeeded(
        in data: Data,
        capturedAt: Date,
        coordinate: CLLocationCoordinate2D?
    ) -> Data {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let rawType = CGImageSourceGetType(source) as String? else { return data }

        let properties = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]) ?? [:]
        let exif = (properties[kCGImagePropertyExifDictionary] as? [CFString: Any]) ?? [:]
        let hasDate = exif[kCGImagePropertyExifDateTimeOriginal] != nil
        let hasGPS = properties[kCGImagePropertyGPSDictionary] != nil
        if hasDate, hasGPS { return data }   // 已经完整，原样写入

        // 只对可安全重封装的格式补元数据；RAW 保持原样。
        guard rawType.contains("jpeg") || rawType.contains("heic") || rawType.contains("heif"),
              let type = UTType(rawType) else { return data }

        var merged = properties
        var mergedExif = exif
        if !hasDate {
            mergedExif[kCGImagePropertyExifDateTimeOriginal] = exifDate(capturedAt)
            mergedExif[kCGImagePropertyExifDateTimeDigitized] = exifDate(capturedAt)
            merged[kCGImagePropertyExifDictionary] = mergedExif
        }
        if !hasGPS, let coordinate {
            merged[kCGImagePropertyGPSDictionary] = [
                kCGImagePropertyGPSLatitude: abs(coordinate.latitude),
                kCGImagePropertyGPSLatitudeRef: coordinate.latitude >= 0 ? "N" : "S",
                kCGImagePropertyGPSLongitude: abs(coordinate.longitude),
                kCGImagePropertyGPSLongitudeRef: coordinate.longitude >= 0 ? "E" : "W"
            ]
        }

        let mutable = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(mutable, type.identifier as CFString, 1, nil) else {
            return data
        }
        CGImageDestinationAddImageFromSource(destination, source, 0, merged as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return data }
        return mutable as Data
    }

    private static func exifDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return formatter.string(from: date)
    }
}
