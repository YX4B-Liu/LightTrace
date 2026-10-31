import Foundation
import ImageIO

/// 从照片文件的 EXIF、GPS 与 IPTC 元数据中读取拍摄信息。
enum PhotoMetadataReader {
    struct Coordinate: Sendable {
        let latitude: Double
        let longitude: Double
    }

    struct Metadata: Sendable {
        let coordinate: Coordinate?
        let shootingDate: Date?
        let embeddedLocationName: String?
    }

    static func metadata(from data: Data) -> Metadata {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            return Metadata(coordinate: nil, shootingDate: nil, embeddedLocationName: nil)
        }

        return Metadata(
            coordinate: coordinate(from: properties),
            shootingDate: shootingDate(from: properties),
            embeddedLocationName: embeddedLocationName(from: properties)
        )
    }

    private static func coordinate(from properties: [CFString: Any]) -> Coordinate? {
        guard let gps = properties[kCGImagePropertyGPSDictionary] as? [CFString: Any],
              let rawLatitude = number(from: gps[kCGImagePropertyGPSLatitude]),
              let rawLongitude = number(from: gps[kCGImagePropertyGPSLongitude]) else {
            return nil
        }

        let latitudeReference = (gps[kCGImagePropertyGPSLatitudeRef] as? String)?.uppercased()
        let longitudeReference = (gps[kCGImagePropertyGPSLongitudeRef] as? String)?.uppercased()
        let latitude = latitudeReference == "S" ? -abs(rawLatitude) : abs(rawLatitude)
        let longitude = longitudeReference == "W" ? -abs(rawLongitude) : abs(rawLongitude)

        guard (-90...90).contains(latitude), (-180...180).contains(longitude) else {
            return nil
        }
        return Coordinate(latitude: latitude, longitude: longitude)
    }

    private static func shootingDate(from properties: [CFString: Any]) -> Date? {
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        let value = exif?[kCGImagePropertyExifDateTimeOriginal]
            ?? exif?[kCGImagePropertyExifDateTimeDigitized]
            ?? tiff?[kCGImagePropertyTIFFDateTime]

        if let date = value as? Date { return date }
        guard let text = value as? String else { return nil }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .current
        for format in ["yyyy:MM:dd HH:mm:ssXXXXX", "yyyy:MM:dd HH:mm:ss"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }

    private static func embeddedLocationName(from properties: [CFString: Any]) -> String? {
        guard let iptc = properties[kCGImagePropertyIPTCDictionary] as? [CFString: Any] else {
            return nil
        }
        let values = [
            iptc[kCGImagePropertyIPTCSubLocation] as? String,
            iptc[kCGImagePropertyIPTCCity] as? String,
            iptc[kCGImagePropertyIPTCProvinceState] as? String,
            iptc[kCGImagePropertyIPTCCountryPrimaryLocationName] as? String
        ]
        let uniqueValues = values.compactMap { value -> String? in
            guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return value
        }.reduce(into: [String]()) { result, value in
            if !result.contains(value) { result.append(value) }
        }
        return uniqueValues.isEmpty ? nil : uniqueValues.joined(separator: " · ")
    }

    private static func number(from value: Any?) -> Double? {
        if let number = value as? NSNumber { return number.doubleValue }
        if let string = value as? String { return Double(string) }
        return nil
    }
}
