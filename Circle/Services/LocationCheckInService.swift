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
