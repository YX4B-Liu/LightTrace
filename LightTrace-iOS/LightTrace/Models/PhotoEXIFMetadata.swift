import Foundation

/// 从原始照片读取的只读摄影参数。缺少的字段保持 nil，不生成虚假信息。
struct PhotoEXIFMetadata: Sendable {
    var cameraMake: String?
    var cameraModel: String?
    var lensModel: String?
    var focalLength: Double?
    var focalLengthIn35mm: Double?
    var aperture: Double?
    var shutterSpeed: String?
    var iso: Int?
    var originalDate: Date?
    var pixelWidth: Int?
    var pixelHeight: Int?
    var orientation: Int?
    var latitude: Double?
    var longitude: Double?
    var embeddedLocationName: String?

    var hasDisplayMetadata: Bool {
        cameraMake != nil || cameraModel != nil || lensModel != nil || focalLength != nil || aperture != nil ||
        shutterSpeed != nil || iso != nil || pixelWidth != nil || pixelHeight != nil || originalDate != nil
    }
}
