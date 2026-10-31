import CoreLocation

/// 当照片只有 GPS 而没有地点文字时，使用系统地理编码服务解析可读地点名。
enum LocationNameResolver {
    static func resolve(coordinate: PhotoMetadataReader.Coordinate) async -> String? {
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        do {
            let placemarks = try await CLGeocoder().reverseGeocodeLocation(
                location,
                preferredLocale: AppLanguage.current.locale
            )
            guard let placemark = placemarks.first else { return nil }
            let values = [placemark.locality, placemark.subLocality, placemark.name]
                .compactMap { $0 }
                .reduce(into: [String]()) { result, value in
                    if !value.isEmpty, !result.contains(value) { result.append(value) }
                }
            return values.isEmpty ? nil : values.joined(separator: " · ")
        } catch {
            return nil
        }
    }
}
