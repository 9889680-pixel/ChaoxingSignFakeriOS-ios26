import Foundation
import CoreLocation

enum CoordinateConverter {
    private static let a = 6378245.0
    private static let ee = 0.00669342162296594323

    static func bd09ToGCJ02(_ coordinate: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        let x = coordinate.longitude - 0.0065
        let y = coordinate.latitude - 0.006
        let z = sqrt(x * x + y * y) - 0.00002 * sin(y * .pi * 3000 / 180)
        let theta = atan2(y, x) - 0.000003 * cos(x * .pi * 3000 / 180)
        return CLLocationCoordinate2D(latitude: z * sin(theta), longitude: z * cos(theta))
    }

    static func gcj02ToBD09(_ coordinate: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        let x = coordinate.longitude
        let y = coordinate.latitude
        let z = sqrt(x * x + y * y) + 0.00002 * sin(y * .pi * 3000 / 180)
        let theta = atan2(y, x) + 0.000003 * cos(x * .pi * 3000 / 180)
        return CLLocationCoordinate2D(
            latitude: z * sin(theta) + 0.006,
            longitude: z * cos(theta) + 0.0065
        )
    }

    static func wgs84ToGCJ02(_ coordinate: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        guard !isOutOfChina(coordinate) else { return coordinate }
        let dLat = transformLatitude(coordinate.longitude - 105, coordinate.latitude - 35)
        let dLon = transformLongitude(coordinate.longitude - 105, coordinate.latitude - 35)
        let radLat = coordinate.latitude / 180 * .pi
        var magic = sin(radLat)
        magic = 1 - ee * magic * magic
        let sqrtMagic = sqrt(magic)
        let latitude = coordinate.latitude + (dLat * 180) / ((a * (1 - ee)) / (magic * sqrtMagic) * .pi)
        let longitude = coordinate.longitude + (dLon * 180) / (a / sqrtMagic * cos(radLat) * .pi)
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    static func gcj02ToWGS84(_ coordinate: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        guard !isOutOfChina(coordinate) else { return coordinate }
        let gcj = wgs84ToGCJ02(coordinate)
        return CLLocationCoordinate2D(
            latitude: coordinate.latitude * 2 - gcj.latitude,
            longitude: coordinate.longitude * 2 - gcj.longitude
        )
    }

    static func bd09ToWGS84(_ coordinate: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        gcj02ToWGS84(bd09ToGCJ02(coordinate))
    }

    static func wgs84ToBD09(_ coordinate: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        gcj02ToBD09(wgs84ToGCJ02(coordinate))
    }

    static func bd09ToMapKit(_ coordinate: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        bd09ToGCJ02(coordinate)
    }

    static func mapKitToBD09(_ coordinate: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        gcj02ToBD09(coordinate)
    }

    static func distance(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D) -> CLLocationDistance {
        CLLocation(latitude: from.latitude, longitude: from.longitude)
            .distance(from: CLLocation(latitude: to.latitude, longitude: to.longitude))
    }

    private static func isOutOfChina(_ coordinate: CLLocationCoordinate2D) -> Bool {
        coordinate.longitude < 72.004 || coordinate.longitude > 137.8347
            || coordinate.latitude < 0.8293 || coordinate.latitude > 55.8271
    }

    private static func transformLatitude(_ x: Double, _ y: Double) -> Double {
        var result = -100 + 2 * x + 3 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * sqrt(abs(x))
        result += (20 * sin(6 * x * .pi) + 20 * sin(2 * x * .pi)) * 2 / 3
        result += (20 * sin(y * .pi) + 40 * sin(y / 3 * .pi)) * 2 / 3
        result += (160 * sin(y / 12 * .pi) + 320 * sin(y * .pi / 30)) * 2 / 3
        return result
    }

    private static func transformLongitude(_ x: Double, _ y: Double) -> Double {
        var result = 300 + x + 2 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * sqrt(abs(x))
        result += (20 * sin(6 * x * .pi) + 20 * sin(2 * x * .pi)) * 2 / 3
        result += (20 * sin(x * .pi) + 40 * sin(x / 3 * .pi)) * 2 / 3
        result += (150 * sin(x / 12 * .pi) + 300 * sin(x / 30 * .pi)) * 2 / 3
        return result
    }
}
