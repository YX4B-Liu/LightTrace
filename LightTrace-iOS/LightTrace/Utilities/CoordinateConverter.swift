import CoreLocation

/// 照片 EXIF 使用 WGS-84；中国大陆地图显示时需要转换为 GCJ-02。
enum CoordinateConverter {
    private static let earthRadius = 6_378_245.0
    private static let eccentricity = 0.00669342162296594323

    static func mapCoordinate(from coordinate: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        guard isInsideMainlandChina(coordinate) else { return coordinate }

        let longitudeOffset = coordinate.longitude - 105.0
        let latitudeOffset = coordinate.latitude - 35.0
        var latitudeDelta = transformLatitude(x: longitudeOffset, y: latitudeOffset)
        var longitudeDelta = transformLongitude(x: longitudeOffset, y: latitudeOffset)
        let latitudeRadians = coordinate.latitude / 180.0 * .pi
        let sine = sin(latitudeRadians)
        let magic = 1.0 - eccentricity * sine * sine
        let squareRootMagic = sqrt(magic)

        latitudeDelta = latitudeDelta * 180.0
            / ((earthRadius * (1.0 - eccentricity)) / (magic * squareRootMagic) * .pi)
        longitudeDelta = longitudeDelta * 180.0
            / (earthRadius / squareRootMagic * cos(latitudeRadians) * .pi)

        return CLLocationCoordinate2D(
            latitude: coordinate.latitude + latitudeDelta,
            longitude: coordinate.longitude + longitudeDelta
        )
    }

    private static func isInsideMainlandChina(_ coordinate: CLLocationCoordinate2D) -> Bool {
        coordinate.longitude >= 72.004 && coordinate.longitude <= 137.8347
            && coordinate.latitude >= 0.8293 && coordinate.latitude <= 55.8271
    }

    private static func transformLatitude(x: Double, y: Double) -> Double {
        var result = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y
            + 0.1 * x * y + 0.2 * sqrt(abs(x))
        result += (20.0 * sin(6.0 * x * .pi) + 20.0 * sin(2.0 * x * .pi)) * 2.0 / 3.0
        result += (20.0 * sin(y * .pi) + 40.0 * sin(y / 3.0 * .pi)) * 2.0 / 3.0
        result += (160.0 * sin(y / 12.0 * .pi) + 320.0 * sin(y * .pi / 30.0)) * 2.0 / 3.0
        return result
    }

    private static func transformLongitude(x: Double, y: Double) -> Double {
        var result = 300.0 + x + 2.0 * y + 0.1 * x * x
            + 0.1 * x * y + 0.1 * sqrt(abs(x))
        result += (20.0 * sin(6.0 * x * .pi) + 20.0 * sin(2.0 * x * .pi)) * 2.0 / 3.0
        result += (20.0 * sin(x * .pi) + 40.0 * sin(x / 3.0 * .pi)) * 2.0 / 3.0
        result += (150.0 * sin(x / 12.0 * .pi) + 300.0 * sin(x / 30.0 * .pi)) * 2.0 / 3.0
        return result
    }
}
