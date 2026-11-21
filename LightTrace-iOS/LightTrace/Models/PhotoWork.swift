import Foundation
import SwiftData
import CoreLocation

/// 一条本地摄影作品。图片使用 externalStorage，避免数据库主表过大。
@Model
final class PhotoWork {
    // CloudKit 不能保证唯一约束，因此继续用 UUID 标识作品，但不声明 .unique。
    var id: UUID = UUID()
    var title: String = ""
    var locationName: String = ""
    var shootingDate: Date = Date()
    var category: String = "其他"
    var story: String = ""
    /// V4 使用分隔字符串保存标签。V5 保留该字段以保护旧数据，并通过 tagList 提供数组接口。
    var tags: String?
    var isFavorite: Bool?
    var rating: Int?
    var aiDescription: String?
    /// V5.3 为 AI 简介增加双语缓存。全部为可选字段，旧数据可轻量迁移并保持原内容。
    var aiDescriptionLanguage: String?
    var aiDescriptionChinese: String?
    var aiDescriptionEnglish: String?

    // 以下均为可选 EXIF 原始信息，旧作品迁移后自然保持 nil。
    var originalShootingDate: Date?
    var cameraMake: String?
    var cameraModel: String?
    var lensModel: String?
    var focalLength: Double?
    var focalLengthIn35mm: Double?
    var aperture: Double?
    var shutterSpeed: String?
    var iso: Int?
    var pixelWidth: Int?
    var pixelHeight: Int?
    var imageOrientation: Int?
    var latitude: Double = 0
    var longitude: Double = 0
    @Attribute(.externalStorage) var imageData: Data = Data()
    @Attribute(.externalStorage) var thumbnailData: Data?
    /// 导入时的原始文件字节（HEIC/JPEG/DNG 原样保留），用于「保存原图」时不留画质损失。
    /// 旧数据为 nil，导出时退回 imageData。
    @Attribute(.externalStorage) var originalImageData: Data?
    var createdAt: Date = Date()

    init(
        id: UUID = UUID(),
        title: String,
        locationName: String,
        shootingDate: Date,
        category: PhotoCategory,
        story: String,
        tags: String = "",
        isFavorite: Bool = false,
        rating: Int = 0,
        aiDescription: String = "",
        exif: PhotoEXIFMetadata? = nil,
        latitude: Double,
        longitude: Double,
        imageData: Data,
        thumbnailData: Data? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.locationName = locationName
        self.shootingDate = shootingDate
        self.category = category.rawValue
        self.story = story
        self.tags = tags
        self.isFavorite = isFavorite
        self.rating = Self.validatedRating(rating)
        self.aiDescription = aiDescription
        if !aiDescription.isEmpty {
            self.aiDescriptionLanguage = AppLanguage.current.rawValue
            if AppLanguage.current == .chinese { self.aiDescriptionChinese = aiDescription }
            else { self.aiDescriptionEnglish = aiDescription }
        }
        self.originalShootingDate = exif?.originalDate
        self.cameraMake = exif?.cameraMake
        self.cameraModel = exif?.cameraModel
        self.lensModel = exif?.lensModel
        self.focalLength = exif?.focalLength
        self.focalLengthIn35mm = exif?.focalLengthIn35mm
        self.aperture = exif?.aperture
        self.shutterSpeed = exif?.shutterSpeed
        self.iso = exif?.iso
        self.pixelWidth = exif?.pixelWidth
        self.pixelHeight = exif?.pixelHeight
        self.imageOrientation = exif?.orientation
        self.latitude = latitude
        self.longitude = longitude
        self.imageData = imageData
        self.thumbnailData = thumbnailData
        self.createdAt = createdAt
    }

    var photoCategory: PhotoCategory {
        PhotoCategory(rawValue: category) ?? .other
    }

    /// 标题允许留空，展示时使用安静的占位名称。
    var displayTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? L10n.text("未命名作品") : title
    }

    var favoriteValue: Bool {
        get { isFavorite ?? false }
        set { isFavorite = newValue }
    }

    var ratingValue: Int {
        get { Self.validatedRating(rating ?? 0) }
        set { rating = Self.validatedRating(newValue) }
    }

    var tagList: [String] {
        get { TagRules.parse(tags ?? "") }
        set { tags = TagRules.serialize(newValue) }
    }

    var displayAIParagraph: String {
        let preferred = AppLanguage.current == .chinese ? aiDescriptionChinese : aiDescriptionEnglish
        if let preferred, !preferred.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return preferred.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard aiDescriptionChinese == nil, aiDescriptionEnglish == nil,
              let legacy = aiDescription?.trimmingCharacters(in: .whitespacesAndNewlines),
              !legacy.isEmpty,
              Self.inferredLanguage(of: legacy) == AppLanguage.current else { return "" }
        return legacy
    }

    var hasAIParagraphForCurrentLanguage: Bool {
        let value = AppLanguage.current == .chinese ? aiDescriptionChinese : aiDescriptionEnglish
        return !(value?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    /// 保存当前语言的简介时仍更新旧字段，保证旧版本和现有搜索逻辑继续工作。
    func setAIParagraph(_ text: String, language: AppLanguage) {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        aiDescription = cleaned
        aiDescriptionLanguage = language.rawValue
        if language == .chinese { aiDescriptionChinese = cleaned }
        else { aiDescriptionEnglish = cleaned }
    }

    /// 为没有语言标记的 V4/V5.2 简介做一次保守识别，不修改标题、地点或摄影故事。
    func backfillLegacyAIDescriptionLanguageIfNeeded() {
        guard aiDescriptionChinese == nil, aiDescriptionEnglish == nil,
              let legacy = aiDescription?.trimmingCharacters(in: .whitespacesAndNewlines),
              !legacy.isEmpty else { return }
        let language = Self.inferredLanguage(of: legacy)
        if language == .chinese {
            aiDescriptionChinese = legacy
            aiDescriptionLanguage = AppLanguage.chinese.rawValue
        }
        else { aiDescriptionEnglish = legacy; aiDescriptionLanguage = AppLanguage.english.rawValue }
    }

    private static func inferredLanguage(of text: String) -> AppLanguage {
        let isChinese = text.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(Int(scalar.value))
        }
        return isChinese ? .chinese : .english
    }

    var hasEXIFMetadata: Bool {
        cameraMake != nil || cameraModel != nil || lensModel != nil || focalLength != nil ||
        focalLengthIn35mm != nil || aperture != nil || shutterSpeed != nil || iso != nil ||
        pixelWidth != nil || pixelHeight != nil || originalShootingDate != nil
    }

    static func validatedRating(_ value: Int) -> Int { min(max(value, 0), 5) }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    /// 仅用于 MapKit 显示；数据库仍保留照片中的原始 WGS-84 坐标。
    var mapCoordinate: CLLocationCoordinate2D {
        CoordinateConverter.mapCoordinate(from: coordinate)
    }
}
