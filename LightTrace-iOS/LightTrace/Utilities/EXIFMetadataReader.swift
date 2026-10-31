import Foundation
import ImageIO

/// 只解析用户通过 PhotosPicker 明确选择的文件，不扫描相册。
enum EXIFMetadataReader {
    static func metadata(from data: Data) -> PhotoEXIFMetadata {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            return PhotoEXIFMetadata()
        }

        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        let gps = properties[kCGImagePropertyGPSDictionary] as? [CFString: Any] ?? [:]
        let iptc = properties[kCGImagePropertyIPTCDictionary] as? [CFString: Any] ?? [:]
        let coordinate = coordinate(from: gps)

        return PhotoEXIFMetadata(
            cameraMake: clean(tiff[kCGImagePropertyTIFFMake]),
            cameraModel: clean(tiff[kCGImagePropertyTIFFModel]),
            lensModel: clean(exif[kCGImagePropertyExifLensModel]),
            focalLength: number(exif[kCGImagePropertyExifFocalLength]),
            focalLengthIn35mm: number(exif[kCGImagePropertyExifFocalLenIn35mmFilm]),
            aperture: number(exif[kCGImagePropertyExifFNumber]),
            shutterSpeed: shutterSpeed(exif[kCGImagePropertyExifExposureTime]),
            iso: firstInteger(exif[kCGImagePropertyExifISOSpeedRatings]),
            originalDate: originalDate(exif: exif, tiff: tiff),
            pixelWidth: integer(exif[kCGImagePropertyExifPixelXDimension]) ?? integer(properties[kCGImagePropertyPixelWidth]),
            pixelHeight: integer(exif[kCGImagePropertyExifPixelYDimension]) ?? integer(properties[kCGImagePropertyPixelHeight]),
            orientation: integer(properties[kCGImagePropertyOrientation]) ?? integer(tiff[kCGImagePropertyTIFFOrientation]),
            latitude: coordinate?.latitude,
            longitude: coordinate?.longitude,
            embeddedLocationName: embeddedLocationName(from: iptc)
        )
    }

    private static func coordinate(from gps: [CFString: Any]) -> (latitude: Double, longitude: Double)? {
        guard let latitudeValue = number(gps[kCGImagePropertyGPSLatitude]),
              let longitudeValue = number(gps[kCGImagePropertyGPSLongitude]) else { return nil }
        let latitude = (clean(gps[kCGImagePropertyGPSLatitudeRef])?.uppercased() == "S") ? -abs(latitudeValue) : abs(latitudeValue)
        let longitude = (clean(gps[kCGImagePropertyGPSLongitudeRef])?.uppercased() == "W") ? -abs(longitudeValue) : abs(longitudeValue)
        guard (-90...90).contains(latitude), (-180...180).contains(longitude) else { return nil }
        return (latitude, longitude)
    }

    private static func shutterSpeed(_ value: Any?) -> String? {
        guard let seconds = number(value), seconds > 0 else { return nil }
        if seconds >= 1 { return String(format: "%.1f s", seconds) }
        let denominator = Int((1 / seconds).rounded())
        return denominator > 0 ? "1/\(denominator) s" : nil
    }

    private static func originalDate(exif: [CFString: Any], tiff: [CFString: Any]) -> Date? {
        let value = exif[kCGImagePropertyExifDateTimeOriginal]
            ?? exif[kCGImagePropertyExifDateTimeDigitized]
            ?? tiff[kCGImagePropertyTIFFDateTime]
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

    private static func clean(_ value: Any?) -> String? {
        guard let string = value as? String else { return nil }
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func number(_ value: Any?) -> Double? {
        if let number = value as? NSNumber { return number.doubleValue }
        if let string = value as? String { return Double(string) }
        return nil
    }

    private static func integer(_ value: Any?) -> Int? {
        number(value).map { Int($0.rounded()) }
    }

    private static func firstInteger(_ value: Any?) -> Int? {
        if let values = value as? [NSNumber] { return values.first?.intValue }
        if let values = value as? [Int] { return values.first }
        return integer(value)
    }

    private static func embeddedLocationName(from iptc: [CFString: Any]) -> String? {
        let values = [
            clean(iptc[kCGImagePropertyIPTCSubLocation]),
            clean(iptc[kCGImagePropertyIPTCCity]),
            clean(iptc[kCGImagePropertyIPTCProvinceState]),
            clean(iptc[kCGImagePropertyIPTCCountryPrimaryLocationName])
        ].compactMap { $0 }
        var unique: [String] = []
        for value in values where !unique.contains(value) { unique.append(value) }
        return unique.isEmpty ? nil : unique.joined(separator: " · ")
    }
}
