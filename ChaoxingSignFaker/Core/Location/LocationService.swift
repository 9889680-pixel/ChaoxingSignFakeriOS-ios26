import Foundation
import CoreLocation

@MainActor
final class LocationService: NSObject, ObservableObject {
    @Published var authorizationStatus: CLAuthorizationStatus
    @Published var currentBD09: CLLocationCoordinate2D?
    @Published var currentWGS84: CLLocationCoordinate2D?
    @Published var currentAddress: String = ""
    @Published var updateToken: Int = 0

    private let manager = CLLocationManager()

    override init() {
        authorizationStatus = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
    }

    func requestPermission() {
        if authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else if authorizationStatus == .authorizedWhenInUse || authorizationStatus == .authorizedAlways {
            manager.startUpdatingLocation()
        }
    }

    func start() {
        requestPermission()
        if authorizationStatus == .authorizedWhenInUse || authorizationStatus == .authorizedAlways {
            manager.startUpdatingLocation()
        }
    }

    func stop() {
        manager.stopUpdatingLocation()
    }

    func resolveAddress(latitude: Double, longitude: Double) async -> String {
        let fallback = String(format: "%.5f, %.5f", latitude, longitude)
        let box = GeocodeContinuation(fallback: fallback)
        let location = CLLocation(latitude: latitude, longitude: longitude)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard box.install(continuation) else { return }
                let geocoder = CLGeocoder()
                box.geocoder = geocoder
                geocoder.reverseGeocodeLocation(location) { placemarks, _ in
                    guard let placemark = placemarks?.first else {
                        box.resume(fallback)
                        return
                    }
                    let parts = [
                        placemark.name,
                        placemark.locality,
                        placemark.subLocality,
                        placemark.thoroughfare
                    ].compactMap { $0 }
                    box.resume(parts.isEmpty ? fallback : parts.joined(separator: " "))
                }
            }
        } onCancel: {
            box.resume(fallback)
        }
    }
}

extension LocationService: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorizationStatus = status
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                manager.startUpdatingLocation()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        let coordinate = location.coordinate
        let bd = CoordinateConverter.wgs84ToBD09(coordinate)
        Task { @MainActor in
            self.currentWGS84 = coordinate
            self.currentBD09 = bd
            self.currentAddress = await self.resolveAddress(
                latitude: coordinate.latitude,
                longitude: coordinate.longitude
            )
            self.updateToken += 1
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    }
}


private final class GeocodeContinuation: @unchecked Sendable {
    private let lock = NSLock()
    private let fallback: String
    private var continuation: CheckedContinuation<String, Never>?
    private var isFinished = false
    var geocoder: CLGeocoder?

    init(fallback: String) {
        self.fallback = fallback
    }

    func install(_ continuation: CheckedContinuation<String, Never>) -> Bool {
        lock.lock()
        if isFinished {
            lock.unlock()
            continuation.resume(returning: fallback)
            return false
        }
        self.continuation = continuation
        lock.unlock()
        return true
    }

    func resume(_ value: String) {
        lock.lock()
        guard !isFinished else {
            lock.unlock()
            return
        }
        isFinished = true
        let continuation = continuation
        self.continuation = nil
        lock.unlock()
        continuation?.resume(returning: value)
    }
}
