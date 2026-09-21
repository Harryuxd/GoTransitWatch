import Foundation
import CoreLocation
import Combine

// MARK: - Location Manager
@MainActor
final class LocationManager: NSObject, ObservableObject {

    @Published var userLocation:         CLLocation?
    @Published var authorizationStatus:  CLAuthorizationStatus = .notDetermined
    @Published var nearestStation:       GOStation?

    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate           = self
        manager.desiredAccuracy    = kCLLocationAccuracyHundredMeters
        manager.distanceFilter     = 200          // update every 200 m
        authorizationStatus        = manager.authorizationStatus

        if authorizationStatus == .authorizedWhenInUse || authorizationStatus == .authorizedAlways {
            if let cached = manager.location {
                userLocation = cached
                nearestStation = GOStation.nearest(to: cached)
            }
        }
    }

    // Call this from the view — triggers the system permission dialog or starts updating
    func requestLocationIfNeeded() {
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            if let cached = manager.location {
                userLocation = cached
                updateNearest(from: cached)
            }
            manager.startUpdatingLocation()
        default:
            break
        }
    }

    func stopUpdating() {
        manager.stopUpdatingLocation()
    }

    private func updateNearest(from location: CLLocation) {
        nearestStation = GOStation.nearest(to: location)
    }
}

// MARK: - CLLocationManagerDelegate
extension LocationManager: CLLocationManagerDelegate {

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            self.authorizationStatus = manager.authorizationStatus
            if manager.authorizationStatus == .authorizedWhenInUse ||
               manager.authorizationStatus == .authorizedAlways {
                if let cached = manager.location {
                    self.userLocation = cached
                    self.updateNearest(from: cached)
                }
                manager.startUpdatingLocation()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager,
                                      didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        Task { @MainActor in
            self.userLocation = location
            self.updateNearest(from: location)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager,
                                      didFailWithError error: Error) {
        print("[LocationManager] Failed: \(error.localizedDescription)")
    }
}
