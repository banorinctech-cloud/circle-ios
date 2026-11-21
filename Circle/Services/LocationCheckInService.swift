import CoreLocation
import Foundation

/// Monitors an event's geofence so the app can offer location check-in.
/// Requires "Always" authorization for background region monitoring; the
/// Info.plist includes both location usage descriptions.
@Observable
final class LocationCheckInService: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()

    var authorization: CLAuthorizationStatus = .notDetermined
    /// True while the device is inside the currently monitored region.
    var insideRegion = false
    var lastError: String?

    override init() {
        super.init()
        manager.delegate = self
        authorization = manager.authorizationStatus
    }

    func requestPermission() {
        manager.requestAlwaysAuthorization()
    }

    /// Starts monitoring a circular region around the event venue.
    func startMonitoring(event: Event) {
        guard CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else {
            lastError = "Region monitoring is not available on this device."
            return
        }
        stopMonitoring(event: event)
        let center = CLLocationCoordinate2D(
            latitude: event.latitude,
            longitude: event.longitude
        )
        let region = CLCircularRegion(
            center: center,
            radius: max(event.geofenceRadius, 50),
            identifier: event.id.uuidString
        )
        region.notifyOnEntry = true
        region.notifyOnExit = true
        manager.startMonitoring(for: region)
        if let location = manager.location {
            insideRegion = region.contains(location.coordinate)
        }
    }

    func stopMonitoring(event: Event) {
        for region in manager.monitoredRegions where region.identifier == event.id.uuidString {
            manager.stopMonitoring(for: region)
        }
        insideRegion = false
    }

    // MARK: - CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorization = manager.authorizationStatus
    }

    func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        insideRegion = true
    }

    func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        insideRegion = false
    }

    func locationManager(
        _ manager: CLLocationManager,
        monitoringDidFailFor region: CLRegion?,
        withError error: Error
    ) {
        lastError = error.localizedDescription
    }
}

/// One-shot "where am I now" lookup for Discover filtering and the circle
/// form's "Use my current location" button. Unlike LocationCheckInService
/// (background region monitoring, Always authorization), this asks for
/// When-In-Use only and stops after a single fix.
@Observable
final class OneShotLocationProvider: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()

    var authorization: CLAuthorizationStatus = .notDetermined
    /// Last fix, if one arrived.
    var location: CLLocation?
    /// Human-readable failure (denied, unavailable, timed out).
    var error: String?
    /// True while waiting on permission or a fix.
    var requesting = false

    private var awaitingFix = false

    override init() {
        super.init()
        manager.delegate = self
        authorization = manager.authorizationStatus
    }

    /// Asks for When-In-Use permission if needed, then requests one fix.
    /// Results arrive on `location` / `error`; `requesting` clears either way.
    func requestLocation() {
        location = nil
        error = nil
        requesting = true
        switch manager.authorizationStatus {
        case .notDetermined:
            awaitingFix = true
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
        case .denied, .restricted:
            requesting = false
            error = "Location access is off. Turn it on in Settings to use your current location."
        @unknown default:
            requesting = false
            error = "Location isn't available on this device."
        }
    }

    // MARK: - CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorization = manager.authorizationStatus
        guard awaitingFix else { return }
        awaitingFix = false
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
        case .denied, .restricted:
            requesting = false
            error = "Location access is off. Turn it on in Settings to use your current location."
        default:
            requesting = false
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let fix = locations.last else { return }
        location = fix
        // A transient failure can arrive before the fix; the fix wins.
        error = nil
        requesting = false
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        self.error = "Couldn't get your location. \(error.localizedDescription)"
        requesting = false
    }
}
